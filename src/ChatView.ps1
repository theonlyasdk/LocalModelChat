function Start-LocalModelChatChatEase($Element, $Property, [double]$From, [double]$To, [int]$Milliseconds = 150) {
    $animation = $null
    $Element.SetValue($Property, $To)
    if ([Windows.SystemParameters]::ClientAreaAnimation) {
        $animation = [Windows.Media.Animation.DoubleAnimationUsingKeyFrames]::new()
        $zero = [Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::Zero)
        $finish = [Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds($Milliseconds))
        $curve = [Windows.Media.Animation.KeySpline]::new(0.23, 1, 0.32, 1)
        [void]$animation.KeyFrames.Add([Windows.Media.Animation.LinearDoubleKeyFrame]::new($From, $zero))
        [void]$animation.KeyFrames.Add([Windows.Media.Animation.SplineDoubleKeyFrame]::new($To, $finish, $curve))
        $animation.FillBehavior = 'Stop'
    }
    $Element.BeginAnimation($Property, $animation)
}

function Start-LocalModelChatBubblePop($Bubble, [bool]$FromRight) {
    if (-not [Windows.SystemParameters]::ClientAreaAnimation) { return }
    $scale = [Windows.Media.ScaleTransform]::new()
    $Bubble.RenderTransform = $scale
    $Bubble.RenderTransformOrigin = [Windows.Point]::new($(if ($FromRight) { 1 } else { 0 }), 0.5)
    $pop = [Windows.Media.Animation.DoubleAnimationUsingKeyFrames]::new()
    $zero = [Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::Zero)
    $peak = [Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds(105))
    $settle = [Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds(190))
    $curve = [Windows.Media.Animation.KeySpline]::new(0.23, 1, 0.32, 1)
    [void]$pop.KeyFrames.Add([Windows.Media.Animation.LinearDoubleKeyFrame]::new(0.95, $zero))
    [void]$pop.KeyFrames.Add([Windows.Media.Animation.SplineDoubleKeyFrame]::new(1.02, $peak, $curve))
    [void]$pop.KeyFrames.Add([Windows.Media.Animation.SplineDoubleKeyFrame]::new(1, $settle, $curve))
    $pop.FillBehavior = 'Stop'
    $scale.BeginAnimation([Windows.Media.ScaleTransform]::ScaleXProperty, $pop)
    $scale.BeginAnimation([Windows.Media.ScaleTransform]::ScaleYProperty, $pop)
    Start-LocalModelChatChatEase $Bubble ([Windows.UIElement]::OpacityProperty) 0.68 1.0 160
}

function Set-LocalModelChatTitleRing([bool]$Visible) {
    $view = $script:chatLocalModelChat
    $visibility = if ($Visible) { 'Visible' } else { 'Collapsed' }
    if ($view.TitleRing.Visibility -eq $visibility) { return }
    $view.TitleRing.Visibility = $visibility
    $spin = $null
    if ($Visible -and [Windows.SystemParameters]::ClientAreaAnimation) {
        $spin = [Windows.Media.Animation.DoubleAnimation]::new(0, 360, [Windows.Duration]::new([TimeSpan]::FromMilliseconds(940)))
        $spin.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
    }
    $view.TitleSpin.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty, $spin)
}

function Update-LocalModelChatTitleRing {
    $view = $script:chatLocalModelChat
    $working = $view.TitleJob -and $view.TitleJob.Conversation -eq $view.Current -and -not $view.TitleJob.Cancellation.IsCancellationRequested
    Set-LocalModelChatTitleRing ([bool]($view.TitleReveal -or $working))
}

function Start-LocalModelChatTitleReveal($Conversation) {
    $view = $script:chatLocalModelChat
    if ($view.Current -ne $Conversation) { return }
    if (-not [Windows.SystemParameters]::ClientAreaAnimation) {
        $view.Title.Text = $Conversation.Title
        return
    }
    $titleText = [string]$Conversation.Title
    $indices = [Globalization.StringInfo]::ParseCombiningCharacters($titleText)
    if ($indices.Count -le 1) { $view.Title.Text = $titleText; return }
    $view.TitleReveal = @{
        Conversation = $Conversation; Text = $titleText; Indices = $indices
        Clock = [Diagnostics.Stopwatch]::StartNew()
        Length = [Math]::Min(550, [Math]::Max(180, $indices.Length * 21))
    }
    $view.Title.Text = $titleText.Substring(0, $indices[1])
    Update-LocalModelChatTitleRing
    $view.VisualTimer.Start()
}

