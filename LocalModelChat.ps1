param([switch]$Check)
$ErrorActionPreference = 'Stop'
$data = Join-Path $env:APPDATA 'Atomic Chat\data'
$modelRoot = Join-Path $data 'llamacpp\models'
$gemmaPath = Join-Path $modelRoot 'AtomicChat\gemma-4-26B-A4B-it-Q4_K_M\model.gguf'
$cliPath = Join-Path $env:APPDATA 'npm\node_modules\@opencode\cli\bin\opencode.exe'
$folder = Join-Path (Join-Path $env:LOCALAPPDATA 'ASDK') 'Local Model Chat'
$legacyFolder = Join-Path $env:LOCALAPPDATA 'Gemma OpenCode'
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
    } catch {}
}
$workspace = Join-Path $folder 'Workspace'
. (Join-Path $PSScriptRoot 'src/SettingsStore.ps1')
. (Join-Path $PSScriptRoot 'src/Server.ps1')

if ($Check) {
    try {
        if (-not (Test-Path -LiteralPath $cliPath)) { throw "OpenCode CLI not found at $cliPath" }
        Start-Gemma (New-ModelEntry (Get-Item -LiteralPath $gemmaPath))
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
        if (-not $output) { throw 'Gemma returned no text.' }
        "Gemma replied: $output"
        $previous = $env:OPENCODE_CONFIG_CONTENT
        $previousConfigHome = $env:XDG_CONFIG_HOME
        $env:XDG_CONFIG_HOME = Join-Path $folder 'Config'
        $env:OPENCODE_CONFIG_CONTENT = Get-OpenCodeConfig
        Push-Location $workspace
        try {
            & $cliPath run --standalone --agent plan --model "gemma-local/$($script:activeModel.Id)" 'Reply with the word hello.'
            if ($LASTEXITCODE -ne 0) { throw "OpenCode exited with code $LASTEXITCODE." }
        } finally {
            Pop-Location
            $env:OPENCODE_CONFIG_CONTENT = $previous
            $env:XDG_CONFIG_HOME = $previousConfigHome
        }
    } finally { Stop-Gemma }
    return
}

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName System.Windows.Forms
[xml]$markup = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Local Model Chat" Width="480" SizeToContent="Height" ResizeMode="NoResize"
        WindowStartupLocation="CenterScreen" Background="#141920" Foreground="#ECF2FA"
        FontFamily="Segoe UI" UseLayoutRounding="True">
    <Window.Resources>
        <Style x:Key="ScrollPage" TargetType="RepeatButton">
            <Setter Property="Focusable" Value="False"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="RepeatButton"><Border Background="Transparent"/></ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style TargetType="ScrollBar">
            <Setter Property="Width" Value="12"/>
            <Setter Property="MinWidth" Value="0"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ScrollBar">
                        <Grid Background="#141920">
                            <Border Background="#202A36" CornerRadius="4" Margin="2"/>
                            <Track x:Name="PART_Track" IsDirectionReversed="True">
                                <Track.DecreaseRepeatButton>
                                    <RepeatButton x:Name="PageBack" Style="{StaticResource ScrollPage}" Command="ScrollBar.PageUpCommand"/>
                                </Track.DecreaseRepeatButton>
                                <Track.Thumb>
                                    <Thumb>
                                        <Thumb.Template>
                                            <ControlTemplate TargetType="Thumb">
                                                <Border Background="Transparent">
                                                    <Border x:Name="Grip" Background="#526984" CornerRadius="4" Margin="2"/>
                                                </Border>
                                                <ControlTemplate.Triggers>
                                                    <Trigger Property="IsMouseOver" Value="True">
                                                        <Setter TargetName="Grip" Property="Background" Value="#7193B8"/>
                                                    </Trigger>
                                                    <Trigger Property="IsDragging" Value="True">
                                                        <Setter TargetName="Grip" Property="Background" Value="#77B9FE"/>
                                                    </Trigger>
                                                </ControlTemplate.Triggers>
                                            </ControlTemplate>
                                        </Thumb.Template>
                                    </Thumb>
                                </Track.Thumb>
                                <Track.IncreaseRepeatButton>
                                    <RepeatButton x:Name="PageForward" Style="{StaticResource ScrollPage}" Command="ScrollBar.PageDownCommand"/>
                                </Track.IncreaseRepeatButton>
                            </Track>
                        </Grid>
                        <ControlTemplate.Triggers>
                            <Trigger Property="Orientation" Value="Horizontal">
                                <Setter TargetName="PART_Track" Property="IsDirectionReversed" Value="False"/>
                                <Setter TargetName="PageBack" Property="Command" Value="ScrollBar.PageLeftCommand"/>
                                <Setter TargetName="PageForward" Property="Command" Value="ScrollBar.PageRightCommand"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
            <Style.Triggers>
                <Trigger Property="Orientation" Value="Horizontal">
                    <Setter Property="Width" Value="Auto"/>
                    <Setter Property="Height" Value="12"/>
                    <Setter Property="MinHeight" Value="0"/>
                </Trigger>
            </Style.Triggers>
        </Style>
        <Style TargetType="CheckBox">
            <Setter Property="Foreground" Value="#ECF2FA"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="CheckBox">
                        <Grid Background="Transparent" HorizontalAlignment="Left" MinHeight="26">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="18"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                            <Border x:Name="Box" Width="18" Height="18" VerticalAlignment="Center"
                                    Background="#202A36" BorderBrush="#6B849F" BorderThickness="1" CornerRadius="4"/>
                            <Path x:Name="Check" Data="M 4,9 L 7.5,12.5 L 14,5.5" Width="18" Height="18" VerticalAlignment="Center"
                                  Stroke="#0D233A" StrokeThickness="2" StrokeStartLineCap="Round" StrokeEndLineCap="Round"
                                  StrokeLineJoin="Round" Visibility="Hidden" IsHitTestVisible="False"/>
                            <ContentPresenter Grid.Column="1" Margin="8,0,0,0" VerticalAlignment="Center" RecognizesAccessKey="True"/>
                        </Grid>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Box" Property="BorderBrush" Value="#77B9FE"/>
                            </Trigger>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="Box" Property="Background" Value="#77B9FE"/>
                                <Setter TargetName="Box" Property="BorderBrush" Value="#77B9FE"/>
                                <Setter TargetName="Check" Property="Visibility" Value="Visible"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Box" Property="BorderBrush" Value="#FFFFFF"/>
                                <Setter TargetName="Box" Property="BorderThickness" Value="2"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter Property="Opacity" Value="0.55"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style TargetType="ProgressBar">
            <Setter Property="Height" Value="8"/>
            <Setter Property="Background" Value="#263446"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ProgressBar">
                        <Grid>
                            <Border x:Name="PART_Track" Background="{TemplateBinding Background}" CornerRadius="4"/>
                            <Border x:Name="PART_Indicator" HorizontalAlignment="Left"
                                    Background="{TemplateBinding Foreground}" CornerRadius="4"/>
                        </Grid>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style TargetType="Button">
            <Setter Property="Height" Value="56"/>
            <Setter Property="FontSize" Value="16"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Surface" Background="{TemplateBinding Background}"
                                BorderBrush="Transparent" BorderThickness="2" CornerRadius="8">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Surface" Property="Opacity" Value="0.85"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Surface" Property="Opacity" Value="0.7"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Surface" Property="BorderBrush" Value="#FFFFFF"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Surface" Property="Opacity" Value="0.4"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style x:Key="DarkDropdownItem" TargetType="ComboBoxItem">
            <Setter Property="Foreground" Value="#ECF2FA"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ComboBoxItem">
                        <Border x:Name="ItemSurface" Background="{TemplateBinding Background}" Padding="10,7" CornerRadius="4">
                            <ContentPresenter/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsSelected" Value="True">
                                <Setter TargetName="ItemSurface" Property="Background" Value="#233F5C"/>
                            </Trigger>
                            <Trigger Property="IsHighlighted" Value="True">
                                <Setter TargetName="ItemSurface" Property="Background" Value="#2B4C6D"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style x:Key="DarkDropdown" TargetType="ComboBox">
            <Setter Property="Height" Value="34"/>
            <Setter Property="Foreground" Value="#ECF2FA"/>
            <Setter Property="ItemContainerStyle" Value="{StaticResource DarkDropdownItem}"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ComboBox">
                        <Grid>
                            <ToggleButton Focusable="False" ClickMode="Press"
                                          IsChecked="{Binding IsDropDownOpen, RelativeSource={RelativeSource TemplatedParent}, Mode=TwoWay}">
                                <ToggleButton.Template>
                                    <ControlTemplate TargetType="ToggleButton">
                                        <Border Background="#202A36" BorderBrush="#3B4C60" BorderThickness="1" CornerRadius="6"/>
                                    </ControlTemplate>
                                </ToggleButton.Template>
                            </ToggleButton>
                            <ContentPresenter Margin="10,0,30,0" VerticalAlignment="Center" IsHitTestVisible="False"
                                              Content="{TemplateBinding SelectionBoxItem}"
                                              ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}"/>
                            <Path x:Name="DropdownArrow" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,11,0"
                                  Data="M0,0 L4,4 L8,0" Stroke="#ACB9CA" StrokeThickness="1.5" IsHitTestVisible="False"/>
                            <Border x:Name="FocusRing" BorderBrush="#77B9FE" BorderThickness="1"
                                    CornerRadius="6" IsHitTestVisible="False" Visibility="Collapsed"/>
                            <Popup x:Name="PART_Popup" Placement="Bottom" AllowsTransparency="True"
                                   IsOpen="{TemplateBinding IsDropDownOpen}" Focusable="False" VerticalOffset="4">
                                <Border x:Name="DropdownSurface" Background="#202A36" BorderBrush="#3B4C60" BorderThickness="1" CornerRadius="6"
                                        MinWidth="{Binding ActualWidth, RelativeSource={RelativeSource TemplatedParent}}"
                                        MaxHeight="{TemplateBinding MaxDropDownHeight}" Padding="3">
                                    <ScrollViewer VerticalScrollBarVisibility="Auto">
                                        <ItemsPresenter KeyboardNavigation.DirectionalNavigation="Contained"/>
                                    </ScrollViewer>
                                </Border>
                            </Popup>
                        </Grid>
                        <ControlTemplate.Triggers>
                            <Trigger Property="Tag" Value="OpenUp">
                                <Setter TargetName="PART_Popup" Property="Placement" Value="Top"/>
                                <Setter TargetName="PART_Popup" Property="VerticalOffset" Value="-4"/>
                                <Setter TargetName="DropdownArrow" Property="Data" Value="M0,4 L4,0 L8,4"/>
                                <Setter TargetName="DropdownSurface" Property="Width" Value="{Binding ActualWidth, RelativeSource={RelativeSource TemplatedParent}}"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocusWithin" Value="True">
                                <Setter TargetName="FocusRing" Property="Visibility" Value="Visible"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter Property="Opacity" Value="0.55"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style TargetType="Expander">
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Expander">
                        <StackPanel>
                            <ToggleButton IsChecked="{Binding IsExpanded, RelativeSource={RelativeSource TemplatedParent}, Mode=TwoWay}"
                                          Content="{TemplateBinding Header}" Foreground="#ECF2FA"
                                          ToolTip="{TemplateBinding ToolTip}">
                                <ToggleButton.Template>
                                    <ControlTemplate TargetType="ToggleButton">
                                        <Border x:Name="HeaderSurface" Background="#202A36" BorderBrush="#3B4C60"
                                                BorderThickness="1" CornerRadius="6" Padding="10,7">
                                            <DockPanel>
                                                <Path x:Name="Chevron" DockPanel.Dock="Right" VerticalAlignment="Center"
                                                      Data="M0,0 L4,4 L8,0" Stroke="#77B9FE" StrokeThickness="1.5"/>
                                                <ContentPresenter VerticalAlignment="Center" TextBlock.FontFamily="Segoe UI Light"
                                                                  TextBlock.FontSize="18"/>
                                            </DockPanel>
                                        </Border>
                                        <ControlTemplate.Triggers>
                                            <Trigger Property="IsChecked" Value="True">
                                                <Setter TargetName="Chevron" Property="Data" Value="M0,4 L4,0 L8,4"/>
                                            </Trigger>
                                            <Trigger Property="IsMouseOver" Value="True">
                                                <Setter TargetName="HeaderSurface" Property="Background" Value="#263446"/>
                                            </Trigger>
                                            <Trigger Property="IsKeyboardFocused" Value="True">
                                                <Setter TargetName="HeaderSurface" Property="BorderBrush" Value="#77B9FE"/>
                                            </Trigger>
                                        </ControlTemplate.Triggers>
                                    </ControlTemplate>
                                </ToggleButton.Template>
                            </ToggleButton>
                            <ContentPresenter x:Name="SettingsContent" Visibility="Collapsed"/>
                        </StackPanel>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsExpanded" Value="True">
                                <Setter TargetName="SettingsContent" Property="Visibility" Value="Visible"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter Property="Opacity" Value="0.55"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style TargetType="TextBox">
            <Setter Property="Background" Value="#202A36"/>
            <Setter Property="BorderBrush" Value="#3B4C60"/>
            <Setter Property="Foreground" Value="#ECF2FA"/>
            <Setter Property="CaretBrush" Value="#ECF2FA"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="TextBox">
                        <Border x:Name="InputSurface" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="1" CornerRadius="6">
                            <Grid>
                                <ScrollViewer x:Name="PART_ContentHost" Padding="{TemplateBinding Padding}"
                                              VerticalAlignment="{TemplateBinding VerticalContentAlignment}"/>
                                <TextBlock x:Name="Watermark" Text="{TemplateBinding Tag}" Foreground="#97A9BE" FontSize="12"
                                           Margin="{TemplateBinding Padding}" VerticalAlignment="Center" TextTrimming="CharacterEllipsis"
                                           IsHitTestVisible="False" Visibility="Collapsed">
                                    <TextBlock.RenderTransform><TranslateTransform X="2"/></TextBlock.RenderTransform>
                                </TextBlock>
                            </Grid>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="Text" Value="">
                                <Setter TargetName="Watermark" Property="Visibility" Value="Visible"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="InputSurface" Property="BorderBrush" Value="#77B9FE"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
            <Setter Property="Height" Value="32"/>
            <Setter Property="Padding" Value="7,0"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
        </Style>
    </Window.Resources>
    <ScrollViewer x:Name="LauncherScroll" VerticalScrollBarVisibility="Auto">
    <StackPanel x:Name="LauncherContent" Margin="24" VerticalAlignment="Top">
        <DockPanel>
            <Button x:Name="LocalModelChatSettings" DockPanel.Dock="Right" Width="38" Height="38" Margin="8,0,0,0"
                    VerticalAlignment="Center" Background="#263446" Foreground="#ECF2FA"
                    ToolTip="Settings" AutomationProperties.Name="Settings"/>
            <TextBlock Text="Local Model Chat" FontFamily="Segoe UI Light" FontSize="34" VerticalAlignment="Center"/>
        </DockPanel>
        <DockPanel Margin="0,5,0,0">
            <Button x:Name="ModelsFolder" Content="Open models folder" DockPanel.Dock="Right" Width="126" Height="30"
                    FontSize="12" Background="#263446" Foreground="#ECF2FA" Margin="8,0,0,0"/>
            <TextBlock x:Name="LibrarySummary" VerticalAlignment="Center" Foreground="#ACB9CA" TextTrimming="CharacterEllipsis"/>
        </DockPanel>
        <Label Content="_Model" Target="{Binding ElementName=ModelPicker}" Foreground="#ACB9CA" Padding="0,0,0,4" Margin="0,12,0,0"/>
        <DockPanel Margin="0,0,0,12">
            <Button x:Name="DownloadButton" DockPanel.Dock="Right" Content="Download" ToolTip="Find and download a GGUF model from Hugging Face."
                    Height="34" Width="84" Margin="8,0,0,0" FontSize="13" Background="#263446" Foreground="#ECF2FA"/>
            <Button x:Name="BrowseButton" DockPanel.Dock="Right" Content="Browse..." ToolTip="Choose a GGUF from disk, such as a Q4_K_M model. For a split file, choose the first shard." Height="34" Width="84"
                    Margin="8,0,0,0" FontSize="13" Background="#263446" Foreground="#ECF2FA"/>
            <ComboBox x:Name="ModelPicker" Style="{StaticResource DarkDropdown}"
                      AutomationProperties.Name="Model" ToolTip="Select an installed GGUF, such as Gemma 4 26B A4B.">
                <ComboBox.ItemTemplate>
                    <DataTemplate>
                        <DockPanel>
                            <Path DockPanel.Dock="Right" Stroke="#A5E4C2" StrokeThickness="2" Data="M 1,6 L 5,10 L 13,2"
                                  VerticalAlignment="Center" Margin="8,0,0,0" ToolTip="Downloaded" AutomationProperties.Name="Downloaded">
                                <Path.Style>
                                    <Style TargetType="Path">
                                        <Setter Property="Visibility" Value="Collapsed"/>
                                        <Style.Triggers>
                                            <DataTrigger Binding="{Binding Downloaded}" Value="True">
                                                <Setter Property="Visibility" Value="Visible"/>
                                            </DataTrigger>
                                        </Style.Triggers>
                                    </Style>
                                </Path.Style>
                            </Path>
                            <TextBlock Text="{Binding Name}" TextTrimming="CharacterEllipsis"/>
                        </DockPanel>
                    </DataTemplate>
                </ComboBox.ItemTemplate>
            </ComboBox>
        </DockPanel>
        <Border Background="#202B39" CornerRadius="6" Padding="10,7" Margin="0,0,0,12"
                ToolTip="Estimated from the combined GGUF file size. llama-server also needs memory for the context cache and runtime buffers. GPU offload determines how much goes to VRAM.">
            <DockPanel>
                <TextBlock Text="Model memory estimate" DockPanel.Dock="Left"/>
                <TextBlock x:Name="ModelMemory" Foreground="#ACB9CA" TextAlignment="Right"/>
            </DockPanel>
        </Border>
        <TextBlock x:Name="Status" Text="Ready to start llama-server." TextWrapping="Wrap"
                   Foreground="#ACB9CA" FontSize="14" Margin="0,0,0,18" AutomationProperties.LiveSetting="Polite"/>
        <DockPanel Margin="0,0,0,6">
            <TextBlock Text="GPU memory" DockPanel.Dock="Left"/>
            <TextBlock x:Name="Memory" TextAlignment="Right" Foreground="#ACB9CA"/>
        </DockPanel>
        <ProgressBar x:Name="MemoryBar" ToolTip="VRAM used by all apps. For example, 6 / 8 GiB means about 2 GiB is free." Foreground="#77B9FE"/>
        <DockPanel Margin="0,10,0,5">
            <TextBlock Text="System RAM" DockPanel.Dock="Left"/>
            <TextBlock x:Name="RamLabel" Text="Reading..." TextAlignment="Right" Foreground="#ACB9CA"/>
        </DockPanel>
        <ProgressBar x:Name="RamBar" Foreground="#77B9FE" AutomationProperties.Name="System RAM usage"
                     ToolTip="Physical RAM used by Windows and all running apps."/>
        <TextBlock x:Name="RamPressure" Text="Low available RAM. Windows may page to disk." TextWrapping="Wrap"
                   Foreground="#F1C489" Visibility="Collapsed" Margin="0,5,0,0"
                   ToolTip="Shown when less than 1 GiB of physical RAM is available."/>
        <DockPanel Margin="0,10,0,5">
            <TextBlock Text="CPU usage" DockPanel.Dock="Left"/>
            <TextBlock x:Name="CpuLabel" Text="Sampling..." TextAlignment="Right" Foreground="#ACB9CA"/>
        </DockPanel>
        <ProgressBar x:Name="CpuBar" Foreground="#77B9FE" AutomationProperties.Name="CPU usage"
                     ToolTip="Total CPU utilization across all logical processors."/>
        <TextBlock x:Name="DecodeSpeed" Foreground="#ACB9CA" Visibility="Collapsed" Margin="0,8,0,0"
                   ToolTip="Generation speed for the last completed reply. Prompt processing is measured separately."/>
        <Border Height="16"/>
        <Expander x:Name="Advanced" Header="Advanced settings" Foreground="#ECF2FA" Margin="0,0,0,14"
                  ToolTip="Show or hide launch settings such as context size and cache limits.">
            <StackPanel Margin="0,8,0,0">
                <TextBlock Text="Leave fields blank to use defaults. Settings apply on the next start."
                           Foreground="#ACB9CA" TextWrapping="Wrap" Margin="0,0,0,8"/>
                <UniformGrid Columns="2">
                <StackPanel Margin="0,0,10,8">
                    <Label Content="Context (tokens)" Target="{Binding ElementName=ContextSize}" Foreground="#ACB9CA" Padding="0,0,0,4"/>
                    <TextBox x:Name="ContextSize" Tag="Model default (32768 for Gemma)" ToolTip="Maximum total tokens in the conversation. Try 16384 to reduce memory use, or 32768 for more room."/>
                </StackPanel>
                <StackPanel Margin="0,0,10,8">
                    <Label Content="KV cache type" Target="{Binding ElementName=KvType}" Foreground="#ACB9CA" Padding="0,0,0,4"/>
                    <ComboBox x:Name="KvType" Style="{StaticResource DarkDropdown}" AutomationProperties.Name="KV cache type" ToolTip="Precision of the attention cache. Try q8_0 to save VRAM or f16 for full precision."/>
                </StackPanel>
                <StackPanel Margin="0,0,10,8">
                    <Label Content="GPU expert cache (MiB)" Target="{Binding ElementName=ExpertCache}" Foreground="#ACB9CA" Padding="0,0,0,4"/>
                    <TextBox x:Name="ExpertCache" Tag="Default / 0 MiB" ToolTip="GPU cache for experts stored in RAM. Try 512 MiB. Enter 0 to disable it."/>
                </StackPanel>
                <StackPanel Margin="0,0,10,8">
                    <Label Content="GPU layers" Target="{Binding ElementName=GpuLayers}" Foreground="#ACB9CA" Padding="0,0,0,4"/>
                    <TextBox x:Name="GpuLayers" Tag="Auto / e.g. 24" ToolTip="Number of model layers to offload to the GPU. Try 24, or enter 0 to offload no layers."/>
                </StackPanel>
                <StackPanel Margin="0,0,10,8">
                    <Label Content="Expert layers on CPU" Target="{Binding ElementName=CpuExperts}" Foreground="#ACB9CA" Padding="0,0,0,4"/>
                    <TextBox x:Name="CpuExperts" Tag="Model default / e.g. 23" ToolTip="MoE only. Keep experts for this many layers on the CPU. Try 23 for Gemma 26B."/>
                </StackPanel>
                <StackPanel Margin="0,0,10,8">
                    <Label Content="CPU threads" Target="{Binding ElementName=Threads}" Foreground="#ACB9CA" Padding="0,0,0,4"/>
                    <TextBox x:Name="Threads" Tag="Auto / e.g. 6" ToolTip="CPU worker threads used for token generation. Try 6 on a six-core CPU."/>
                </StackPanel>
                <StackPanel Margin="0,0,10,8">
                    <Label Content="Prompt batch size" Target="{Binding ElementName=BatchSize}" Foreground="#ACB9CA" Padding="0,0,0,4"/>
                    <TextBox x:Name="BatchSize" Tag="Default / 256" ToolTip="Maximum prompt tokens in a batch. Try 128 to reduce peak memory or 256 for the launcher default."/>
                </StackPanel>
                <StackPanel Margin="0,0,10,8">
                    <Label Content="VRAM headroom (MiB)" Target="{Binding ElementName=Headroom}" Foreground="#ACB9CA" Padding="0,0,0,4"/>
                    <TextBox x:Name="Headroom" Tag="Default / 1536 MiB" ToolTip="VRAM that automatic fitting aims to leave free. Try 1536 MiB or 2048 MiB if other apps need the GPU."/>
                </StackPanel>
                <StackPanel Margin="0,0,10,8">
                    <Label Content="RAM prompt cache (MiB)" Target="{Binding ElementName=PromptCache}" Foreground="#ACB9CA" Padding="0,0,0,4"/>
                    <TextBox x:Name="PromptCache" Tag="Server default / e.g. 512" ToolTip="Maximum RAM used to store reusable prompt states. Try 512 MiB, or enter 0 to disable this cache."/>
                </StackPanel>
                </UniformGrid>
                <Button x:Name="ResetSettings" Content="Reset settings" ToolTip="Clear overrides and restore defaults, such as the 32768-token context for Gemma." Background="#263446" Foreground="#ECF2FA"
                        Height="32" Width="112" FontSize="13" HorizontalAlignment="Left"/>
            </StackPanel>
        </Expander>
        <Expander x:Name="ServerMenu" Header="llama.cpp server details" Margin="0,0,0,14">
            <StackPanel Margin="0,8,0,0">
                <CheckBox x:Name="LanAccess" Content="Allow access from other devices" Foreground="#ECF2FA"/>
                <TextBlock Text="Applies on next start. Use on trusted networks. The API uses HTTP."
                           Foreground="#ACB9CA" TextWrapping="Wrap" Margin="0,5,0,8"/>
                <TextBox x:Name="ServerDetails" IsReadOnly="True" Height="Auto" MinHeight="34" Padding="7,6"
                         VerticalContentAlignment="Top" TextWrapping="Wrap" MaxHeight="160" VerticalScrollBarVisibility="Auto"
                         AutomationProperties.Name="llama.cpp connection details"
                         ToolTip="Select and copy the base URL, model ID, or API key."/>
            </StackPanel>
        </Expander>
        <Button x:Name="StartButton" Content="Start Model and OpenCode" ToolTip="Load the selected model and open the OpenCode CLI when the server is ready." Background="#77B9FE" Foreground="#0D233A"/>
        <Grid Margin="0,10,0,0">
            <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="10"/><ColumnDefinition/></Grid.ColumnDefinitions>
            <Button x:Name="StartServerButton" Content="Start Server Only" Background="#263446" Foreground="#ECF2FA" Height="42" FontSize="14"/>
            <Button x:Name="OpenChat" Grid.Column="2" Content="Open Chat" Background="#263446" Foreground="#ECF2FA" Height="42" FontSize="14"/>
        </Grid>
        <Grid Margin="0,12,0,0">
            <Grid.ColumnDefinitions>
                <ColumnDefinition/><ColumnDefinition Width="8"/><ColumnDefinition/><ColumnDefinition Width="8"/><ColumnDefinition Width="76"/>
            </Grid.ColumnDefinitions>
            <Button x:Name="LogButton" Content="View server log" Background="#202B39" Foreground="#DFE9F6"
                    Height="34" FontSize="13" IsEnabled="False" ToolTip="Open the last server log to check startup or memory errors."/>
            <Button x:Name="CopyApiUrl" Grid.Column="2" Content="Copy local API URL" Background="#202B39" Foreground="#DFE9F6"
                    Height="34" FontSize="13" IsEnabled="False" ToolTip="Copy the API base URL for clients on this PC."/>
            <Button x:Name="AboutButton" Grid.Column="4" Content="About" Background="#202B39" Foreground="#DFE9F6"
                    Height="34" FontSize="13" ToolTip="Show launcher information and credits."/>
        </Grid>
    </StackPanel>
    </ScrollViewer>
