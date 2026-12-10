#requires -PSEdition Desktop
param(
    [switch]$Check,
    [switch]$SkipClient,
    [string]$ModelPath,
    [switch]$Version
)
$ErrorActionPreference = 'Stop'
$folder = Join-Path (Join-Path $env:LOCALAPPDATA 'ASDK') 'Local Model Chat'
$legacyFolder = Join-Path $env:LOCALAPPDATA 'Gemma OpenCode'
$workspace = Join-Path $folder 'Workspace'
. (Join-Path $PSScriptRoot 'src/Common.ps1')

if ($Version) {
    "$($script:appName) $($script:appVersion)"
    return
}

if (Test-Path -LiteralPath $legacyFolder) {
    # One-time migration from the old data location. Failures never block startup.
    try {
        [void][IO.Directory]::CreateDirectory($folder)
        foreach ($entry in Get-ChildItem -LiteralPath $legacyFolder -Force) {
            $destination = Join-Path $folder $entry.Name
            if (-not (Test-Path -LiteralPath $destination)) {
                Move-Item -LiteralPath $entry.FullName -Destination $destination
            }
        }
        if (-not (Get-ChildItem -LiteralPath $legacyFolder -Force)) {
            Remove-Item -LiteralPath $legacyFolder -Force
        }
    } catch {
        Write-LocalModelChatLog "Legacy data migration failed: $($_.Exception.Message)" 'Warning'
    }
}

. (Join-Path $PSScriptRoot 'src/SettingsStore.ps1')
. (Join-Path $PSScriptRoot 'src/Gguf.ps1')
. (Join-Path $PSScriptRoot 'src/Server.ps1')

$script:modelRoot = Resolve-LocalModelChatModelRoot
$script:tunedModelPath = Resolve-LocalModelChatTunedModelPath
$script:cliPath = Find-OpenCodeCli
$modelRoot = $script:modelRoot

if ($Check) {
    try {
        if (-not $SkipClient -and -not $script:cliPath) {
            throw 'OpenCode CLI not found. Install it, set LOCALMODELCHAT_OPENCODE_CLI, or pass -SkipClient.'
        }
        if (-not $ModelPath) { $ModelPath = $env:LOCALMODELCHAT_CHECK_MODEL }
        if (-not $ModelPath) { $ModelPath = $script:tunedModelPath }
        if (-not $ModelPath -or -not (Test-Path -LiteralPath $ModelPath -PathType Leaf)) {
            throw 'No check model found. Pass -ModelPath or set LOCALMODELCHAT_CHECK_MODEL.'
        }
        $entry = New-ModelEntry (Confirm-Gguf $ModelPath)
        Start-Gemma $entry
        "GPU profile: $script:gpuProfile. Server log: $script:log"
        while (-not (Test-GemmaReady)) { Start-Sleep -Milliseconds 500 }
        $request = @{
            model = $script:activeModel.Id
            messages = @(@{ role = 'user'; content = 'Reply with the word hello.' })
            max_tokens = 16
            chat_template_kwargs = @{ enable_thinking = $false }
        } | ConvertTo-Json -Depth 5
        $call = @{
            Uri = "$script:url/v1/chat/completions"
            Headers = $script:headers
            Method = 'Post'
            ContentType = 'application/json'
            Body = $request
            TimeoutSec = 90
        }
        $output = (Invoke-RestMethod @call).choices[0].message.content
        if (-not $output) { throw "$($entry.Name) returned no text." }
        "Model replied: $output"
        if (-not $SkipClient) {
            $previous = $env:OPENCODE_CONFIG_CONTENT
            $previousConfigHome = $env:XDG_CONFIG_HOME
            $env:XDG_CONFIG_HOME = Join-Path $folder 'Config'
            $env:OPENCODE_CONFIG_CONTENT = Get-OpenCodeConfig
            Push-Location $workspace
            try {
                & $script:cliPath run --standalone --agent plan --model "gemma-local/$($script:activeModel.Id)" 'Reply with the word hello.'
                if ($LASTEXITCODE -ne 0) { throw "OpenCode exited with code $LASTEXITCODE." }
            } finally {
                Pop-Location
                $env:OPENCODE_CONFIG_CONTENT = $previous
                $env:XDG_CONFIG_HOME = $previousConfigHome
            }
        }
    } finally { Stop-Gemma }
    return
}

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName System.Windows.Forms
[xml]$markup = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'src/Launcher.xaml'))
$window = [Windows.Markup.XamlReader]::Load([System.Xml.XmlNodeReader]::new($markup))
$window.Icon = [Windows.Media.Imaging.BitmapFrame]::Create([uri](Join-Path $PSScriptRoot 'assets/LocalModelChat.ico'))
. (Join-Path $PSScriptRoot 'src/Lucide.ps1')
. (Join-Path $PSScriptRoot 'src/Dialogs.ps1')
. (Join-Path $PSScriptRoot 'src/ContextMenus.ps1')
$launcherScroll = $window.FindName('LauncherScroll')
$launcherContent = $window.FindName('LauncherContent')
function Get-WindowWorkArea($targetWindow) {
    $handle = [Windows.Interop.WindowInteropHelper]::new($targetWindow).Handle
    $area = [Windows.Forms.Screen]::FromHandle($handle).WorkingArea
    $scale = [Windows.PresentationSource]::FromVisual($targetWindow).CompositionTarget.TransformFromDevice
    $first = $scale.Transform([Windows.Point]::new($area.Left, $area.Top))
    $last = $scale.Transform([Windows.Point]::new($area.Right, $area.Bottom))
    return [Windows.Rect]::new($first, $last)
}

