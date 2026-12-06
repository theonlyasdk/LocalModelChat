$localModelChatThinkingPatterns = @(
    @{ Id='tap'; Name='Finger taps'; Detail='Three uneven double taps'; Period=1050; Offsets=@(0,82,185)
        Y=@(0,0,115,-5,220,1,295,-2,405,0); Tint=@(0,0,115,1,390,0) }
    @{ Id='wave'; Name='Wave'; Detail='A rise and fall across the row'; Period=930; Offsets=@(0,118,248)
        Y=@(0,0,185,-5,400,3,635,0); Tint=@(0,0,185,0.75,580,0) }
    @{ Id='pulse'; Name='Pulse'; Detail='A quick swell from left to right'; Period=880; Offsets=@(0,108,225)
        Scale=@(0,1,140,1.26,325,1); Tint=@(0,0,140,1,330,0); Opacity=@(0,0.67,140,1,325,0.67) }
    @{ Id='orbit'; Name='Orbit'; Detail='A rotating triangle of three dots'; Period=1550; Offsets=@(0,125,260); Triangle=$true
        Angle=@(0,0,1550,360); LinearAngle=$true; Tint=@(0,0,290,0.74,625,0) }
    @{ Id='rock'; Name='Pendulum'; Detail='The row rocks gently back and forth'; Period=1100; Offsets=@(0,64,140)
        Angle=@(0,0,275,-21,825,21,1100,0); Tint=@(0,0,275,0.7,690,0) }
    @{ Id='slide'; Name='Slide'; Detail='A short horizontal sweep'; Period=940; Offsets=@(0,62,151)
        X=@(0,0,215,2.5,480,-2.5,710,0); Tint=@(0,0,215,0.76,610,0) }
    @{ Id='ripple'; Name='Ripple'; Detail='A pulse from the center outward'; Period=1060; Offsets=@(132,0,132)
        Scale=@(0,0.89,170,1.21,495,0.89); Tint=@(0,0,170,1,490,0) }
    @{ Id='seesaw'; Name='Seesaw'; Detail='The center and edges move in opposition'; Period=920; Offsets=@(0,28,0); OpposeCenter=$true
        Y=@(0,0,255,-4,640,4,920,0); Tint=@(0,0,255,0.7,680,0) }
    @{ Id='breathe'; Name='Breathe'; Detail='The dots brighten and expand together'; Period=1450; Offsets=@(0,0,0)
        Scale=@(0,0.88,610,1.17,1450,0.88); Opacity=@(0,0.57,610,1,1450,0.57); Tint=@(0,0,610,0.8,1450,0) }
    @{ Id='shimmer'; Name='Thinking shimmer'; Detail='A highlight travels across the dots and text'; Period=1500; Offsets=@(0,82,201); Text=$true
        Tint=@(0,0,240,1,600,0) }
)

function Get-LocalModelChatAccentTint([double]$Amount) {
    $accent = [Windows.Media.ColorConverter]::ConvertFromString('#77B9FE')
    return [Windows.Media.Color]::FromRgb(
        [byte]($accent.R + (255 - $accent.R) * $Amount),
        [byte]($accent.G + (255 - $accent.G) * $Amount),
        [byte]($accent.B + (255 - $accent.B) * $Amount))
}

