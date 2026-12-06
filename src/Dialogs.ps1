$localModelChatDialogTemplate = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="410" SizeToContent="Height" ResizeMode="NoResize" ShowInTaskbar="False"
        Background="#141920" Foreground="#ECF2FA" FontFamily="Segoe UI">
    <StackPanel Margin="20">
        <DockPanel LastChildFill="True" Margin="0,0,0,11">
            <Border x:Name="DialogGlyph" DockPanel.Dock="Left" Width="32" Height="32" CornerRadius="7"
                    Background="#26394E" Margin="0,0,10,0"/>
            <TextBlock x:Name="DialogTitle" FontSize="19" FontWeight="SemiBold" TextWrapping="Wrap" VerticalAlignment="Center"/>
        </DockPanel>
        <ScrollViewer VerticalScrollBarVisibility="Auto" MaxHeight="250">
            <TextBlock x:Name="DialogMessage" Foreground="#BFD0E3" TextWrapping="Wrap"/>
        </ScrollViewer>
        <StackPanel x:Name="InputArea" Visibility="Collapsed" Margin="0,12,0,0">
            <Label x:Name="DialogInputLabel" Target="{Binding ElementName=DialogInput}" Foreground="#BFD0E3" Padding="0,0,0,5"/>
            <TextBox x:Name="DialogInput" Height="34" MaxLength="160"/>
        </StackPanel>
        <CheckBox x:Name="DialogRemember" Content="Remember this choice" Visibility="Collapsed" Margin="0,12,0,0"/>
        <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,17,0,0">
            <Button x:Name="DialogCancel" Width="96" Height="34" FontSize="13" Margin="0,0,8,0"
                    Background="#293D52" Foreground="#ECF2FA"/>
            <Button x:Name="DialogAccept" Width="112" Height="34" FontSize="13"
                    Background="#77B9FE" Foreground="#0D233A"/>
        </StackPanel>
    </StackPanel>
</Window>
'@

function Show-LocalModelChatDialog {
    param(
        [Windows.Window]$Owner,
        [string]$Title,
        [string]$Message,
        [string]$Accept = 'OK',
        [string]$Cancel = '',
        [ValidateSet('Info','Error','Danger')][string]$Kind = 'Info',
        [string]$InputLabel,
        [string]$Value,
        [int]$InputLimit = 160,
        [switch]$Remember
    )
    [xml]$markup = $localModelChatDialogTemplate
    $dialog = [Windows.Markup.XamlReader]::Load([System.Xml.XmlNodeReader]::new($markup))
    $dialog.Resources.MergedDictionaries.Add($window.Resources)
    $dialog.Icon = $window.Icon
    if ($Owner -and $Owner.IsLoaded) {
        $dialog.Owner = $Owner
        $dialog.WindowStartupLocation = 'CenterOwner'
    } else { $dialog.WindowStartupLocation = 'CenterScreen' }
    $dialog.Title = $Title
    $dialog.FindName('DialogTitle').Text = $Title
    $dialog.FindName('DialogMessage').Text = $Message
    $glyph = $dialog.FindName('DialogGlyph')
    $glyph.Child = New-LocalModelChatIcon $(if ($Kind -eq 'Danger') { 'trash-2' } elseif ($Kind -eq 'Error') { 'terminal' } else { 'message-square' }) 17 '#BCD2EC'
    $yes = $dialog.FindName('DialogAccept')
    $no = $dialog.FindName('DialogCancel')
    $inputControl = $dialog.FindName('DialogInput')
    $check = $dialog.FindName('DialogRemember')
    $yes.Content = $Accept
    $yes.IsDefault = $Kind -ne 'Danger'
    if ($Kind -eq 'Danger') { $yes.Background = '#F2A7B7'; $yes.Foreground = '#391522' }
    $no.Content = $Cancel
    $no.Visibility = if ($Cancel) { 'Visible' } else { 'Collapsed' }
    $check.Visibility = if ($Remember) { 'Visible' } else { 'Collapsed' }
    if ($InputLabel) {
        $dialog.FindName('InputArea').Visibility = 'Visible'
        $dialog.FindName('DialogInputLabel').Content = $InputLabel
        $inputControl.Text = $Value
        $inputControl.MaxLength = $InputLimit
        Set-LocalModelChatTextMenu $inputControl
    }
    $dialog.Add_PreviewKeyDown({
        param($sender, $eventArgs)
        if ($eventArgs.Key -eq 'Escape') { $eventArgs.Handled = $true; $sender.Close() }
    })
    $yes.Add_Click({
        param($sender, $eventArgs)
        $popup = [Windows.Window]::GetWindow($sender)
        if ($popup.FindName('InputArea').Visibility -eq 'Visible' -and
            -not $popup.FindName('DialogInput').Text.Trim()) { return }
        $popup.Tag = 'accept'
        $popup.Close()
    })
    $no.Add_Click({
        param($sender, $eventArgs)
        $popup = [Windows.Window]::GetWindow($sender)
        $popup.Tag = 'decline'
        $popup.Close()
    })
    $dialog.Add_ContentRendered({
        param($sender, $eventArgs)
        if ($sender.FindName('InputArea').Visibility -eq 'Visible') {
            $field = $sender.FindName('DialogInput')
            [void]$field.Focus()
            $field.SelectAll()
        } elseif ($sender.FindName('DialogCancel').Visibility -eq 'Visible') {
            [void]$sender.FindName('DialogCancel').Focus()
        }
    })
    [void]$dialog.ShowDialog()
    return @{
        Accepted = $dialog.Tag -eq 'accept'; Declined = $dialog.Tag -eq 'decline'
        Remember = [bool]($dialog.Tag -and $check.IsChecked); Text = $inputControl.Text.Trim()
    }
}
