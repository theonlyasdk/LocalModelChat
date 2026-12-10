#requires -PSEdition Desktop
$ErrorActionPreference = 'Stop'
$script:passed = 0
$script:failed = 0

function Test-Case([string]$Name, [scriptblock]$Body) {
    try {
        & $Body
        $script:passed++
        Write-Output "  PASS  $Name"
    } catch {
        $script:failed++
        Write-Output "  FAIL  $Name"
        Write-Output "        $($_.Exception.Message)"
    }
}

function Assert-Equal($Expected, $Actual, [string]$Message = '') {
    if ($Expected -ne $Actual) {
        throw "Expected [$Expected] but got [$Actual]. $Message"
    }
}

function Assert-True([bool]$Condition, [string]$Message = 'Condition was false.') {
    if (-not $Condition) { throw $Message }
}

function Assert-Throws([scriptblock]$Body, [string]$Pattern = '') {
    $thrown = $false
    $message = ''
    try { & $Body }
    catch { $thrown = $true; $message = $_.Exception.Message }
    if (-not $thrown) { throw 'Expected an exception, but none was thrown.' }
    if ($Pattern -and $message -notmatch $Pattern) {
        throw "Exception [$message] did not match [$Pattern]."
    }
}

function Write-TestGgufString([IO.BinaryWriter]$Writer, [string]$Value) {
    $bytes = [Text.Encoding]::UTF8.GetBytes($Value)
    $Writer.Write([uint64]$bytes.Length)
    $Writer.Write($bytes)
}

function Write-TestGgufValue([IO.BinaryWriter]$Writer, [int]$Type, $Value) {
    $Writer.Write([uint32]$Type)
    switch ($Type) {
        4 { $Writer.Write([uint32]$Value); break }
        5 { $Writer.Write([int32]$Value); break }
        6 { $Writer.Write([single]$Value); break }
        7 { $Writer.Write([byte][bool]$Value); break }
        8 { Write-TestGgufString $Writer ([string]$Value); break }
        9 {
            $items = @($Value)
            $Writer.Write([uint32]8)
            $Writer.Write([uint64]$items.Count)
            foreach ($item in $items) { Write-TestGgufString $Writer ([string]$item) }
            break
        }
        10 { $Writer.Write([uint64]$Value); break }
        11 { $Writer.Write([int64]$Value); break }
        12 { $Writer.Write([double]$Value); break }
        default { throw "Unsupported test GGUF type $Type" }
    }
}

function New-TestGguf([string]$Path, [object[]]$Metadata = @(), [int]$Version = 3) {
    $stream = [IO.File]::Create($Path)
    $writer = [IO.BinaryWriter]::new($stream, [Text.Encoding]::UTF8)
    try {
        $writer.Write([Text.Encoding]::ASCII.GetBytes('GGUF'))
        $writer.Write([uint32]$Version)
        $writer.Write([uint64]0)
        $writer.Write([uint64]$Metadata.Count)
        foreach ($entry in $Metadata) {
            Write-TestGgufString $writer ([string]$entry.Key)
            Write-TestGgufValue $writer ([int]$entry.Type) $entry.Value
        }
    } finally { $writer.Dispose() }
}

