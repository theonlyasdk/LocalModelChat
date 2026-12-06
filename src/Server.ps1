function New-ModelEntry([IO.FileInfo]$File) {
    $isGemma = $File.FullName -eq $gemmaPath
    $name = if ($isGemma) { 'Gemma 4 26B A4B / Q4_K_M' }
        elseif ($File.BaseName -eq 'model') { $File.Directory.Name }
        else { $File.BaseName }
    $id = if ($isGemma) { 'gemma-4-26b-a4b' }
        else { ($name.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-') }
    if (-not $id) { $id = 'local-model' }
    $context = if ($isGemma) { 32768 } else { 16384 }
    [pscustomobject]@{
        Path = $File.FullName
        Name = $name
        Id = $id
        Context = $context
        TunedGemma = $isGemma
        Downloaded = $File.FullName.StartsWith((Join-Path $modelRoot 'HuggingFace\'), [StringComparison]::OrdinalIgnoreCase)
    }
}

function Get-ModelWeightBytes([IO.FileInfo]$File) {
    if ($File.Name -notmatch '^(.*)-00001-of-(\d{5})\.gguf$') { return $File.Length }
    $prefix = $Matches[1]
    $count = [int]$Matches[2]
    if ($count -lt 1) { return $null }
    $bytes = 0L
    for ($shard = 1; $shard -le $count; $shard++) {
        $name = '{0}-{1:00000}-of-{2:00000}.gguf' -f $prefix, $shard, $count
        $part = Get-Item -LiteralPath (Join-Path $File.DirectoryName $name) -ErrorAction SilentlyContinue
        if (-not $part -or $part.PSIsContainer -or $part.Length -lt 24) { return $null }
        $bytes += $part.Length
    }
    return $bytes
}

function Get-ServerAddresses {
    foreach ($adapter in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        if ($adapter.OperationalStatus -ne 'Up' -or $adapter.NetworkInterfaceType -eq 'Loopback') { continue }
        foreach ($entry in $adapter.GetIPProperties().UnicastAddresses) {
            $address = $entry.Address
            if ($address.AddressFamily -eq 'InterNetwork' -and
                -not [Net.IPAddress]::IsLoopback($address) -and $address.IPAddressToString -notlike '169.254.*') {
                $address.IPAddressToString
            }
        }
    }
}
$script:server = $null
$script:client = $null
$script:ready = $false
$script:log = $null

function Stop-Gemma {
    if ($script:server -and -not $script:server.HasExited) {
        Stop-Process -InputObject $script:server -ErrorAction SilentlyContinue
    }
    $script:server = $null
    $script:ready = $false
    $script:reportedContext = $null
    $script:client = $null
}

function Confirm-Gguf([string]$Path) {
    $file = Get-Item -LiteralPath $Path -ErrorAction Stop
    if ($file.PSIsContainer -or $file.Extension -ne '.gguf') { throw 'Choose a GGUF model file.' }
    if ($file.Name -match '^(mmproj|mtp)[-.]') { throw 'Choose the main model GGUF file.' }
    if ($file.Name -match '^(.*)-(\d{5})-of-(\d{5})\.gguf$') {
        $prefix = $Matches[1]
        $index = [int]$Matches[2]
        $count = [int]$Matches[3]
        if ($index -ne 1 -or $count -lt 1) { throw 'Choose the first shard of the GGUF model.' }
        for ($shard = 1; $shard -le $count; $shard++) {
            $name = '{0}-{1:00000}-of-{2:00000}.gguf' -f $prefix, $shard, $count
            $part = Get-Item -LiteralPath (Join-Path $file.DirectoryName $name) -ErrorAction SilentlyContinue
            if (-not $part -or $part.PSIsContainer -or $part.Length -lt 24) {
                throw "A model shard is missing or incomplete: $name"
            }
        }
    }
    $stream = [IO.File]::Open($file.FullName, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
    try {
        $magic = New-Object byte[] 4
        if ($stream.Length -lt 24 -or $stream.Read($magic, 0, 4) -ne 4 -or
            [Text.Encoding]::ASCII.GetString($magic) -ne 'GGUF') {
            throw 'This file is not a complete GGUF model. Check the download.'
        }
    } finally { $stream.Dispose() }
    return $file
}

function Resolve-LocalModelChatRuntime([string]$Source = $script:localModelChatSettings.RuntimeSource) {
    $device = $null
    if ($source -eq 'Custom') {
        if ($script:localModelChatSettings.RuntimePath -and (Test-Path -LiteralPath $script:localModelChatSettings.RuntimePath -PathType Leaf)) {
            $exe = Get-Item -LiteralPath $script:localModelChatSettings.RuntimePath
        }
    } elseif ($source -eq 'Managed') {
        $exe = Get-LocalModelChatManagedRuntime $script:localModelChatSettings.RuntimePackage
        if ($script:localModelChatSettings.RuntimePackage -eq 'cpu') { $device = 'none' }
    } else {
        $runtimes = Get-ChildItem (Join-Path $data 'llamacpp-upstream\backends') -Recurse -Filter llama-server.exe -ErrorAction SilentlyContinue |
            Sort-Object { [int]([regex]::Match($_.FullName, '\\b(\d+)\\').Groups[1].Value) } -Descending
        $exe = $runtimes | Where-Object FullName -Match '\\win-cuda-[^\\]+\\' | Select-Object -First 1
        $device = 'CUDA0'
        if (-not $exe) {
            $exe = $runtimes | Where-Object FullName -Match '\\win-cpu-[^\\]+\\' | Select-Object -First 1
            $device = 'none'
            if (-not $exe) {
                $systemRuntime = Get-Command 'llama-server.exe' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($systemRuntime) {
                    $exe = Get-Item -LiteralPath $systemRuntime.Source
                    $device = $null
                } else {
                    $exe = Get-LocalModelChatManagedRuntime 'cpu'
                    if (-not $exe) {
                        $exe = Get-LocalModelChatManagedRuntime 'vulkan'
                        $device = $null
                    }
                }
            }
        }
    }
    if ($script:localModelChatSettings.RuntimeDevice -eq 'CPU only') { $device = 'none' }
    return @{ Executable = $exe; Device = $device }
}

function Start-Gemma($selection, [hashtable]$settings = @{}, [switch]$ForceStandard, [switch]$LanAccess) {
    if (-not $selection -or -not (Test-Path -LiteralPath $selection.Path -PathType Leaf)) {
        throw 'Select an existing GGUF model.'
    }
    $null = Confirm-Gguf $selection.Path
    $script:activeModel = $selection
    $script:activeSettings = $settings
    $script:activeContext = $selection.Context
    $script:reportedContext = $null
    if ($settings.ContainsKey('ContextSize')) { $script:activeContext = $settings.ContextSize }
    $runtime = Resolve-LocalModelChatRuntime
    $exe = $runtime.Executable
    $device = $runtime.Device
    if (-not $exe) { throw 'No llama-server runtime found. Open Settings to install one or choose an existing llama-server.exe.' }
    if ($settings.ContainsKey('GpuLayers') -and $settings.GpuLayers -eq 0) { $device = 'none' }
    if ($device -eq 'none' -and $settings.GpuLayers -gt 0) {
        throw 'The selected runtime is configured for CPU only. Clear GPU layers or set it to 0.'
    }
    if ($device -eq 'none' -and $settings.ExpertCache -gt 0) {
        throw 'GPU expert cache requires GPU offload. Set the expert cache to 0 for CPU mode.'
    }
    $script:lanEnabled = $LanAccess.IsPresent
    $bindAddress = if ($script:lanEnabled) { [Net.IPAddress]::Any } else { [Net.IPAddress]::Loopback }
    $listener = [Net.Sockets.TcpListener]::new($bindAddress, 0)
    $listener.Start()
    try { $script:port = $listener.LocalEndpoint.Port } finally { $listener.Stop() }
    $port = $script:port
    $script:url = "http://127.0.0.1:$port"
    $script:key = [guid]::NewGuid().ToString('N')
    $script:headers = @{ Authorization = "Bearer $script:key" }
    New-Item -ItemType Directory -Path $workspace -Force | Out-Null
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
    $script:log = Join-Path $folder "llama-$stamp.log"
    $kvArgs = @()
    $gpuArgs = @()
    if ($selection.TunedGemma -and $device -ne 'none') { $gpuArgs = @('--cpu-moe') }
    $script:gpuProfile = 'standard'
    $smi = Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue
    if ($selection.TunedGemma -and $device -eq 'CUDA0' -and $smi -and -not $ForceStandard) {
        $free = & $smi.Source --id=0 --query-gpu=memory.free --format=csv,noheader,nounits 2>$null |
            Select-Object -First 1
        if ($free -match '^\s*(\d+)\s*$' -and [int]$Matches[1] -ge 7200) {
            $gpuArgs = @('--n-cpu-moe', '23')
            $kvArgs = @('--cache-type-k', 'q8_0', '--cache-type-v', 'q8_0')
            $script:gpuProfile = 'fast'
        }
    }
    if ($settings.ContainsKey('CpuExperts')) {
        $gpuArgs = @('--n-cpu-moe', $settings.CpuExperts)
    }
    if ($settings.ContainsKey('KvType')) {
        $kvArgs = @('--cache-type-k', $settings.KvType, '--cache-type-v', $settings.KvType)
    }
    $optionFlags = @{
        ExpertCache = '--moe-cache-mib'
        PromptCache = '--cache-ram'
        Threads = '--threads'
    }
    foreach ($field in $optionFlags.Keys) {
        if ($settings.ContainsKey($field)) { $gpuArgs += @($optionFlags[$field], $settings[$field]) }
    }
    if ($settings.Count) { $script:gpuProfile = 'custom' }
    if ($device -eq 'none') { $script:gpuProfile = 'CPU' }
    $layers = 'auto'
    if ($settings.ContainsKey('GpuLayers')) { $layers = $settings.GpuLayers }
    if ($device -eq 'none') { $layers = 0 }
    $headroom = 1536
    if ($settings.ContainsKey('Headroom')) { $headroom = $settings.Headroom }
    $batch = 256
    if ($settings.ContainsKey('BatchSize')) { $batch = $settings.BatchSize }
    $microbatch = [Math]::Min(128, $batch)
    $deviceArgs = if ($device) { @('--device', $device) } else { @() }
    $launch = @{
        FilePath = $exe.FullName
        WorkingDirectory = $exe.DirectoryName
        WindowStyle = 'Hidden'
        PassThru = $true
        RedirectStandardError = $script:log
        RedirectStandardOutput = Join-Path $folder "llama-$stamp.stdout.log"
        ArgumentList = @(
            '--model', ('"{0}"' -f $selection.Path), '--alias', $selection.Id
            '--host', $bindAddress.IPAddressToString, '--port', $port, '--api-key', $script:key
            $deviceArgs
            '--gpu-layers', $layers
            $gpuArgs
            $kvArgs
            '--fit', 'on', '--fit-target', $headroom, '--ctx-size', $script:activeContext
            '--parallel', '1', '--batch-size', $batch, '--ubatch-size', $microbatch, '--flash-attn', 'on', '--jinja'
        )
    }
    $script:server = Start-Process @launch
    $script:deadline = [DateTime]::UtcNow.AddMinutes(5)
}

function Test-GemmaReady {
    if ($script:server.HasExited) {
        $tail = (Get-Content -LiteralPath $script:log -Tail 4) -join [Environment]::NewLine
        throw "llama-server exited ($($script:server.ExitCode)). $tail"
    }
    if ([DateTime]::UtcNow -ge $script:deadline) { throw 'The model timed out during loading. See the server log.' }
    try {
        $health = Invoke-RestMethod "$script:url/health" -Headers $script:headers -TimeoutSec 1
        if ($health.status -ne 'ok') { return $false }
        $reply = Invoke-RestMethod "$script:url/v1/models" -Headers $script:headers -TimeoutSec 1
        if ($reply.data.id -contains $script:activeModel.Id) {
            try {
                $props = Invoke-RestMethod "$script:url/props" -Headers $script:headers -TimeoutSec 1
                $contextSize = [long]$props.default_generation_settings.n_ctx
                if ($contextSize -gt 0) { $script:reportedContext = $contextSize }
            } catch {}
            return $true
        }
    } catch {
        # The endpoint is unavailable during model loading.
    }
    return $false
}

function Get-OpenCodeConfig {
    @{
        providers = @{
            'gemma-local' = @{
                name = 'Local llama-server'
                package = '@opencode/ai/providers/openai-compatible'
                settings = @{ baseURL = "$script:url/v1"; apiKey = $script:key }
                models = @{
                    ($script:activeModel.Id) = @{
                        name = $script:activeModel.Name
                        capabilities = @{ toolCall = $true }
                        limit = @{ context = $script:activeContext; output = 1024 }
                    }
                }
            }
        }
    } | ConvertTo-Json -Depth 10 -Compress
}

function Open-GemmaCLI {
    if (-not (Test-Path -LiteralPath $cliPath)) { throw "OpenCode CLI not found at $cliPath" }
    $previous = $env:OPENCODE_CONFIG_CONTENT
    $previousConfigHome = $env:XDG_CONFIG_HOME
    try {
        $env:XDG_CONFIG_HOME = Join-Path $folder 'Config'
        $env:OPENCODE_CONFIG_CONTENT = Get-OpenCodeConfig
        $script:client = Start-Process -FilePath $cliPath -WorkingDirectory $workspace -PassThru -ArgumentList @(
            'mini', '--standalone', '--model', "gemma-local/$($script:activeModel.Id)"
        )
        $script:cliStarted = [DateTime]::UtcNow
    } finally {
        $env:OPENCODE_CONFIG_CONTENT = $previous
        $env:XDG_CONFIG_HOME = $previousConfigHome
    }
}