function Set-LauncherWindowValue($Property, [double]$Target, [bool]$Animate) {
    $current = [double]$window.GetValue($Property)
    if ([Math]::Abs([double]$window.GetAnimationBaseValue($Property) - $Target) -lt 0.5) { return }
    $window.SetValue($Property, $Target)
    $animation = $null
    if ($Animate -and [Windows.SystemParameters]::ClientAreaAnimation -and [Math]::Abs($current - $Target) -ge 1) {
        $animation = [Windows.Media.Animation.DoubleAnimationUsingKeyFrames]::new()
        $from = [Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::Zero)
        $to = [Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds(200))
        $easeOut = [Windows.Media.Animation.KeySpline]::new(0.23, 1, 0.32, 1)
        $animation.KeyFrames.Add([Windows.Media.Animation.LinearDoubleKeyFrame]::new($current, $from))
        $animation.KeyFrames.Add([Windows.Media.Animation.SplineDoubleKeyFrame]::new($Target, $to, $easeOut))
        $animation.FillBehavior = 'Stop'
    }
    $window.BeginAnimation($Property, $animation)
}

function Update-LauncherBounds([bool]$Animate) {
    $area = Get-WindowWorkArea $window
    $margin = $launcherContent.Margin
    $height = [Math]::Min($area.Height, $launcherContent.ActualHeight + $margin.Top + $margin.Bottom + $script:frameHeight)
    $top = [Math]::Max($area.Top, [Math]::Min($window.Top, $area.Bottom - $height))
    $left = [Math]::Max($area.Left, [Math]::Min($window.Left, $area.Right - $window.ActualWidth))
    Set-LauncherWindowValue ([Windows.Window]::TopProperty) $top $Animate
    Set-LauncherWindowValue ([Windows.Window]::LeftProperty) $left $Animate
    Set-LauncherWindowValue ([Windows.FrameworkElement]::HeightProperty) $height $Animate
}

$window.Add_Loaded({
    $script:frameHeight = $window.ActualHeight - $launcherScroll.ActualHeight
    $window.Height = $window.ActualHeight
    $window.SizeToContent = 'Manual'
    Update-LauncherBounds $false
})
$launcherContent.Add_SizeChanged({
    param($sender, $eventArgs)
    if ($eventArgs.HeightChanged -and $window.IsLoaded -and $window.SizeToContent -eq 'Manual') { Update-LauncherBounds $true }
})
$status = $window.FindName('Status')
$start = $window.FindName('StartButton')
$startServer = $window.FindName('StartServerButton')
$logButton = $window.FindName('LogButton')
$copyApiUrl = $window.FindName('CopyApiUrl')
$librarySummary = $window.FindName('LibrarySummary')
$aboutButton = $window.FindName('AboutButton')