</Window>
'@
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
    [xml]$aboutMarkup = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="About Local Model Chat" Width="390" SizeToContent="Height" ResizeMode="NoResize"
        ShowInTaskbar="False" WindowStartupLocation="CenterOwner"
        Background="#141920" Foreground="#ECF2FA" FontFamily="Segoe UI">
    <StackPanel Margin="24">
        <TextBlock Text="Local Model Chat" FontFamily="Segoe UI Light" FontSize="29"/>
        <TextBlock Text="Download GGUF models, run a llama.cpp API, and launch OpenCode from your local model library."
                   Foreground="#ACB9CA" TextWrapping="Wrap" Margin="0,8,0,14"/>
        <TextBlock>
            <Run Text="Credit "/>
            <Hyperlink x:Name="CreditLink" NavigateUri="https://github.com/theonlyasdk" Foreground="#77B9FE"
                       ToolTip="Open theonlyasdk's GitHub profile in your browser.">theonlyasdk on GitHub</Hyperlink>
        </TextBlock>
        <Button x:Name="CloseAbout" Content="Close" IsCancel="True" IsDefault="True" Height="34" Width="86"
                HorizontalAlignment="Right" Margin="0,20,0,0" Background="#263446" Foreground="#ECF2FA" FontSize="13"/>
    </StackPanel>
</Window>
'@
    $dialog = [Windows.Markup.XamlReader]::Load([System.Xml.XmlNodeReader]::new($aboutMarkup))
    $dialog.Owner = $window
    $dialog.Icon = $window.Icon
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
    Apply-LocalModelChatLaunchDefaults -SkipLan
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
    } catch {}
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
    } catch {}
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

function Start-SelectedModel([switch]$OpenClient) {
    if ($OpenClient -and -not (Test-Path -LiteralPath $cliPath)) {
        throw "OpenCode CLI not found at $cliPath"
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