function Update-LocalModelChatTitleReveal {
    $view = $script:chatLocalModelChat
    $reveal = $view.TitleReveal
    if (-not $reveal) { return }
    if ($reveal.Conversation -ne $view.Current) {
        $view.TitleReveal = $null
    } else {
        $progress = [Math]::Min(1, $reveal.Clock.Elapsed.TotalMilliseconds / $reveal.Length)
        $characters = [Math]::Max(1, [int][Math]::Floor($progress * $reveal.Indices.Length))
        if ($characters -ge $reveal.Indices.Length) {
            $view.Title.Text = $reveal.Text
            $view.TitleReveal = $null
        } else {
            $nextText = $reveal.Text.Substring(0, $reveal.Indices[$characters])
            if ($view.Title.Text -ne $nextText) { $view.Title.Text = $nextText }
        }
    }
    if (-not $view.TitleReveal) { Update-LocalModelChatTitleRing }
}

function Receive-LocalModelChatVisibleText($Job, [bool]$Finished) {
    $remaining = $Job.Received.Length - $Job.Shown
    $now = $Job.Clock.Elapsed.TotalMilliseconds
    $elapsed = [Math]::Max(1, [Math]::Min(50, $now - $Job.LastFrame))
    $Job.LastFrame = $now
    if ($remaining -le 0) { return '' }
    $count = $remaining
    if ([Windows.SystemParameters]::ClientAreaAnimation -and -not $Job.Cancellation.IsCancellationRequested) {
        $weight = 1 - [Math]::Exp(-$elapsed / 75)
        $count = [Math]::Max(1, [int][Math]::Ceiling($remaining * $weight))
        if ($count -lt $remaining -and [char]::IsHighSurrogate($Job.Received[$Job.Shown + $count - 1])) {
            $count++
        }
        if (-not $Finished -and $count -eq $remaining -and [char]::IsHighSurrogate($Job.Received[$Job.Received.Length - 1])) {
            $count--
        }
    }
    if ($count -le 0) { return '' }
    $text = $Job.Received.ToString($Job.Shown, $count)
    $Job.Shown += $count
    return $text
}

function Add-LocalModelChatVisibleText($Job, [string]$Text) {
    $elapsed = $Job.Clock.Elapsed.TotalMilliseconds
    if (-not $Job.Run -or $elapsed - $Job.RunStarted -ge 115) {
        $Job.Run = [Windows.Documents.Run]::new($Text)
        $Job.RunStarted = $elapsed
        if ($script:localModelChatSettings.TokenFade -and [Windows.SystemParameters]::ClientAreaAnimation) {
            $ink = [Windows.Media.SolidColorBrush]::new([Windows.Media.Color]::FromRgb(236,242,250))
            $Job.Run.Foreground = $ink
            Start-LocalModelChatChatEase $ink ([Windows.Media.Brush]::OpacityProperty) 0.42 1.0 140
        }
        $Job.Reply.Text.Inlines.Add($Job.Run)
    } else { $Job.Run.Text += $Text }
    $Job.Reply.Copy.IsEnabled = $true
}

function Update-LocalModelChatBubbleHeight($View, $Reply) {
    if (-not [Windows.SystemParameters]::ClientAreaAnimation -or -not $Reply) { return }
    $bubble = $Reply.Bubble
    $side = $View.Messages.Parent.Margin
    $row = $Reply.Root.Margin
    $padding = $bubble.Padding
    $room = $View.Scroll.ViewportWidth - $side.Left - $side.Right - $row.Left - $row.Right - $padding.Left - $padding.Right
    if ($room -le 0) { return }
    $Reply.Text.Measure([Windows.Size]::new($room, [double]::PositiveInfinity))
    $height = [Math]::Ceiling($Reply.Text.DesiredSize.Height + $padding.Top + $padding.Bottom)
    $property = [Windows.FrameworkElement]::HeightProperty
    $target = [double]$bubble.GetAnimationBaseValue($property)
    if (-not [double]::IsNaN($target) -and [Math]::Abs($target - $height) -lt 1) { return }
    $current = if ([double]::IsNaN($bubble.Height)) { [Math]::Max(14, $bubble.ActualHeight) } else { $bubble.Height }
    $bubble.ClipToBounds = $true
    $Reply.Surface.ClipToBounds = $true
    if ($height -gt $current + 1) {
        Start-LocalModelChatChatEase $Reply.Fade ([Windows.UIElement]::OpacityProperty) 0.92 0 145
    }
    Start-LocalModelChatChatEase $bubble $property $current $height 145
}

function Update-LocalModelChatJumpButton {
    $view = $script:chatLocalModelChat
    $distance = $view.Scroll.ScrollableHeight - $view.Scroll.VerticalOffset
    $available = $view.Scroll.ScrollableHeight -gt 0 -and $distance -gt 54
    $visibility = if ($available) { 'Visible' } else { 'Collapsed' }
    if ($view.Jump.Visibility -eq $visibility) { return }
    $view.Jump.Visibility = $visibility
    if ($available) {
        Start-LocalModelChatChatEase $view.JumpScale ([Windows.Media.ScaleTransform]::ScaleXProperty) 0.83 1.0
        Start-LocalModelChatChatEase $view.JumpScale ([Windows.Media.ScaleTransform]::ScaleYProperty) 0.83 1.0
        Start-LocalModelChatChatEase $view.Jump ([Windows.UIElement]::OpacityProperty) 0 1.0
    }
}

