$script:localModelChatIcons = @{}
$iconDirectory = Join-Path $PSScriptRoot '../assets/lucide'
foreach ($iconFile in Get-ChildItem -LiteralPath $iconDirectory -Filter '*.svg' -File) {
    [xml]$svg = [IO.File]::ReadAllText($iconFile.FullName)
    $geometry = [Windows.Media.GeometryGroup]::new()
    foreach ($shape in $svg.DocumentElement.ChildNodes) {
        $part = switch ($shape.LocalName) {
            'path' { [Windows.Media.Geometry]::Parse($shape.GetAttribute('d')) }
            'line' {
                [Windows.Media.LineGeometry]::new(
                    [Windows.Point]::new($shape.x1, $shape.y1), [Windows.Point]::new($shape.x2, $shape.y2))
            }
            'circle' { [Windows.Media.EllipseGeometry]::new([Windows.Point]::new($shape.cx, $shape.cy), $shape.r, $shape.r) }
            'rect' {
                $rect = [Windows.Rect]::new($shape.x, $shape.y, $shape.width, $shape.height)
                [Windows.Media.RectangleGeometry]::new($rect, [double]$shape.rx, [double]$shape.rx)
            }
            'polyline' { [Windows.Media.Geometry]::Parse('M ' + $shape.points) }
            default { throw "Unsupported Lucide element $($shape.LocalName) in $($iconFile.Name)." }
        }
        $geometry.Children.Add($part)
    }
    $geometry.Freeze()
    $script:localModelChatIcons[$iconFile.BaseName] = $geometry
}

function New-LocalModelChatIcon([string]$Name, [double]$Size, [Windows.Media.Brush]$Color) {
    $path = [Windows.Shapes.Path]::new()
    $path.Data = $script:localModelChatIcons[$Name]
    $path.Stroke = $Color
    $path.StrokeThickness = 2
    $path.StrokeStartLineCap = 'Round'
    $path.StrokeEndLineCap = 'Round'
    $path.StrokeLineJoin = 'Round'
    $canvas = [Windows.Controls.Canvas]::new()
    $canvas.Width = 24
    $canvas.Height = 24
    [void]$canvas.Children.Add($path)
    $icon = [Windows.Controls.Viewbox]::new()
    $icon.Width = $Size
    $icon.Height = $Size
    $icon.VerticalAlignment = 'Center'
    $icon.Child = $canvas
    return $icon
}
