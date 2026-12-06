using System;
using System.Collections;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Threading;
using System.Threading.Tasks;

public static class HubModelTransfer
{
    private const int BufferSize = 512 * 1024;
    private const int MaximumStreams = 6;
    private const long ParallelThreshold = 64L * 1024 * 1024;
    private const long SegmentMinimum = 16L * 1024 * 1024;
    private const int TimeoutMs = 30000;

    private sealed class RangeUnavailableException : Exception { }

    public static async Task DownloadAsync(HttpClient client, string uri, string path,
        long size, string sha256, Hashtable progress, CancellationToken token)
    {
        token.ThrowIfCancellationRequested();
        long bytesBeforeFile = (long)progress["Bytes"];
        int streams = size >= ParallelThreshold
            ? (int)Math.Min(MaximumStreams, size / SegmentMinimum) : 1;
        progress["Verifying"] = false;
        progress["Streams"] = streams;

        using (var file = new FileStream(path, FileMode.CreateNew))
        {
            if (streams > 1)
                file.SetLength(size);
        }

        if (streams > 1)
        {
            bool complete = await DownloadRangesAsync(client, uri, path, size, streams, progress, token)
                .ConfigureAwait(false);
            if (!complete)
            {
                progress["Bytes"] = bytesBeforeFile;
                progress["Streams"] = 1;
                streams = 1;
            }
        }

        if (streams == 1)
            await CopyAsync(client, uri, path, size, 0, size, false, sha256, progress, token).ConfigureAwait(false);

        progress["Verifying"] = true;
        await VerifyAsync(path, size, streams > 1 ? sha256 : null, token).ConfigureAwait(false);
    }

    private static async Task<bool> DownloadRangesAsync(HttpClient client, string uri, string path,
        long size, int streams, Hashtable progress, CancellationToken token)
    {
        using (var group = CancellationTokenSource.CreateLinkedTokenSource(token))
        {
            var transfers = new Task[streams];
            for (int index = 0; index < streams; index++)
                transfers[index] = CopyRangeAsync(client, uri, path, size, size * index / streams,
                    size * (index + 1) / streams, progress, group);

            Task all = Task.WhenAll(transfers);
            try { await all.ConfigureAwait(false); }
            catch
            {
                token.ThrowIfCancellationRequested();
                if (all.Exception != null)
                    foreach (Exception error in all.Exception.InnerExceptions)
                        if (error is RangeUnavailableException)
                            return false;
                throw;
            }
        }
        return true;
    }

    private static async Task CopyRangeAsync(HttpClient client, string uri, string path, long size,
        long start, long end, Hashtable progress, CancellationTokenSource group)
    {
        try { await CopyAsync(client, uri, path, size, start, end, true, null, progress, group.Token).ConfigureAwait(false); }
        catch { group.Cancel(); throw; }
    }

    private static void AddBytes(Hashtable progress, long delta)
    {
        lock (progress.SyncRoot)
            progress["Bytes"] = (long)progress["Bytes"] + delta;
    }