function New-LocalModelChatThinkingView {
    $root = [Windows.Controls.StackPanel]::new()
    $root.Orientation = 'Horizontal'
    $stage = [Windows.Controls.Canvas]::new()
    $stage.Width = 33
    $stage.Height = 24
    $stage.RenderTransformOrigin = [Windows.Point]::new(0.5, 0.5)
    $angle = [Windows.Media.RotateTransform]::new()
    $stage.RenderTransform = $angle
    [void]$root.Children.Add($stage)

    $dots = @(for ($index = 0; $index -lt 3; $index++) {
        $dot = [Windows.Shapes.Ellipse]::new()
        $dot.Width = 7
        $dot.Height = 7
        $dot.RenderTransformOrigin = [Windows.Point]::new(0.5, 0.5)
        $scale = [Windows.Media.ScaleTransform]::new()
        $move = [Windows.Media.TranslateTransform]::new()
        $transforms = [Windows.Media.TransformGroup]::new()
        $transforms.Children.Add($scale)
        $transforms.Children.Add($move)
        $dot.RenderTransform = $transforms
        $ink = [Windows.Media.SolidColorBrush]::new((Get-LocalModelChatAccentTint 0.08))
        $dot.Fill = $ink
        [Windows.Controls.Canvas]::SetLeft($dot, 3 + 10 * $index)
        [Windows.Controls.Canvas]::SetTop($dot, 8.5)
        [void]$stage.Children.Add($dot)
        @{ Shape = $dot; Scale = $scale; Move = $move; Ink = $ink }
    })
    $label = [Windows.Controls.TextBlock]::new()
    $label.Text = 'Thinking'
    $label.VerticalAlignment = 'Center'
    $label.Margin = [Windows.Thickness]::new(4,0,0,0)
    $label.Visibility = 'Collapsed'
    $label.FontSize = 12
    $shine = [Windows.Media.LinearGradientBrush]::new()
    $shine.StartPoint = [Windows.Point]::new(0, 0.5)
    $shine.EndPoint = [Windows.Point]::new(1, 0.5)
    $shine.GradientStops.Add([Windows.Media.GradientStop]::new((Get-LocalModelChatAccentTint 0.1), 0.25))
    $shine.GradientStops.Add([Windows.Media.GradientStop]::new((Get-LocalModelChatAccentTint 0.68), 0.5))
    $shine.GradientStops.Add([Windows.Media.GradientStop]::new((Get-LocalModelChatAccentTint 0.1), 0.75))
    $sweep = [Windows.Media.TranslateTransform]::new()
    $shine.RelativeTransform = $sweep
    $label.Foreground = $shine
    [void]$root.Children.Add($label)
    return @{ Root = $root; Stage = $stage; Angle = $angle; Dots = $dots; Label = $label; Sweep = $sweep }
}

function Set-LocalModelChatThinkingTrack($Element, $Property, $Frames, [int]$Period, [int]$Delay = 0,
    [double]$Direction = 1, [switch]$Linear, [switch]$Color) {
    $animation = $null
    if ($Frames) {
        $animation = if ($Color) { [Windows.Media.Animation.ColorAnimationUsingKeyFrames]::new() }
            else { [Windows.Media.Animation.DoubleAnimationUsingKeyFrames]::new() }
        $animation.BeginTime = [TimeSpan]::FromMilliseconds($Delay)
        $animation.Duration = [Windows.Duration]::new([TimeSpan]::FromMilliseconds($Period))
        $animation.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
        $ease = [Windows.Media.Animation.KeySpline]::new(0.77, 0, 0.175, 1)
        for ($index = 0; $index -lt $Frames.Count; $index += 2) {
            $keyTime = [Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds($Frames[$index]))
            $value = $Frames[$index + 1] * $Direction
            $frame = if ($Color) {
                [Windows.Media.Animation.LinearColorKeyFrame]::new((Get-LocalModelChatAccentTint (0.08 + 0.47 * $value)), $keyTime)
            } elseif ($Linear) {
                [Windows.Media.Animation.LinearDoubleKeyFrame]::new($value, $keyTime)
            } else {
                [Windows.Media.Animation.SplineDoubleKeyFrame]::new($value, $keyTime, $ease)
            }
            [void]$animation.KeyFrames.Add($frame)
        }
    }
    $Element.BeginAnimation($Property, $animation)
}