function New-TestHeader([string]$Path) {
    [IO.File]::WriteAllBytes($Path, [byte[]](0x47, 0x47, 0x55, 0x46, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
}

function New-TestMetadata([string]$Name = 'Test Model', [uint32]$Context = 131072) {
    return @(
        @{ Key = 'general.architecture'; Type = 8; Value = 'llama' }
        @{ Key = 'general.name'; Type = 8; Value = $Name }
        @{ Key = 'general.file_type'; Type = 4; Value = [uint32]15 }
        @{ Key = 'llama.context_length'; Type = 4; Value = [uint32]$Context }
        @{ Key = 'llama.expert_count'; Type = 4; Value = [uint32]8 }
        @{ Key = 'llama.block_count'; Type = 4; Value = [uint32]32 }
        @{ Key = 'tokenizer.ggml.tokens'; Type = 9; Value = @('a', 'b', 'c') }
    )
}

$repoRoot = Split-Path $PSScriptRoot -Parent
$script:tempRoot = Join-Path ([IO.Path]::GetTempPath()) ('LocalModelChatTests-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($script:tempRoot)
$folder = Join-Path $script:tempRoot 'data'
[void][IO.Directory]::CreateDirectory($folder)

. (Join-Path $repoRoot 'src/Common.ps1')
. (Join-Path $repoRoot 'src/SettingsStore.ps1')
. (Join-Path $repoRoot 'src/Gguf.ps1')

$originalModelRoot = $env:LOCALMODELCHAT_MODEL_ROOT
$originalCli = $env:LOCALMODELCHAT_OPENCODE_CLI
$originalSettings = $script:localModelChatSettings

try {
    Write-Output 'Common helpers'

    Test-Case 'app version is semantic' {
        Assert-True ($script:appVersion -match '^\d+\.\d+\.\d+$') "Version was '$($script:appVersion)'."
    }

    Test-Case 'data root matches the Atomic Chat location' {
        Assert-Equal (Join-Path $env:APPDATA 'Atomic Chat\data') (Get-LocalModelChatDataRoot)
    }

    Test-Case 'quotes a single argument with spaces' {
        Assert-Equal '"two words"' (ConvertTo-ProcessArgument 'two words')
    }

    Test-Case 'leaves a simple argument alone' {
        Assert-Equal 'plain' (ConvertTo-ProcessArgument 'plain')
    }

    Test-Case 'quotes an empty argument' {
        Assert-Equal '""' (ConvertTo-ProcessArgument '')
    }

    Test-Case 'escapes embedded quotes' {
        Assert-Equal '"say \"hi\""' (ConvertTo-ProcessArgument 'say "hi"')
    }

    Test-Case 'keeps backslashes that are not before a quote' {
        Assert-Equal '"a\b c"' (ConvertTo-ProcessArgument 'a\b c')
    }

    Test-Case 'doubles a trailing backslash before the closing quote' {
        Assert-Equal '"C:\path with space\\"' (ConvertTo-ProcessArgument 'C:\path with space\')
    }

    Test-Case 'joins an argument list' {
        Assert-Equal '"a b" c' (ConvertTo-ProcessArgumentList @('a b', 'c'))
    }

    Test-Case 'flattens nested argument arrays' {
        Assert-Equal '"a b" c "d e"' (ConvertTo-ProcessArgumentList @('a b', @('c', 'd e')))
    }

    Test-Case 'honors the model root environment variable' {
        $candidate = Join-Path $script:tempRoot 'env-models'
        $env:LOCALMODELCHAT_MODEL_ROOT = $candidate
        try { Assert-Equal ([IO.Path]::GetFullPath($candidate)) (Resolve-LocalModelChatModelRoot) }
        finally { $env:LOCALMODELCHAT_MODEL_ROOT = $originalModelRoot }
    }

    Test-Case 'uses the configured model root' {
        $candidate = Join-Path $script:tempRoot 'settings-models'
        $script:localModelChatSettings = @{ ModelRoot = $candidate; TunedModelPath = '' }
        Assert-Equal ([IO.Path]::GetFullPath($candidate)) (Resolve-LocalModelChatModelRoot)
    }

    Test-Case 'falls back to the Atomic Chat model library' {
        $script:localModelChatSettings = @{ ModelRoot = ''; TunedModelPath = '' }
        Assert-Equal (Join-Path $env:APPDATA 'Atomic Chat\data\llamacpp\models') (Resolve-LocalModelChatModelRoot)
    }

    Test-Case 'uses the configured tuned model path' {
        $candidate = Join-Path $script:tempRoot 'tuned.gguf'
        $script:localModelChatSettings = @{ ModelRoot = ''; TunedModelPath = $candidate }
        Assert-Equal ([IO.Path]::GetFullPath($candidate)) (Resolve-LocalModelChatTunedModelPath)
    }

    Test-Case 'places the default tuned model under the model root' {
        $root = Join-Path $script:tempRoot 'root-models'
        $script:localModelChatSettings = @{ ModelRoot = ''; TunedModelPath = '' }
        $script:modelRoot = $root
        Assert-Equal (Join-Path $root 'AtomicChat\gemma-4-26B-A4B-it-Q4_K_M\model.gguf') (Resolve-LocalModelChatTunedModelPath)
    }

    Test-Case 'finds the CLI from its environment variable' {
        $fake = Join-Path $script:tempRoot 'opencode.exe'
        [IO.File]::WriteAllText($fake, '')
        $env:LOCALMODELCHAT_OPENCODE_CLI = $fake
        try { Assert-Equal (Get-Item -LiteralPath $fake).FullName (Find-OpenCodeCli) }
        finally { $env:LOCALMODELCHAT_OPENCODE_CLI = $originalCli }
    }

    Write-Output 'Settings'
    $script:localModelChatSettings = $originalSettings

    Test-Case 'merges saved values over defaults' {
        $defaults = @{ A = 1; B = 'x'; C = @(); D = $true }
        $loaded = [pscustomobject]@{ A = 2; B = $null; C = @('z'); Extra = 'ignored' }
        $merged = Merge-LocalModelChatSettings $defaults $loaded
        Assert-Equal 2 $merged.A
        Assert-Equal 'x' $merged.B
        Assert-Equal 'z' $merged.C[0]
        Assert-Equal 1 $merged.C.Count
        Assert-True $merged.D
        Assert-True (-not $merged.ContainsKey('Extra')) 'Unknown keys should not be merged.'
    }

    Test-Case 'keeps defaults when saved settings are null' {
        $merged = Merge-LocalModelChatSettings @{ A = 1 } $null
        Assert-Equal 1 $merged.A
    }

    Test-Case 'normalizes a server URL' {
        Assert-Equal 'http://127.0.0.1:11434/v1' (Resolve-LocalModelChatServerUrl 'http://127.0.0.1:11434/v1/')
    }

    Test-Case 'rejects a non-HTTP server URL' {
        Assert-Throws { Resolve-LocalModelChatServerUrl 'ftp://example.com/v1' } 'HTTP or HTTPS'
    }

    Test-Case 'rejects credentials in the server URL' {
        Assert-Throws { Resolve-LocalModelChatServerUrl 'http://user:pass@example.com/v1' } 'HTTP or HTTPS'
    }

    Test-Case 'rejects a query in the server URL' {
        Assert-Throws { Resolve-LocalModelChatServerUrl 'http://example.com/v1?x=1' } 'HTTP or HTTPS'
    }

    Write-Output 'GGUF metadata'
    $ggufDir = Join-Path $script:tempRoot 'gguf'
    [void][IO.Directory]::CreateDirectory($ggufDir)

    Test-Case 'reads metadata, strings, and arrays' {
        $path = Join-Path $ggufDir 'metadata.gguf'
        New-TestGguf -Path $path -Metadata (New-TestMetadata)
        $read = Read-GgufMetadata $path
        Assert-Equal 3 $read.Version
        Assert-Equal 'llama' $read.Metadata['general.architecture']
        Assert-Equal 'Test Model' $read.Metadata['general.name']
        Assert-Equal 131072 $read.Metadata['llama.context_length']
    }

    Test-Case 'rejects a non-GGUF file' {
        $path = Join-Path $ggufDir 'not-a-model.gguf'
        [IO.File]::WriteAllText($path, 'plain text that is long enough')
        Assert-Throws { Read-GgufMetadata $path } 'not a GGUF'
    }

    Test-Case 'rejects an unsupported GGUF version' {
        $path = Join-Path $ggufDir 'future.gguf'
        New-TestGguf -Path $path -Metadata (New-TestMetadata) -Version 4
        Assert-Throws { Read-GgufMetadata $path } 'not supported'
    }

    Test-Case 'extracts model details from metadata' {
        $info = Get-GgufModelInfo (Join-Path $ggufDir 'metadata.gguf')
        Assert-Equal 'llama' $info.Architecture
        Assert-Equal 'Test Model' $info.Name
        Assert-Equal 'Q4_K_M' $info.Quant
        Assert-Equal 8 $info.ExpertCount
        Assert-Equal 32 $info.BlockCount
        Assert-Equal 131072 $info.Context
    }

    Write-Output 'Model validation'

    Test-Case 'accepts the first shard when all shards exist' {
        $shardDir = Join-Path $script:tempRoot 'shards-ok'
        [void][IO.Directory]::CreateDirectory($shardDir)
        New-TestHeader (Join-Path $shardDir 'part-00001-of-00002.gguf')
        New-TestHeader (Join-Path $shardDir 'part-00002-of-00002.gguf')
        $file = Confirm-Gguf (Join-Path $shardDir 'part-00001-of-00002.gguf')
        Assert-Equal 'part-00001-of-00002.gguf' $file.Name
    }

    Test-Case 'rejects a later shard' {
        Assert-Throws { Confirm-Gguf (Join-Path $script:tempRoot 'shards-ok\part-00002-of-00002.gguf') } 'first shard'
    }

    Test-Case 'rejects a missing shard' {
        $shardDir = Join-Path $script:tempRoot 'shards-missing'
        [void][IO.Directory]::CreateDirectory($shardDir)
        New-TestHeader (Join-Path $shardDir 'part-00001-of-00002.gguf')
        Assert-Throws { Confirm-Gguf (Join-Path $shardDir 'part-00001-of-00002.gguf') } 'missing or incomplete'
    }

    Test-Case 'rejects an incomplete file' {
        $path = Join-Path $ggufDir 'short.gguf'
        [IO.File]::WriteAllBytes($path, [byte[]](0x47, 0x47, 0x55, 0x46))
        Assert-Throws { Confirm-Gguf $path } 'not a complete GGUF'
    }

    Test-Case 'rejects a non-GGUF extension' {
        $path = Join-Path $ggufDir 'model.txt'
        [IO.File]::WriteAllText($path, 'not a model')
        Assert-Throws { Confirm-Gguf $path } 'GGUF model file'
    }

    Test-Case 'rejects an mmproj file' {
        $path = Join-Path $ggufDir 'mmproj-vision.gguf'
        New-TestHeader $path
        Assert-Throws { Confirm-Gguf $path } 'main model'
    }

    Test-Case 'accepts a complete model file' {
        $path = Join-Path $ggufDir 'complete.gguf'
        New-TestGguf -Path $path -Metadata (New-TestMetadata)
        $file = Confirm-Gguf $path
        Assert-True ($file.Length -gt 24) 'A valid model should be longer than the header.'
    }

    Write-Output 'Model entries'

    Test-Case 'builds a displayed model entry' {
        $dir = Join-Path $script:tempRoot 'library\HuggingFace\org\test'
        [void][IO.Directory]::CreateDirectory($dir)
        $path = Join-Path $dir 'model.gguf'
        New-TestGguf -Path $path -Metadata (New-TestMetadata)
        $entry = New-ModelEntry -File (Get-Item $path) -ModelRoot (Join-Path $script:tempRoot 'library') -TunedPath ''
        Assert-Equal 'Test Model / Q4_K_M' $entry.Name
        Assert-Equal 'test-model-q4-k-m' $entry.Id
        Assert-Equal 32768 $entry.Context
        Assert-Equal 131072 $entry.NativeContext
        Assert-Equal 'Q4_K_M' $entry.Quant
        Assert-Equal 8 $entry.ExpertCount
        Assert-True $entry.Downloaded
        Assert-True (-not $entry.TunedGemma)
        Assert-Equal '' $entry.Mmproj
    }

    Test-Case 'marks the tuned Gemma file' {
        $dir = Join-Path $script:tempRoot 'tuned'
        [void][IO.Directory]::CreateDirectory($dir)
        $path = Join-Path $dir 'model.gguf'
        New-TestGguf -Path $path -Metadata (New-TestMetadata -Name 'Gemma')
        $entry = New-ModelEntry -File (Get-Item $path) -ModelRoot $dir -TunedPath $path
        Assert-Equal 'Gemma 4 26B A4B / Q4_K_M' $entry.Name
        Assert-Equal 'gemma-4-26b-a4b' $entry.Id
        Assert-Equal 32768 $entry.Context
        Assert-True $entry.TunedGemma
    }

    Test-Case 'finds a sibling mmproj file' {
        $dir = Join-Path $script:tempRoot 'vision'
        [void][IO.Directory]::CreateDirectory($dir)
        $path = Join-Path $dir 'model.gguf'
        New-TestGguf -Path $path -Metadata (New-TestMetadata)
        $mmproj = Join-Path $dir 'mmproj-vision.gguf'
        New-TestHeader $mmproj
        $entry = New-ModelEntry -File (Get-Item $path) -ModelRoot $dir -TunedPath ''
        Assert-Equal $mmproj $entry.Mmproj
    }

    Test-Case 'falls back when metadata is missing' {
        $dir = Join-Path $script:tempRoot 'fallback'
        [void][IO.Directory]::CreateDirectory($dir)
        $path = Join-Path $dir 'mystery.gguf'
        New-TestHeader $path
        $entry = New-ModelEntry -File (Get-Item $path) -ModelRoot $dir -TunedPath ''
        Assert-Equal 'mystery' $entry.Name
        Assert-Equal 16384 $entry.Context
        Assert-Equal '' $entry.Quant
        Assert-Equal 0 $entry.ExpertCount
    }

    Write-Output 'Model weight sizes'

    Test-Case 'returns the size of a single file' {
        $path = Join-Path $ggufDir 'complete.gguf'
        $file = Get-Item $path
        Assert-Equal $file.Length (Get-ModelWeightBytes $file)
    }

    Test-Case 'sums the shards of a split model' {
        $dir = Join-Path $script:tempRoot 'weights'
        [void][IO.Directory]::CreateDirectory($dir)
        $first = Join-Path $dir 'big-00001-of-00002.gguf'
        $second = Join-Path $dir 'big-00002-of-00002.gguf'
        New-TestHeader $first
        New-TestHeader $second
        Assert-Equal 48L (Get-ModelWeightBytes (Get-Item $first))
    }

    Test-Case 'returns null when a shard is missing' {
        $dir = Join-Path $script:tempRoot 'weights-missing'
        [void][IO.Directory]::CreateDirectory($dir)
        $first = Join-Path $dir 'big-00001-of-00003.gguf'
        New-TestHeader $first
        New-TestHeader (Join-Path $dir 'big-00002-of-00003.gguf')
        Assert-Equal $null (Get-ModelWeightBytes (Get-Item $first))
    }
} finally {
    $env:LOCALMODELCHAT_MODEL_ROOT = $originalModelRoot
    $env:LOCALMODELCHAT_OPENCODE_CLI = $originalCli
    $script:localModelChatSettings = $originalSettings
    Remove-Item -LiteralPath $script:tempRoot -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Output ''
Write-Output "$($script:passed) passed, $($script:failed) failed."
if ($script:failed -gt 0) { exit 1 }