function New-AboutDialog {
    [xml]$aboutMarkup = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'src/About.xaml'))
    $dialog = [Windows.Markup.XamlReader]::Load([System.Xml.XmlNodeReader]::new($aboutMarkup))
    $dialog.Owner = $window
    $dialog.Icon = $window.Icon
    $dialog.FindName('AboutVersion').Text = "Version $script:appVersion"
    $close = $dialog.FindName('CloseAbout')
    $close.Style = $window.FindResource([Windows.Controls.Button])
    $close.Add_Click({ [Windows.Window]::GetWindow($this).Close() })
    $dialog.FindName('CreditLink').Add_RequestNavigate({
        param($sender, $eventArgs)
        Start-Process -FilePath $eventArgs.Uri.AbsoluteUri
        $eventArgs.Handled = $true
    })
    return $dialog
}

$aboutButton.Add_Click({
    $dialog = New-AboutDialog
    [void]$dialog.ShowDialog()
})
$memory = $window.FindName('Memory')
$bar = $window.FindName('MemoryBar')
$ramBar = $window.FindName('RamBar')
$ramLabel = $window.FindName('RamLabel')
$ramPressure = $window.FindName('RamPressure')
$cpuBar = $window.FindName('CpuBar')
$cpuLabel = $window.FindName('CpuLabel')
$decodeSpeed = $window.FindName('DecodeSpeed')
$picker = $window.FindName('ModelPicker')
$browse = $window.FindName('BrowseButton')
$downloadButton = $window.FindName('DownloadButton')
$advanced = $window.FindName('Advanced')
$kvType = $window.FindName('KvType')
$modelMemory = $window.FindName('ModelMemory')
$serverMenu = $window.FindName('ServerMenu')
$lanAccess = $window.FindName('LanAccess')
$serverDetails = $window.FindName('ServerDetails')
Set-LocalModelChatContextMenu $launcherContent @(
    @{ Label = 'Open chat'; Run = { param($c) Invoke-LocalModelChatMenuButton $c.Control 'OpenChat' } }
    @{ Label = 'Open models folder'; Run = { param($c) Invoke-LocalModelChatMenuButton $c.Control 'ModelsFolder' } }
    @{ Label = 'View server log'; Enable = { $logButton.IsEnabled }; Run = { param($c) Invoke-LocalModelChatMenuButton $c.Control 'LogButton' } }
    @{ Label = 'Copy local API URL'; Enable = { $script:ready }; Run = { param($c) Invoke-LocalModelChatMenuButton $c.Control 'CopyApiUrl' } }
)
Set-LocalModelChatTextMenu $serverDetails -ReadOnly
Set-LocalModelChatContextMenu $picker @(
    @{ Label = 'Copy model name'; Enable = { param($c) [bool]$c.Control.SelectedItem }; Run = {
        param($c) [Windows.Clipboard]::SetText($c.Control.SelectedItem.Name)
    } }
    @{ Label = 'Copy model path'; Enable = { param($c) [bool]$c.Control.SelectedItem }; Run = {
        param($c) [Windows.Clipboard]::SetText($c.Control.SelectedItem.Path)
    } }
    @{ Label = 'Show model in Explorer'; Enable = { param($c) [bool]$c.Control.SelectedItem }; Run = {
        param($c) Show-LocalModelChatFile $c.Control.SelectedItem.Path
    } }
    @{ Label = 'Browse local files'; Enable = { -not $script:server }; Run = {
        param($c) Invoke-LocalModelChatMenuButton $c.Control 'BrowseButton'
    } }
    @{ Label = 'Download models'; Enable = { -not $script:server }; Run = {
        param($c) Invoke-LocalModelChatMenuButton $c.Control 'DownloadButton'
    } }
)
foreach ($type in 'Model default', 'f16', 'q8_0', 'q4_0') { [void]$kvType.Items.Add($type) }
$kvType.SelectedIndex = 0

$numericSettings = @(
    @{ Name = 'ContextSize'; Label = 'Context size'; Min = 2048; Max = 1048576 }
    @{ Name = 'PromptCache'; Label = 'RAM prompt cache'; Min = 0; Max = 65536 }
    @{ Name = 'ExpertCache'; Label = 'GPU expert cache'; Min = 0; Max = 8192 }
    @{ Name = 'GpuLayers'; Label = 'GPU layers'; Min = 0; Max = 999 }
    @{ Name = 'CpuExperts'; Label = 'Expert layers on CPU'; Min = 0; Max = 999 }
    @{ Name = 'Threads'; Label = 'CPU threads'; Min = 1; Max = 256 }
    @{ Name = 'BatchSize'; Label = 'Prompt batch size'; Min = 1; Max = 8192 }
    @{ Name = 'ParallelSlots'; Label = 'Parallel slots'; Min = 1; Max = 8 }
    @{ Name = 'Headroom'; Label = 'VRAM headroom'; Min = 0; Max = 8192 }
)
foreach ($setting in $numericSettings) {
    $setting.Control = $window.FindName($setting.Name)
    Set-LocalModelChatTextMenu $setting.Control
}

