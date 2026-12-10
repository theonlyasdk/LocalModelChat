$script:appName = 'Local Model Chat'
$script:appVersion = '1.2.0'

function Get-LocalModelChatLogPath {
    return (Join-Path $folder 'app.log')
}

function Write-LocalModelChatLog {
    param(
        [Parameter(Mandatory)][string]$Message,
        [ValidateSet('Info', 'Warning', 'Error')][string]$Level = 'Info'
    )
    try {
        $logPath = Get-LocalModelChatLogPath
        $directory = [IO.Path]::GetDirectoryName($logPath)
        if ($directory) { [void][IO.Directory]::CreateDirectory($directory) }
        $file = [IO.FileInfo]::new($logPath)
        if ($file.Exists -and $file.Length -gt 1MB) {
            [IO.File]::Delete("$logPath.1")
            [IO.File]::Move($logPath, "$logPath.1")
        }
        $line = '{0:yyyy-MM-dd HH:mm:ss} [{1}] {2}{3}' -f [DateTime]::Now, $Level, $Message, [Environment]::NewLine
        [IO.File]::AppendAllText($logPath, $line, [Text.UTF8Encoding]::new($false))
    } catch {
        Write-Verbose "Could not write the application log: $($_.Exception.Message)"
    }
}

# Windows argv quoting rules: wrap in quotes and double the backslashes that precede a quote.
function ConvertTo-ProcessArgument([string]$Value) {
    if ($null -eq $Value) { return '""' }
    if ($Value -and $Value -notmatch '[\s"]') { return $Value }
    $builder = [Text.StringBuilder]::new()
    [void]$builder.Append('"')
    $backslashes = 0
    foreach ($character in $Value.ToCharArray()) {
        if ($character -eq '\') { $backslashes++; continue }
        if ($character -eq '"') {
            [void]$builder.Append('\', ($backslashes * 2) + 1)
            [void]$builder.Append('"')
            $backslashes = 0
            continue
        }
        if ($backslashes) { [void]$builder.Append('\', $backslashes); $backslashes = 0 }
        [void]$builder.Append($character)
    }
    if ($backslashes) { [void]$builder.Append('\', $backslashes * 2) }
    [void]$builder.Append('"')
    return $builder.ToString()
}

function ConvertTo-ProcessArgumentList([object[]]$Arguments) {
    $parts = foreach ($argument in $Arguments) {
        foreach ($item in @($argument)) { ConvertTo-ProcessArgument ([string]$item) }
    }
    return ($parts -join ' ')
}

function Find-OpenCodeCli {
    $candidates = @()
    if ($env:LOCALMODELCHAT_OPENCODE_CLI) { $candidates += $env:LOCALMODELCHAT_OPENCODE_CLI }
    $candidates += @(
        (Join-Path $env:APPDATA 'npm\node_modules\@opencode\cli\bin\opencode.exe')
        (Join-Path $env:LOCALAPPDATA 'Programs\opencode\opencode.exe')
    )
    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path -LiteralPath $candidate -PathType Leaf)) {
            return (Get-Item -LiteralPath $candidate).FullName
        }
    }
    foreach ($name in 'opencode.exe', 'opencode') {
        $command = Get-Command $name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($command) { return $command.Source }
    }
    $where = Get-Command 'where.exe' -CommandType Application -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if ($where) {
        $found = & $where.Source opencode 2>$null | Where-Object { $_ -match '\.exe$' } | Select-Object -First 1
        if ($found) { return $found }
    }
}

function Get-LocalModelChatDataRoot {
    return (Join-Path $env:APPDATA 'Atomic Chat\data')
}

function Resolve-LocalModelChatModelRoot {
    if ($env:LOCALMODELCHAT_MODEL_ROOT) {
        return [IO.Path]::GetFullPath($env:LOCALMODELCHAT_MODEL_ROOT)
    }
    $configured = [string]$script:localModelChatSettings.ModelRoot
    if ($configured) { return [IO.Path]::GetFullPath($configured) }
    return (Join-Path $env:APPDATA 'Atomic Chat\data\llamacpp\models')
}

function Resolve-LocalModelChatTunedModelPath {
    $configured = [string]$script:localModelChatSettings.TunedModelPath
    if ($configured) { return [IO.Path]::GetFullPath($configured) }
    return (Join-Path $script:modelRoot 'AtomicChat\gemma-4-26B-A4B-it-Q4_K_M\model.gguf')
}