    private static async Task CopyAsync(HttpClient client, string uri, string path, long size,
        long start, long end, bool ranged, string sha256, Hashtable progress, CancellationToken token)
    {
        byte[] buffer = new byte[BufferSize];
        long offset = start;
        for (int attempt = 0; ; attempt++)
        {
            token.ThrowIfCancellationRequested();
            using (var request = new HttpRequestMessage(HttpMethod.Get, uri))
            using (var timeout = CancellationTokenSource.CreateLinkedTokenSource(token))
            using (var hash = String.IsNullOrEmpty(sha256) ? null : new SHA256Cng())
            {
                if (ranged)
                    request.Headers.Range = new RangeHeaderValue(offset, end - 1);
                try
                {
                    timeout.CancelAfter(TimeoutMs);
                    using (var response = await client.SendAsync(request, HttpCompletionOption.ResponseHeadersRead,
                        timeout.Token).ConfigureAwait(false))
                    using (timeout.Token.Register(response.Dispose))
                    {
                        int status = (int)response.StatusCode;
                        if (ranged && (response.StatusCode == HttpStatusCode.OK || status == 416))
                            throw new RangeUnavailableException();
                        if (status == 408 || status == 429 || status >= 500)
                            throw new IOException("Download server returned HTTP " + status + ".");
                        if (!response.IsSuccessStatusCode)
                            throw new InvalidOperationException("Download server returned HTTP " + status + ".");
                        var range = response.Content.Headers.ContentRange;
                        if (ranged && (status != 206 || range == null || range.Unit != "bytes"
                            || range.From != offset || range.To != end - 1 || range.Length != size))
                            throw new RangeUnavailableException();
                        if (response.Content.Headers.ContentLength.HasValue &&
                            response.Content.Headers.ContentLength.Value != end - offset)
                            throw new InvalidDataException("Download server returned an unexpected file size.");

                        using (var input = await response.Content.ReadAsStreamAsync().ConfigureAwait(false))
                        using (var output = new FileStream(path, ranged ? FileMode.Open : FileMode.Truncate,
                            FileAccess.Write, FileShare.Write, 65536, true))
                        {
                            output.Position = offset;
                            while (offset < end)
                            {
                                timeout.CancelAfter(TimeoutMs);
                                int count = await input.ReadAsync(buffer, 0, (int)Math.Min(buffer.Length, end - offset),
                                    timeout.Token).ConfigureAwait(false);
                                timeout.CancelAfter(-1);
                                if (count == 0)
                                    throw new EndOfStreamException("The download ended before all expected bytes arrived.");
                                await output.WriteAsync(buffer, 0, count, token).ConfigureAwait(false);
                                if (hash != null)
                                    hash.TransformBlock(buffer, 0, count, null, 0);
                                offset += count;
                                AddBytes(progress, count);
                            }
                            if (!response.Content.Headers.ContentLength.HasValue)
                            {
                                timeout.CancelAfter(TimeoutMs);
                                if (await input.ReadAsync(buffer, 0, 1, timeout.Token).ConfigureAwait(false) != 0)
                                    throw new InvalidDataException("Download server sent more bytes than expected.");
                            }
                        }
                    }
                    if (hash != null)
                        ValidateChecksum(hash, sha256, path);
                    return;
                }
                catch (Exception error)
                {
                    token.ThrowIfCancellationRequested();
                    bool retryable = error is IOException || error is HttpRequestException
                        || error is OperationCanceledException || timeout.IsCancellationRequested;
                    if (!retryable || attempt == 2 || offset == end)
                    {
                        if (timeout.IsCancellationRequested)
                            throw new IOException("The download connection timed out.", error);
                        throw;
                    }
                    if (!ranged)
                    {
                        AddBytes(progress, -offset);
                        offset = 0;
                    }
                }
            }
            await Task.Delay(400 * (1 << attempt), token).ConfigureAwait(false);
        }
    }

    private static async Task VerifyAsync(string path, long size, string sha256, CancellationToken token)
    {
        using (var file = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read,
            BufferSize, FileOptions.Asynchronous | FileOptions.SequentialScan))
        {
            byte[] buffer = new byte[BufferSize];
            if (file.Length != size || file.Read(buffer, 0, 4) != 4 ||
                buffer[0] != 'G' || buffer[1] != 'G' || buffer[2] != 'U' || buffer[3] != 'F')
                throw new InvalidDataException("The downloaded file has an invalid size or GGUF header.");
            if (String.IsNullOrEmpty(sha256))
                return;
            file.Position = 0;
            using (var hash = new SHA256Cng())
            {
                int count;
                while ((count = await file.ReadAsync(buffer, 0, buffer.Length, token).ConfigureAwait(false)) != 0)
                    hash.TransformBlock(buffer, 0, count, null, 0);
                ValidateChecksum(hash, sha256, path);
            }
        }
    }

    private static void ValidateChecksum(HashAlgorithm hash, string expected, string path)
    {
        hash.TransformFinalBlock(new byte[0], 0, 0);
        string digest = BitConverter.ToString(hash.Hash).Replace("-", "");
        if (!String.Equals(digest, expected, StringComparison.OrdinalIgnoreCase))
            throw new InvalidDataException("Checksum verification failed for " + Path.GetFileName(path) + ".");
    }
}