function Get-LaunchSettings {
    $settings = @{}
    foreach ($setting in $numericSettings) {
        $value = $setting.Control.Text.Trim()
        if (-not $value) { continue }
        $number = 0
        if (-not [int]::TryParse($value, [ref]$number) -or $number -lt $setting.Min -or $number -gt $setting.Max) {
            $setting.Control.Focus() | Out-Null
            throw ('{0} must be a whole number from {1} to {2}.' -f $setting.Label, $setting.Min, $setting.Max)
        }
        $settings[$setting.Name] = $number
    }
    if ($kvType.SelectedIndex -gt 0) { $settings.KvType = [string]$kvType.SelectedItem }
    return $settings
}

$window.FindName('ResetSettings').Add_Click({
    foreach ($setting in $numericSettings) { $setting.Control.Clear() }
    Set-LocalModelChatLaunchDefaults -SkipLan
    $kvType.SelectedIndex = 0
})
$auxiliaryFile = '^(mmproj|mtp)[-.]|-(?!00001)\d{5}-of-\d{5}\.gguf$'
$installed = Get-ChildItem -LiteralPath $modelRoot -Recurse -File -Filter '*.gguf' -ErrorAction SilentlyContinue |
    Where-Object {
        $_.Name -notmatch $auxiliaryFile -and
        $_.FullName -notmatch '[\\/](sentence-transformer[^\\/]*|parakeet[^\\/]*|\.(?:incoming|previous)-[a-f0-9]{32})[\\/]'
    } | ForEach-Object { New-ModelEntry $_ } |
    Sort-Object @{ Expression = 'TunedGemma'; Descending = $true }, Name
foreach ($entry in $installed) { [void]$picker.Items.Add($entry) }
$rememberedPath = [string]$script:localModelChatSettings.LastModelPath
$rememberedModel = if ($rememberedPath) { $picker.Items | Where-Object Path -EQ $rememberedPath | Select-Object -First 1 }
if ($rememberedPath -and -not $rememberedModel -and (Test-Path -LiteralPath $rememberedPath -PathType Leaf)) {
    try {
        $rememberedModel = New-ModelEntry (Confirm-Gguf $rememberedPath)
        [void]$picker.Items.Add($rememberedModel)
    } catch {
        Write-LocalModelChatLog "Could not restore the last model: $($_.Exception.Message)" 'Warning'
    }
}
if ($rememberedModel) { $picker.SelectedItem = $rememberedModel }
elseif ($picker.Items.Count) { $picker.SelectedIndex = 0 }
else { $status.Text = 'No models found. Use Browse to select a GGUF file.' }
$nvidia = Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue

function Update-ModelMemory {
    $file = if ($picker.SelectedItem) {
        Get-Item -LiteralPath $picker.SelectedItem.Path -ErrorAction SilentlyContinue
    }
    $bytes = if ($file -and -not $file.PSIsContainer) { Get-ModelWeightBytes $file }
    $modelMemory.Text = if ($bytes -ge 1GB) { '~{0:N1} GiB for weights' -f ($bytes / 1GB) }
        elseif ($bytes -gt 0) { '~{0:N1} MiB for weights' -f ($bytes / 1MB) }
        else { 'Unavailable' }
}

function Update-ServerDetails {
    if (-not $script:ready) {
        $details = if ($script:server) { 'Server is loading.' } else { 'Server is stopped. Start a model to see connection details.' }
    } else {
        $lines = @("Local API base URL: $script:url/v1")
        if ($script:lanEnabled) {
            $addresses = @(Get-ServerAddresses | Sort-Object -Unique)
            foreach ($address in $addresses) {
                $lines += "LAN API base URL: http://${address}:$script:port/v1"
            }
            if (-not $addresses.Count) { $lines += 'Waiting for an IPv4 network address.' }
        } else {
            $lines += 'LAN access is off.'
        }
        $lines += "Model ID: $($script:activeModel.Id)", "API key: $script:key"
        $details = $lines -join [Environment]::NewLine
    }
    if ($serverDetails.Text -ne $details) { $serverDetails.Text = $details }
}