function Move-LocalModelChatChatToBottom {
    $view = $script:chatLocalModelChat
    $view.FollowBottom = $true
    $view.Scroll.ScrollToEnd()
}

function Get-LocalModelChatConversationUsage($Conversation) {
    $rollup = @{
        Replies = 0; Reported = 0; Bytes = 0L; Latest = $null
        Sums = @{ total = 0L; input = 0L; output = 0L; cached = 0L }
        Counts = @{ total = 0; input = 0; output = 0; cached = 0 }
    }
    foreach ($turn in $Conversation.Messages) {
        $rollup.Bytes += [Text.Encoding]::UTF8.GetByteCount([string]$turn.content)
        if ($turn.role -ne 'assistant') { continue }
        $rollup.Replies++
        $rollup.Latest = $turn
        $hasUsage = $false
        foreach ($field in 'total','input','output','cached') {
            $value = $turn.usage.$field
            if ($null -ne $value) {
                $rollup.Sums[$field] += [long]$value
                $rollup.Counts[$field]++
                $hasUsage = $true
            }
        }
        if ($hasUsage) { $rollup.Reported++ }
    }
    return $rollup
}

function Update-LocalModelChatChatUsage($View, $Conversation) {
    $summary = Get-LocalModelChatConversationUsage $Conversation
    $View.InfoSize.Text = if ($summary.Bytes -ge 1MB) { 'Chat text: {0:N2} MiB' -f ($summary.Bytes / 1MB) }
        elseif ($summary.Bytes -ge 1KB) { 'Chat text: {0:N1} KiB' -f ($summary.Bytes / 1KB) }
        else { 'Chat text: {0:N0} B' -f $summary.Bytes }
    foreach ($field in $View.InfoTokens.Keys) {
        $View.InfoTokens[$field].Text = if ($summary.Counts[$field] -eq 0) { 'Unavailable' } else {
            $value = '{0:N0}' -f $summary.Sums[$field]
            if ($summary.Counts[$field] -lt $summary.Replies) { "$value (partial)" } else { $value }
        }
    }
    $View.InfoTokenCoverage.Text = if ($summary.Reported) {
        "Server usage from $($summary.Reported) of $($summary.Replies) replies. Input can include repeated history. Cached tokens are part of input."
    } else { 'The server has not reported token usage for these replies.' }

    $recent = $summary.Latest
    $limit = $recent.contextLimit
    $isConfigured = $recent.contextSource -eq 'configured'
    if (-not $recent) {
        $active = Get-LocalModelChatChatTarget
        $limit = $active.ContextLimit
        $isConfigured = $active.ContextSource -eq 'configured'
    }
    $used = $recent.usage.total
    $showMeter = $limit -gt 0 -and $null -ne $used
    $View.InfoContextMeter.Visibility = if ($showMeter) { 'Visible' } else { 'Collapsed' }
    if ($showMeter) { $View.InfoContextMeter.Value = [Math]::Min(100, 100.0 * $used / $limit) }
    $View.InfoContext.Text = if ($showMeter) {
        'Last request: {0:N0} / {1:N0} tokens' -f $used, $limit
    } elseif ($limit -gt 0) {
        'Window: {0:N0} tokens' -f $limit
    } elseif ($null -ne $used) {
        'Last request: {0:N0} tokens. Window unavailable.' -f $used
    } else { 'Context window unavailable.' }
    if ($limit -gt 0 -and $isConfigured) { $View.InfoContext.Text += ' (configured)' }
}

function Update-LocalModelChatChatInfo {
    $view = $script:chatLocalModelChat
    $chat = $view.Current
    $count = if ($chat) { @($chat.Messages).Count } else { 0 }
    $view.InfoTitle.Text = if ($chat) { $chat.Title } else { 'New chat' }
    $view.InfoCount.Text = if ($count -eq 1) { '1 message' } else { "$count messages" }
    Update-LocalModelChatChatUsage $view $chat
    $lastReply = $null
    for ($index = $count - 1; $index -ge 0; $index--) {
        if ($chat.Messages[$index].role -eq 'assistant' -and $chat.Messages[$index].modelName) {
            $lastReply = $chat.Messages[$index]
            break
        }
    }
    if ($lastReply) {
        $view.InfoModel.Text = if ($lastReply.modelShortName) { $lastReply.modelShortName } else { $lastReply.modelName }
        $view.InfoProvider.Text = if ($lastReply.provider -eq 'Local') { 'Local Model Chat local llama.cpp' }
            elseif ($lastReply.provider) { $lastReply.provider } else { 'Provider unavailable' }
    } else {
        $view.InfoModel.Text = 'No model recorded'
        $view.InfoProvider.Text = 'No provider recorded'
    }
    $first = $last = $null
    foreach ($turn in $chat.Messages) {
        $stamp = [DateTimeOffset]::MinValue
        if ([DateTimeOffset]::TryParse([string]$turn.createdAt, [ref]$stamp)) {
            if ($null -eq $first) { $first = $stamp }
            $last = $stamp
        }
    }
    $view.InfoDates.Text = if ($first) {
        $start = $first.ToLocalTime().ToString('g')
        $end = $last.ToLocalTime().ToString('g')
        if ($start -eq $end) { $start } else { "From $start`nTo $end" }
    } else { 'No timestamps recorded' }
}

