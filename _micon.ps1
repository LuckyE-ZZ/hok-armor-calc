# 生成应用图标 icon-512.png / icon-192.png（深底 + 金盾 + 免伤曲线）
Add-Type -AssemblyName System.Drawing

$out = $PSScriptRoot

function New-Icon([int]$sz) {
    $k = $sz / 512.0

    $bmp = [System.Drawing.Bitmap]::new($sz, $sz)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    $g.Clear([System.Drawing.Color]::FromArgb(255, 10, 12, 17))

    # 背景径向光晕
    $glowPath = [System.Drawing.Drawing2D.GraphicsPath]::new()
    $glowPath.AddEllipse((-80 * $k), (-240 * $k), (672 * $k), (560 * $k))
    $pgb = [System.Drawing.Drawing2D.PathGradientBrush]::new($glowPath)
    $pgb.CenterColor = [System.Drawing.Color]::FromArgb(80, 64, 90, 140)
    $pgb.SurroundColors = [System.Drawing.Color[]]@([System.Drawing.Color]::FromArgb(0, 10, 12, 17))
    $g.FillPath($pgb, $glowPath)

    # 盾牌路径
    $sp = [System.Drawing.Drawing2D.GraphicsPath]::new()
    $sp.AddLine((146 * $k), (132 * $k), (366 * $k), (132 * $k))
    $sp.AddBezier((366 * $k), (132 * $k), (372 * $k), (296 * $k), (330 * $k), (374 * $k), (256 * $k), (414 * $k))
    $sp.AddBezier((256 * $k), (414 * $k), (182 * $k), (374 * $k), (140 * $k), (296 * $k), (146 * $k), (132 * $k))
    $sp.CloseFigure()

    # 盾内填充：深蓝 → 近黑（垂直渐变）
    $pTop = [System.Drawing.Point]::new([int](256 * $k), [int](120 * $k))
    $pBot = [System.Drawing.Point]::new([int](256 * $k), [int](420 * $k))
    $fb = [System.Drawing.Drawing2D.LinearGradientBrush]::new(
        $pTop, $pBot,
        [System.Drawing.Color]::FromArgb(255, 36, 46, 68),
        [System.Drawing.Color]::FromArgb(255, 14, 18, 27))
    $g.FillPath($fb, $sp)

    # 金色描边
    $q1 = [System.Drawing.Point]::new([int](256 * $k), [int](110 * $k))
    $q2 = [System.Drawing.Point]::new([int](256 * $k), [int](430 * $k))
    $gb = [System.Drawing.Drawing2D.LinearGradientBrush]::new(
        $q1, $q2,
        [System.Drawing.Color]::FromArgb(255, 255, 232, 170),
        [System.Drawing.Color]::FromArgb(255, 200, 138, 38))
    $pen = [System.Drawing.Pen]::new($gb, [single](13 * $k))
    $pen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
    $g.DrawPath($pen, $sp)

    # 曲线区域（裁到盾内）
    $clip = [System.Drawing.Drawing2D.GraphicsPath]::new()
    $clip.AddLine((170 * $k), (162 * $k), (342 * $k), (162 * $k))
    $clip.AddBezier((342 * $k), (162 * $k), (346 * $k), (292 * $k), (312 * $k), (354 * $k), (256 * $k), (388 * $k))
    $clip.AddBezier((256 * $k), (388 * $k), (200 * $k), (354 * $k), (166 * $k), (292 * $k), (170 * $k), (162 * $k))
    $clip.CloseFigure()
    $g.SetClip($clip)

    # 网格线
    $gridPen = [System.Drawing.Pen]::new([System.Drawing.Color]::FromArgb(34, 255, 255, 255), [single](2 * $k))
    foreach ($yy in @(210, 268, 326)) {
        $g.DrawLine($gridPen, (172 * $k), ($yy * $k), (344 * $k), ($yy * $k))
    }

    # 免伤曲线（凸起向上）
    $cv = [System.Drawing.Drawing2D.GraphicsPath]::new()
    $pts = [System.Drawing.PointF[]]@(
        [System.Drawing.PointF]::new([single](184 * $k), [single](350 * $k)),
        [System.Drawing.PointF]::new([single](216 * $k), [single](302 * $k)),
        [System.Drawing.PointF]::new([single](254 * $k), [single](264 * $k)),
        [System.Drawing.PointF]::new([single](294 * $k), [single](234 * $k)),
        [System.Drawing.PointF]::new([single](330 * $k), [single](214 * $k))
    )
    $cv.AddCurve($pts, 0.4)
    $curvePen = [System.Drawing.Pen]::new([System.Drawing.Color]::FromArgb(255, 250, 216, 142), [single](18 * $k))
    $curvePen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
    $curvePen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
    $g.DrawPath($curvePen, $cv)

    # 曲线上的当前点
    $dotBrush = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::FromArgb(255, 255, 238, 190))
    $g.FillEllipse($dotBrush, (316 * $k), (202 * $k), (26 * $k), (26 * $k))

    $g.ResetClip()
    $g.Dispose()
    return $bmp
}

foreach ($spec in @(@{ s = 512; n = 'icon-512.png' }, @{ s = 192; n = 'icon-192.png' })) {
    $b = New-Icon $spec.s
    $b.Save((Join-Path $out $spec.n), [System.Drawing.Imaging.ImageFormat]::Png)
    $b.Dispose()
    Write-Host ("icon {0}  {1:N1} KB" -f $spec.n, ((Get-Item (Join-Path $out $spec.n)).Length / 1KB))
}