function Update-Buttons {
    $picker.IsEnabled = -not $script:server
    $browse.IsEnabled = -not $script:server
    $downloadButton.IsEnabled = -not $script:server
    $advanced.IsEnabled = -not $script:server
    $lanAccess.IsEnabled = -not $script:server
    $start.IsEnabled = ($picker.SelectedItem -and -not $script:server) -or ($script:ready -and (-not $script:client -or $script:client.HasExited))
    $startServer.IsEnabled = [bool]($picker.SelectedItem -or $script:server)
    $startServer.Content = if ($script:server) { 'Stop Server' } else { 'Start Server Only' }
    $startServer.ToolTip = if ($script:server) { 'Stop llama.cpp and free model memory.' } else { 'Start the llama.cpp API with the selected model.' }
    $start.Content = if ($script:ready) { 'Open OpenCode CLI' } else { 'Start Model and OpenCode' }
    $logButton.IsEnabled = $script:log -and (Test-Path -LiteralPath $script:log)
    $copyApiUrl.IsEnabled = $script:ready
    if ($serverMenu.IsExpanded) { Update-ServerDetails }
    if ($script:chatLocalModelChat) { Update-LocalModelChatChatControls }
}

function Update-LibrarySummary {
    $modelCount = $picker.Items.Count
    $label = if ($modelCount -eq 1) { '1 available model' } else { "$modelCount available models" }
    try {
        $drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($modelRoot))
        $label += '  /  {0:N1} GiB free' -f ($drive.AvailableFreeSpace / 1GB)
    } catch {
        Write-LocalModelChatLog "Could not read free disk space for '$modelRoot': $($_.Exception.Message)" 'Warning'
    }
    $librarySummary.Text = $label
    $librarySummary.ToolTip = $modelRoot
}

$window.FindName('ModelsFolder').Add_Click({
    try {
        [void][IO.Directory]::CreateDirectory($modelRoot)
        Start-Process explorer.exe -ArgumentList ('"{0}"' -f $modelRoot)
    } catch { $status.Text = $_.Exception.Message }
})
$copyApiUrl.Add_Click({
    if (-not $script:ready) { return }
    try {
        [Windows.Clipboard]::SetText("$script:url/v1")
        $status.Text = 'Local API base URL copied.'
    } catch { $status.Text = $_.Exception.Message }
})

$serverMenu.Add_Expanded({ Update-ServerDetails })
$serverMenu.Add_Collapsed({ $serverDetails.Clear() })
$picker.Add_SelectionChanged({
    Update-ModelMemory
    Update-Buttons
    if ($picker.SelectedItem -and $picker.SelectedItem.Path -ne $script:localModelChatSettings.LastModelPath) {
        $next = $script:localModelChatSettings.Clone()
        $next.LastModelPath = $picker.SelectedItem.Path
        try { Save-LocalModelChatSettings $next }
        catch { $status.Text = "Could not remember the selected model. $($_.Exception.Message)" }
    }
})
$browse.Add_Click({
    $dialog = [Microsoft.Win32.OpenFileDialog]::new()
    $dialog.Title = 'Choose a GGUF model'
    $dialog.Filter = 'GGUF models (*.gguf)|*.gguf'
    if ($dialog.ShowDialog($window)) {
        try {
            $file = Confirm-Gguf $dialog.FileName
            $entry = $picker.Items | Where-Object Path -EQ $file.FullName | Select-Object -First 1
            if (-not $entry) {
                $entry = New-ModelEntry $file
                [void]$picker.Items.Add($entry)
                Update-LibrarySummary
            }
            $picker.SelectedItem = $entry
            $status.Text = 'Ready to start llama-server.'
        } catch { $status.Text = $_.Exception.Message }
    }
})
Update-ModelMemory
Update-LibrarySummary
Update-Buttons

. (Join-Path $PSScriptRoot 'src/Downloader.ps1')