function Set-LocalModelChatThinkingView($View, $Pattern, [bool]$Playing) {
    $animated = $Playing -and [Windows.SystemParameters]::ClientAreaAnimation
    $motion = if ($animated) { $Pattern } else { @{} }
    $View.Label.Visibility = if ($Pattern.Text) { 'Visible' } else { 'Collapsed' }
    for ($index = 0; $index -lt $View.Dots.Count; $index++) {
        $dot = $View.Dots[$index]
        $left = 3 + 10 * $index
        $top = 8.5
        if ($Pattern.Triangle) {
            $theta = (2 * [Math]::PI * $index / 3) - [Math]::PI / 2
            $left = 13 + 8 * [Math]::Cos($theta)
            $top = 8.5 + 8 * [Math]::Sin($theta)
        }
        [Windows.Controls.Canvas]::SetLeft($dot.Shape, $left)
        [Windows.Controls.Canvas]::SetTop($dot.Shape, $top)
        $delay = $Pattern.Offsets[$index]
        $direction = if ($Pattern.OpposeCenter -and $index -eq 1) { -1 } else { 1 }
        Set-LocalModelChatThinkingTrack $dot.Move ([Windows.Media.TranslateTransform]::XProperty) $motion.X $Pattern.Period $delay
        Set-LocalModelChatThinkingTrack $dot.Move ([Windows.Media.TranslateTransform]::YProperty) $motion.Y $Pattern.Period $delay $direction
        Set-LocalModelChatThinkingTrack $dot.Scale ([Windows.Media.ScaleTransform]::ScaleXProperty) $motion.Scale $Pattern.Period $delay
        Set-LocalModelChatThinkingTrack $dot.Scale ([Windows.Media.ScaleTransform]::ScaleYProperty) $motion.Scale $Pattern.Period $delay
        Set-LocalModelChatThinkingTrack $dot.Shape ([Windows.UIElement]::OpacityProperty) $motion.Opacity $Pattern.Period $delay
        Set-LocalModelChatThinkingTrack $dot.Ink ([Windows.Media.SolidColorBrush]::ColorProperty) $motion.Tint $Pattern.Period $delay -Color
    }
    Set-LocalModelChatThinkingTrack $View.Angle ([Windows.Media.RotateTransform]::AngleProperty) $motion.Angle $Pattern.Period -Linear:([bool]$Pattern.LinearAngle)
    $sweepFrames = if ($animated -and $Pattern.Text) { @(0,-0.95,1050,0.95) }
    Set-LocalModelChatThinkingTrack $View.Sweep ([Windows.Media.TranslateTransform]::XProperty) $sweepFrames $Pattern.Period -Linear
}

function Get-LocalModelChatThinkingPattern([string]$Id) {
    $pattern = $localModelChatThinkingPatterns | Where-Object Id -EQ $Id | Select-Object -First 1
    if ($pattern) { return $pattern }
    return $localModelChatThinkingPatterns[0]
}

function New-LocalModelChatThinkingPreview($Pattern) {
    $item = [Windows.Controls.ListBoxItem]::new()
    $indicator = New-LocalModelChatThinkingView
    $row = [Windows.Controls.DockPanel]::new()
    $preview = [Windows.Controls.Border]::new()
    $preview.Background = '#172434'
    $preview.CornerRadius = [Windows.CornerRadius]::new(6)
    $preview.Width = 130
    $preview.Height = 32
    $preview.Margin = [Windows.Thickness]::new(10,0,0,0)
    [Windows.Controls.DockPanel]::SetDock($preview, [Windows.Controls.Dock]::Right)
    $indicator.Root.HorizontalAlignment = 'Center'
    $indicator.Root.VerticalAlignment = 'Center'
    $preview.Child = $indicator.Root
    [void]$row.Children.Add($preview)
    $labels = [Windows.Controls.StackPanel]::new()
    $labels.VerticalAlignment = 'Center'
    $name = [Windows.Controls.TextBlock]::new()
    $name.Text = $Pattern.Name
    $name.FontWeight = [Windows.FontWeights]::SemiBold
    [void]$labels.Children.Add($name)
    $detail = [Windows.Controls.TextBlock]::new()
    $detail.Text = $Pattern.Detail
    $detail.Foreground = '#ACB9CA'
    $detail.FontSize = 12
    [void]$labels.Children.Add($detail)
    [void]$row.Children.Add($labels)
    $item.Content = $row
    $item.Tag = @{ Pattern = $Pattern; Preview = $indicator }
    [Windows.Automation.AutomationProperties]::SetName($item, $Pattern.Name)
    Set-LocalModelChatThinkingView $indicator $Pattern $false
    $item.Add_IsVisibleChanged({
        param($sender, $eventArgs)
        Set-LocalModelChatThinkingView $sender.Tag.Preview $sender.Tag.Pattern $sender.IsVisible
    })
    return $item
}
