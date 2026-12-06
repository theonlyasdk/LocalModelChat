function Test-LocalModelChatLibraryPath([string]$Path) {
    $library = [IO.Path]::GetFullPath($modelRoot).TrimEnd('\')
    if (-not [IO.Path]::GetFullPath($Path).StartsWith("$library\", [StringComparison]::OrdinalIgnoreCase)) { return $false }
    $item = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
    while ($item -and $item.FullName.Length -ge $library.Length) {
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { return $false }
        $parent = if ($item.PSIsContainer) { $item.Parent } else { $item.Directory }
        $item = $parent
    }
    return $true
}

function Get-LocalModelChatLibraryRows {
    foreach ($entry in $picker.Items) {
        $file = Get-Item -LiteralPath $entry.Path -ErrorAction SilentlyContinue
        $insideLibrary = Test-LocalModelChatLibraryPath $entry.Path
        $active = $script:server -and $script:activeModel.Path -eq $entry.Path
        $bytes = if ($file) { Get-ModelWeightBytes $file }
        $size = if ($bytes) { Format-DownloadSize $bytes } elseif ($file) { 'Incomplete GGUF' } else { 'File unavailable' }
        $source = if ($entry.Downloaded) { 'Hugging Face download' }
            elseif ($insideLibrary) { 'Model library' } else { 'Added from disk' }
        [pscustomobject]@{
            Entry = $entry; Name = $entry.Name; Path = $entry.Path; Info = "$source / $size"
            CanLocate = [bool]$file; CanRemove = -not $active; CanRedownload = $insideLibrary -and $entry.Downloaded -and -not $active
            RemoveLabel = if ($insideLibrary) { 'Delete model files' } else { 'Remove from picker' }
        }
    }
}

function Update-LocalModelChatLibrary {
    $known = @{}
    for ($index = $picker.Items.Count - 1; $index -ge 0; $index--) {
        $entry = $picker.Items[$index]
        if (-not (Test-Path -LiteralPath $entry.Path -PathType Leaf) -and
            -not ($script:server -and $script:activeModel.Path -eq $entry.Path)) {
            $picker.Items.RemoveAt($index)
        } else { $known[$entry.Path] = $true }
    }
    $files = Get-ChildItem -LiteralPath $modelRoot -Recurse -File -Filter '*.gguf' -ErrorAction SilentlyContinue |
        Where-Object {
            $_.Name -notmatch $auxiliaryFile -and
            $_.FullName -notmatch '[\\/](sentence-transformer[^\\/]*|parakeet[^\\/]*|\.(?:incoming|previous)-[a-f0-9]{32})[\\/]'
        }
    foreach ($file in $files) {
        if (-not $known.ContainsKey($file.FullName)) { [void]$picker.Items.Add((New-ModelEntry $file)) }
    }
    if (-not $picker.SelectedItem -and $picker.Items.Count) { $picker.SelectedIndex = 0 }
    Update-LibrarySummary
    Update-ModelMemory
    Update-Buttons
}

function Remove-LocalModelChatLibraryModel($Owner, $Entry) {
    if ($script:server -and $script:activeModel.Path -eq $Entry.Path) {
        throw 'Stop the server before removing the active model.'
    }
    $inLibrary = Test-LocalModelChatLibraryPath $Entry.Path
    $file = Get-Item -LiteralPath $Entry.Path -ErrorAction SilentlyContinue
    if (-not $inLibrary -or -not $file) {
        $choice = Show-LocalModelChatDialog -Owner $Owner -Title 'Remove model from picker?' -Message "Remove '$($Entry.Name)' from this session's picker? Its files stay on disk." -Accept 'Remove' -Cancel 'Keep model'
        if (-not $choice.Accepted) { return $false }
        $picker.Items.Remove($Entry)
        if (-not $picker.SelectedItem -and $picker.Items.Count) { $picker.SelectedIndex = 0 }
        Update-LibrarySummary
        Update-Buttons
        return $true
    }

    $parts = @($file)
    if ($file.Name -match '^(.*)-00001-of-(\d{5})\.gguf$') {
        $prefix = [regex]::Escape($Matches[1])
        $total = $Matches[2]
        $parts = @(Get-ChildItem -LiteralPath $file.DirectoryName -File -Filter '*.gguf' |
            Where-Object Name -Match "^$prefix-\d{5}-of-$total\.gguf$")
    }
    $choice = Show-LocalModelChatDialog -Owner $Owner -Title 'Delete model files?' -Message "Move $($parts.Count) GGUF file(s) for '$($Entry.Name)' to the Recycle Bin?`n`n$($file.DirectoryName)" -Accept 'Delete files' -Cancel 'Keep model' -Kind Danger
    if (-not $choice.Accepted) { return $false }
    if ($script:server -and $script:activeModel.Path -eq $Entry.Path) { throw 'Stop the server before deleting the active model.' }
    foreach ($part in $parts) {
        if (-not (Test-LocalModelChatLibraryPath $part.FullName)) { throw 'The model files changed while confirmation was open.' }
    }
    Add-Type -AssemblyName Microsoft.VisualBasic
    foreach ($part in ($parts | Sort-Object { $_.FullName -eq $Entry.Path })) {
        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($part.FullName,
            [Microsoft.VisualBasic.FileIO.UIOption]::OnlyErrorDialogs,
            [Microsoft.VisualBasic.FileIO.RecycleOption]::SendToRecycleBin,
            [Microsoft.VisualBasic.FileIO.UICancelOption]::ThrowException)
    }
    if ($Entry.Downloaded) {
        $remaining = @(Get-ChildItem -LiteralPath $file.DirectoryName -Force)
        if (-not ($remaining | Where-Object Name -NE 'LocalModelChatSource.json')) {
            [IO.File]::Delete((Join-Path $file.DirectoryName 'LocalModelChatSource.json'))
            [IO.Directory]::Delete($file.DirectoryName)
        }
    }
    Update-LocalModelChatLibrary
    return $true
}

function Get-LocalModelChatDownloadRecord($Entry) {
    if (-not $Entry.Downloaded -or -not (Test-LocalModelChatLibraryPath $Entry.Path)) { return }
    $recordPath = Join-Path ([IO.Path]::GetDirectoryName($Entry.Path)) 'LocalModelChatSource.json'
    if ([IO.File]::Exists($recordPath)) {
        try { return ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($recordPath)) }
        catch { throw 'The saved source could not be read. Use the downloader to find the original variant.' }
    }
}

function New-LocalModelChatReinstallPayload($Entry, $Source) {
    if (-not $Entry.Downloaded -or -not (Test-LocalModelChatLibraryPath $Entry.Path)) { throw 'Choose a downloaded model in the library.' }
    $filename = ([string]$Source.SourcePath -split '/')[-1]
    $destination = Get-HubDownloadPath $Source.Repo $Source.SourcePath
    if ((Join-Path $destination $filename) -ne $Entry.Path -or -not $Source.Files -or $Source.Revision -notmatch '^[0-9a-f]{40}$') {
        throw 'The source does not match the downloaded GGUF.'
    }
    $files = @($Source.Files)
    $bytes = [long]($files | Measure-Object -Property size -Sum).Sum
    if ($bytes -lt 24) { throw 'Hugging Face did not provide valid file sizes for this model.' }
    return @{
        Repo = $Source.Repo; Revision = $Source.Revision; Reinstall = $true
        Variant = @{
            Destination = $destination; EntryPath = $Entry.Path; Name = $Entry.Name
            SourcePath = $Source.SourcePath; Files = $files; Bytes = $bytes
        }
    }
}