function Confirm-LocalModelChatLanAccess {
    if (-not $lanAccess.IsChecked -or $script:lanAcknowledged) { return $true }
    $message = 'llama-server will listen on every network interface so other devices can reach the API. Anyone on this network with the API key shown in the server details can use the model.' +
        [Environment]::NewLine + [Environment]::NewLine +
        'The API uses HTTP without encryption. Enable it only on a trusted network.'
    $choice = Show-LocalModelChatDialog -Owner $window -Title 'Allow LAN access?' -Message $message -Accept 'Allow LAN access' -Cancel 'Keep local only'
    if (-not $choice.Accepted) { return $false }
    $script:lanAcknowledged = $true
    return $true
}

function Start-SelectedModel([switch]$OpenClient) {
    if ($OpenClient) {
        if (-not $script:cliPath) { $script:cliPath = Find-OpenCodeCli }
        if (-not $script:cliPath -or -not (Test-Path -LiteralPath $script:cliPath)) {
            throw 'OpenCode CLI not found. Install it, set LOCALMODELCHAT_OPENCODE_CLI, or start the server only.'
        }
    }
    if (-not (Confirm-LocalModelChatLanAccess)) {
        $lanAccess.IsChecked = $false
        $status.Text = 'LAN access was cancelled. The server will listen on this PC only.'
        return
    }
    $script:openClientOnReady = $OpenClient.IsPresent
    $status.Text = "Loading $($picker.SelectedItem.Name)..."
    Start-Gemma $picker.SelectedItem (Get-LaunchSettings) -LanAccess:([bool]$lanAccess.IsChecked)
}

$start.Add_Click({
    try {
        if ($script:ready) {
            Open-GemmaCLI
            $status.Text = "$($script:activeModel.Name) is running ($script:gpuProfile mode). OpenCode CLI launched."
        } else {
            Start-SelectedModel -OpenClient
        }
    } catch { $status.Text = $_.Exception.Message }
    Update-Buttons
})
$startServer.Add_Click({
    try {
        if ($script:server) {
            Stop-Gemma
            $status.Text = 'llama-server stopped.'
        } else { Start-SelectedModel }
    }
    catch { $status.Text = $_.Exception.Message }
    Update-Buttons
})
$logButton.Add_Click({
    try { Start-Process -FilePath notepad.exe -ArgumentList ('"{0}"' -f $script:log) }
    catch { $status.Text = $_.Exception.Message }
})

. (Join-Path $PSScriptRoot 'src/Thinking.ps1')
. (Join-Path $PSScriptRoot 'src/Chat.ps1')
. (Join-Path $PSScriptRoot 'src/ModelLibrary.ps1')
. (Join-Path $PSScriptRoot 'src/Settings.ps1')

$ramInfo = $null
try {
    Add-Type -AssemblyName Microsoft.VisualBasic
    $ramInfo = [Microsoft.VisualBasic.Devices.ComputerInfo]::new()
} catch { $ramLabel.Text = 'Unavailable' }

$cpuCounter = $null
try {
    $cpuCounter = [Diagnostics.PerformanceCounter]::new('Processor', '% Processor Time', '_Total', $true)
    [void]$cpuCounter.NextValue()
} catch {
    if ($cpuCounter) { $cpuCounter.Dispose(); $cpuCounter = $null }
    $cpuLabel.Text = 'Unavailable'
}
$script:lastSpeedLog = $null
$script:lastSpeedWrite = $null
$timer = [Windows.Threading.DispatcherTimer]::new()
$timer.Interval = [TimeSpan]::FromSeconds(2)
function Update-SystemMeters {
    if ($ramInfo) {
        try {
            $total = $ramInfo.TotalPhysicalMemory
            $available = $ramInfo.AvailablePhysicalMemory
            if ($total -gt 0) {
                $used = $total - $available
                $ramBar.Value = 100 * $used / $total
                $ramLabel.Text = '{0:N1} / {1:N1} GiB' -f ($used / 1GB), ($total / 1GB)
                $ramPressure.Visibility = if ($available -lt 1GB) { 'Visible' } else { 'Collapsed' }
            }
        } catch {
            $ramLabel.Text = 'Unavailable'
            $ramBar.Value = 0
            $ramPressure.Visibility = 'Collapsed'
        }
    }
    if ($cpuCounter) {
        try {
            $cpuBar.Value = [Math]::Max(0, [Math]::Min(100, $cpuCounter.NextValue()))
            $cpuLabel.Text = '{0:N0}%' -f $cpuBar.Value
        } catch {
            $cpuLabel.Text = 'Unavailable'
            $cpuBar.Value = 0
        }
    }
}