function Set-LocalModelChatChatInfo([bool]$Visible) {
    $view = $script:chatLocalModelChat
    $view.InfoPanel.Visibility = if ($Visible) { 'Visible' } else { 'Collapsed' }
    $view.InfoButton.Background = if ($Visible) { '#314B65' } else { 'Transparent' }
    $view.InfoButton.ToolTip = if ($Visible) { 'Hide chat information' } else { 'Chat information' }
    if ($Visible) {
        Update-LocalModelChatChatInfo
        Start-LocalModelChatChatEase $view.InfoMove ([Windows.Media.TranslateTransform]::XProperty) 14 0 170
        Start-LocalModelChatChatEase $view.InfoPanel ([Windows.UIElement]::OpacityProperty) 0 1.0 170
    }
}

function ConvertTo-LocalModelChatConversationExport($Conversation, [switch]$Json) {
    if ($Json) { return ConvertTo-Json -InputObject $Conversation -Depth 8 }
    $sections = @("# $($Conversation.Title)"
        foreach ($turn in $Conversation.Messages) {
            $speaker = if ($turn.role -eq 'user') { 'You' } elseif ($turn.modelShortName) { $turn.modelShortName } else { 'Assistant' }
            $heading = "## $speaker"
            $stamp = [DateTimeOffset]::MinValue
            if ([DateTimeOffset]::TryParse([string]$turn.createdAt, [ref]$stamp)) { $heading += " - $($stamp.ToLocalTime().ToString('g'))" }
            "$heading`n`n$($turn.content)"
        }
    )
    return ($sections -join "`n`n") + "`n"
}

function Write-LocalModelChatConversationExport([string]$Path, [string]$Content, [switch]$Replace) {
    $temporary = Join-Path ([IO.Path]::GetDirectoryName($Path)) ('.localModelChat-export-' + [guid]::NewGuid().ToString('N') + '.tmp')
    try {
        [IO.File]::WriteAllText($temporary, $Content, [Text.UTF8Encoding]::new($false))
        if ($Replace -and [IO.File]::Exists($Path)) { [IO.File]::Replace($temporary, $Path, [NullString]::Value) }
        else { [IO.File]::Move($temporary, $Path) }
    } finally { [IO.File]::Delete($temporary) }
}

function Export-LocalModelChatConversation {
    $view = $script:chatLocalModelChat
    $chat = $view.Current
    if (-not $chat.Messages.Count) { return }
    $exportDialog = [Microsoft.Win32.SaveFileDialog]::new()
    $exportDialog.Title = 'Export conversation'
    $exportDialog.Filter = 'Markdown (*.md)|*.md|JSON (*.json)|*.json'
    $exportDialog.DefaultExt = '.md'
    $exportDialog.OverwritePrompt = $false
    $invalid = [regex]::Escape(-join [IO.Path]::GetInvalidFileNameChars())
    $filename = ($chat.Title -replace "[$invalid]", '-').Trim(' ','.')
    if (-not $filename) { $filename = 'Conversation' }
    $exportDialog.FileName = $filename
    if (-not $exportDialog.ShowDialog($view.Window)) { return }
    $path = $exportDialog.FileName
    $replaceExisting = [IO.File]::Exists($path)
    if ($replaceExisting) {
        $answer = Show-LocalModelChatDialog -Owner $view.Window -Title 'Replace chat export?' -Message "Replace the existing file?`n`n$path" -Accept 'Replace' -Cancel 'Cancel'
        if (-not $answer.Accepted) { return }
    }
    $asJson = $exportDialog.FilterIndex -eq 2 -or [IO.Path]::GetExtension($path) -eq '.json'
    $body = ConvertTo-LocalModelChatConversationExport $chat -Json:$asJson
    Write-LocalModelChatConversationExport $path $body -Replace:$replaceExisting
    $view.Feedback.Text = "Exported $([IO.Path]::GetFileName($path))."
}