function Update-DecodeSpeed {
    if ($script:lastSpeedLog -ne $script:log) {
        $script:lastSpeedLog = $script:log
        $script:lastSpeedWrite = $null
        $decodeSpeed.Visibility = 'Collapsed'
    }
    if (-not $script:log) { return }
    $file = Get-Item -LiteralPath $script:log -ErrorAction SilentlyContinue
    if (-not $file -or $file.LastWriteTimeUtc -eq $script:lastSpeedWrite) { return }
    $lines = Get-Content -LiteralPath $file.FullName -Tail 60 -ErrorAction SilentlyContinue
    $script:lastSpeedWrite = $file.LastWriteTimeUtc
    $timing = $lines | Select-String 'I slot print_timing:\s+id\s+\d+\s+\|\s+task\s+\d+\s+\|\s+eval time\s*=.*?\b(\d+(?:\.\d+)?)\s+tokens per second\)' | Select-Object -Last 1
    if ($timing) {
        $decodeSpeed.Text = 'Last generation  {0} tok/s' -f $timing.Matches[0].Groups[1].Value
        $decodeSpeed.Visibility = 'Visible'
    }
}

$timer.Add_Tick({
    Update-SystemMeters
    Update-DecodeSpeed
    if ($nvidia) {
        $gpu = & $nvidia.Source --id=0 --query-gpu=memory.used,memory.total --format=csv,noheader,nounits 2>$null |
            Select-Object -First 1
        if ($gpu -match '^\s*(\d+),\s*(\d+)') {
            $bar.Maximum = [int]$Matches[2]
            $bar.Value = [int]$Matches[1]
            $memory.Text = '{0:N1} / {1:N1} GiB' -f ([int]$Matches[1] / 1024), ([int]$Matches[2] / 1024)
        }
    }
    if ($script:server) {
        try {
            if ($script:ready -and $script:server.HasExited) {
                throw "llama-server exited with code $($script:server.ExitCode). See the server log."
            }
            if ($script:ready -and $script:client -and $script:client.HasExited) {
                $code = $script:client.ExitCode
                $earlyExit = ([DateTime]::UtcNow - $script:cliStarted).TotalSeconds -lt 4
                $status.Text = if ($code -ne 0 -or $earlyExit) {
                    "OpenCode closed (exit code $code). The model is still running. Click Open OpenCode CLI to retry."
                } else { 'OpenCode closed. The model is still running.' }
                $script:client = $null
            }
            if (-not $script:ready -and (Test-GemmaReady)) {
                $script:ready = $true
                $status.Text = "$($script:activeModel.Name) is running ($script:gpuProfile mode)."
                if ($script:openClientOnReady) {
                    try {
                        Open-GemmaCLI
                        $status.Text += ' OpenCode CLI launched.'
                    } catch { $status.Text = $_.Exception.Message }
                }
            }
        } catch {
            $message = $_.Exception.Message
            $retry = -not $script:ready -and $script:gpuProfile -eq 'fast' -and
                $message -match 'out of memory|failed to allocate|cudaMalloc'
            Stop-Gemma
            if ($retry) {
                try {
                    Start-Gemma $script:activeModel $script:activeSettings -ForceStandard -LanAccess:($script:lanEnabled)
                    $status.Text = 'Fast mode ran out of GPU memory. Retrying in standard mode...'
                } catch { $status.Text = $_.Exception.Message }
            } else { $status.Text = $message }
        }
        Update-Buttons
    }
})
$mutex = [Threading.Mutex]::new($false, 'Local\LocalModelChat')
$ownsMutex = $false
try {
    try { $ownsMutex = $mutex.WaitOne(0) }
    catch [Threading.AbandonedMutexException] { $ownsMutex = $true }
    if (-not $ownsMutex) {
        [void](Show-LocalModelChatDialog -Title 'Local Model Chat is already open' -Message 'Use the existing window to manage your server.')
        return
    }
    $timer.Start()
    [void]$window.ShowDialog()
} finally {
    if ($ownsMutex) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
    $timer.Stop()
    if ($cpuCounter) { $cpuCounter.Dispose() }
    Stop-Gemma
}
