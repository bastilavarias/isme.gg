# Windows PowerShell 5.1 or PowerShell 7 on an interactive Windows desktop.
param([switch]$ExportOnly)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
$root = Split-Path -Parent $PSScriptRoot
$out = Join-Path $root 'release-media'
$raw = Join-Path $out 'raw'
$web = Join-Path $out 'website-review'
$fb = Join-Path $out 'facebook'
foreach ($dir in @($raw,$web,$fb)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
$shots = @(
    @{id='tv-home'; label='TV Home (The Odyssey if naturally featured)'; target='TV'; title='Home'},
    @{id='mobile-home'; label='Mobile Home (Spider-Man if naturally featured)'; target='Mobile'; title='Home'},
    @{id='windows-home'; label='Windows Home'; target='Windows'; title='Home'},
    @{id='spiderman'; label='Spider-Man: Brand New Day (2026) details'; target='Mobile'; title='tmdb:movie:969681'},
    @{id='odyssey'; label='The Odyssey (2026) details'; target='TV'; title='tmdb:movie:1368337'},
    @{id='breaking-bad'; label='Breaking Bad episodes'; target='TV'; title='tmdb:tv:1396'},
    @{id='mr-robot'; label='Mr. Robot details'; target='Windows'; title='tmdb:tv:62560'},
    @{id='fool-night'; label='Fool Night anime (verify TV entry, not movie)'; target='Mobile'; title='tmdb:tv:326247'},
    @{id='attack-on-titan'; label='Attack on Titan anime details'; target='Mobile'; title='tmdb:tv:1429'},
    @{id='offline'; label='Completed authorized download'; target='Mobile'; title='Authorized media'},
    @{id='profiles'; label='Fictional demo profiles'; target='TV'; title='Profiles'},
    @{id='regions'; label='Japan regional Search'; target='Mobile'; title='Regional search'},
    @{id='platforms'; label='Platform catalog discovery'; target='Mobile'; title='Platform discovery'},
    @{id='player'; label='Authorized sample playback and controls'; target='TV'; title='Authorized media'}
)
$manifestPath = Join-Path $out 'capture-manifest.json'
$records = @{}
if (Test-Path $manifestPath) {
    foreach ($record in @(Get-Content -Raw $manifestPath | ConvertFrom-Json)) {
        if ($null -ne $record) { $records[[string]$record.id] = $record }
    }
}
$commit = (& git -C $root rev-parse HEAD 2>$null | Select-Object -First 1)
function Get-Adb {
    $cmd = Get-Command adb.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    foreach ($sdk in @($env:ANDROID_HOME,$env:ANDROID_SDK_ROOT,(Join-Path $env:LOCALAPPDATA 'Android\Sdk'))) {
        if ($sdk) { $candidate=Join-Path $sdk 'platform-tools\adb.exe'; if (Test-Path $candidate) { return $candidate } }
    }
    throw 'adb.exe not found. Start your existing Android SDK setup first.'
}
function Select-AdbDevice($target) {
    $adb = Get-Adb
    $devices = @(& $adb devices | ForEach-Object { if ($_ -match '^(\S+)\s+device\s*$') { $Matches[1] } })
    if (!$devices.Count) { throw 'No authorized ADB device. Start your emulator first.' }
    for ($i=0;$i -lt $devices.Count;$i++) {
        $serial=$devices[$i]
        $avd=@(& $adb -s $serial emu avd name 2>$null | Select-Object -First 1)
        Write-Host "$($i+1). $serial $avd"
    }
    $choice = Read-Host "Select the $target device number"
    if ($choice -notmatch '^\d+$' -or [int]$choice -lt 1 -or [int]$choice -gt $devices.Count) { throw 'Invalid device selection.' }
    return @{adb=$adb; serial=$devices[[int]$choice-1]}
}
function Capture-Android($target,$dest) {
    $d=Select-AdbDevice $target
    Read-Host 'Navigate to the intended screen, let artwork settle, then press Enter' | Out-Null
    # ADB pull avoids binary stdout corruption in Windows PowerShell 5.1.
    $remote='/data/local/tmp/isme-capture-'+[Guid]::NewGuid().ToString('N')+'.png'
    try {
        & $d.adb -s $d.serial shell screencap -p $remote | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'ADB screencap failed.' }
        & $d.adb -s $d.serial pull $remote $dest | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'ADB pull failed.' }
    } finally { & $d.adb -s $d.serial shell rm -f $remote 2>$null | Out-Null }
}
if (-not ('IsmeCapture.Native' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace IsmeCapture {
    public static class Native {
        [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left,Top,Right,Bottom; }
        [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X,Y; }
        [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
        [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h,out RECT r);
        [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h,ref POINT p);
        [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
        [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
    }
}
'@
}
function Capture-Windows($dest) {
    $windows = @(Get-Process | Where-Object { $_.MainWindowHandle -ne 0 -and ($_.ProcessName -match '^isme(?:gg|[._-]|$)') })
    if (!$windows.Count) { throw 'Open the isme.gg Windows application first.' }
    for ($i=0;$i -lt $windows.Count;$i++) { Write-Host "$($i+1). $($windows[$i].ProcessName) - $($windows[$i].MainWindowTitle)" }
    $choice=Read-Host 'Select the app window number'
    if ($choice -notmatch '^\d+$' -or [int]$choice -lt 1 -or [int]$choice -gt $windows.Count) { throw 'Invalid window selection.' }
    $p=$windows[[int]$choice-1]
    Write-Host 'Switch to isme.gg NOW. Keep the app fully visible and unobstructed. Capturing in 5 seconds...'
    Start-Sleep -Seconds 5
    [void][IsmeCapture.Native]::SetProcessDPIAware()
    $h=[IsmeCapture.Native]::GetForegroundWindow()
    $owner=[uint32]0
    [void][IsmeCapture.Native]::GetWindowThreadProcessId($h,[ref]$owner)
    if ($owner -ne $p.Id -or [IsmeCapture.Native]::IsIconic($h)) { throw 'The selected isme.gg window was not in the foreground. Retry.' }
    $rect=New-Object IsmeCapture.Native+RECT
    $point=New-Object IsmeCapture.Native+POINT
    if (![IsmeCapture.Native]::GetClientRect($h,[ref]$rect) -or ![IsmeCapture.Native]::ClientToScreen($h,[ref]$point)) { throw 'Cannot locate app client area.' }
    $w=$rect.Right-$rect.Left; $height=$rect.Bottom-$rect.Top
    if ($w -lt 100 -or $height -lt 100) { throw 'Window too small.' }
    $bounds=New-Object System.Drawing.Rectangle($point.X,$point.Y,$w,$height)
    $screenBounds=[System.Windows.Forms.SystemInformation]::VirtualScreen
    if (!$screenBounds.Contains($bounds)) { throw 'App window is partly off-screen. Maximize it and retry.' }
    $bmp=New-Object System.Drawing.Bitmap($w,$height)
    $g=[System.Drawing.Graphics]::FromImage($bmp)
    try { $g.CopyFromScreen($point.X,$point.Y,0,0,$bmp.Size); $bmp.Save($dest,[System.Drawing.Imaging.ImageFormat]::Png) }
    finally { $g.Dispose(); $bmp.Dispose() }
}
function Save-Jpeg($bmp,$path) {
    $codec=[System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object MimeType -eq 'image/jpeg'
    $params=New-Object System.Drawing.Imaging.EncoderParameters(1)
    $params.Param[0]=New-Object System.Drawing.Imaging.EncoderParameter([System.Drawing.Imaging.Encoder]::Quality,[long]92)
    try { $bmp.Save($path,$codec,$params) } finally { $params.Dispose() }
}
function Draw-Fit($g,$img,$x,$y,$w,$h) {
    $scale=[Math]::Min($w/$img.Width,$h/$img.Height)
    $iw=[int]($img.Width*$scale); $ih=[int]($img.Height*$scale)
    $g.DrawImage($img,[int]($x+($w-$iw)/2),[int]($y+($h-$ih)/2),$iw,$ih)
}
function Draw-Centered($g,$text,$font,$brush,$x,$y,$w,$h) {
    $fmt=New-Object System.Drawing.StringFormat
    $fmt.Alignment=[System.Drawing.StringAlignment]::Center
    $fmt.LineAlignment=[System.Drawing.StringAlignment]::Center
    try { $g.DrawString($text,$font,$brush,(New-Object System.Drawing.RectangleF($x,$y,$w,$h)),$fmt) } finally { $fmt.Dispose() }
}
function New-Graphic($name,$heading,$ids,$width=1080,$height=1350) {
    $files=@($ids | ForEach-Object { Join-Path $raw "$_.png" })
    if (@($files | Where-Object { !(Test-Path $_) }).Count) { Write-Host "Skipping $name (missing capture; any earlier export needs review)." -ForegroundColor Yellow; return }
    $bmp=New-Object System.Drawing.Bitmap($width,$height)
    $g=[System.Drawing.Graphics]::FromImage($bmp)
    $font=New-Object System.Drawing.Font('Segoe UI',([float]($width*0.045)),[System.Drawing.FontStyle]::Bold,[System.Drawing.GraphicsUnit]::Pixel)
    $small=New-Object System.Drawing.Font('Segoe UI',([float]($width*0.023)),[System.Drawing.FontStyle]::Regular,[System.Drawing.GraphicsUnit]::Pixel)
    $accent=New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(239,112,55))
    $white=[System.Drawing.Brushes]::White
    try {
        $g.Clear([System.Drawing.Color]::FromArgb(14,15,17))
        $g.InterpolationMode=[System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.TextRenderingHint=[System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
        Draw-Centered $g 'isme.gg' $font $accent 0 14 $width 64
        Draw-Centered $g $heading $font $white 32 78 ($width-64) 70
        $top=160; $bottom=$height-72; $area=$bottom-$top
        if ($files.Count -eq 1) { $cols=1; $rows=1 } elseif ($width -gt $height) { $cols=$files.Count; $rows=1 } else { $cols=1; $rows=$files.Count }
        $cw=($width-96-16*($cols-1))/$cols; $ch=($area-12*($rows-1))/$rows
        for ($i=0;$i -lt $files.Count;$i++) {
            $img=[System.Drawing.Image]::FromFile($files[$i])
            try { Draw-Fit $g $img (48+($i%$cols)*($cw+16)) ($top+[Math]::Floor($i/$cols)*($ch+12)) $cw $ch } finally { $img.Dispose() }
        }
        Draw-Centered $g 'Free app | Android | Android TV | Windows' $small $white 0 ($height-64) $width 48
        Save-Jpeg $bmp (Join-Path $fb $name)
    } finally { $g.Dispose(); $bmp.Dispose(); $font.Dispose(); $small.Dispose(); $accent.Dispose() }
}
function Export-Captures {
    # Review staging only; do not overwrite the public site or claim a missing shot exists.
    $mapping=@{'tv-home'='tv-home';'mobile-home'='mobile-home';'windows-home'='windows-home';'breaking-bad'='tv-showcase';'attack-on-titan'='mobile-details';'offline'='offline';'profiles'='profiles';'regions'='regions-search';'platforms'='platforms-mobile';'player'='player-showcase'}
    foreach ($id in $mapping.Keys) {
        $file=Join-Path $raw "$id.png"
        if (!(Test-Path $file)) { continue }
        $img=[System.Drawing.Image]::FromFile($file)
        $scale=[Math]::Min(1,1920/[double][Math]::Max($img.Width,$img.Height))
        $bmp=[System.Drawing.Bitmap]::new([int]($img.Width*$scale),[int]($img.Height*$scale))
        $g=[System.Drawing.Graphics]::FromImage($bmp)
        try {
            $g.InterpolationMode=[System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
            $g.DrawImage($img,0,0,$bmp.Width,$bmp.Height)
            Save-Jpeg $bmp (Join-Path $web ($mapping[$id]+'.jpg'))
        } finally { $g.Dispose(); $bmp.Dispose(); $img.Dispose() }
    }
    New-Graphic '01-launch-cover.jpg' 'Your cinema. Your world.' @('tv-home','mobile-home','windows-home')
    New-Graphic '02-movies.jpg' 'Movie night, reimagined.' @('spiderman','odyssey')
    New-Graphic '03-series.jpg' 'Your next binge.' @('breaking-bad','mr-robot')
    New-Graphic '04-anime.jpg' 'Explore anime.' @('fool-night','attack-on-titan')
    New-Graphic '05-offline.jpg' 'Watch offline.' @('offline')
    New-Graphic '06-profiles.jpg' "Who's watching?" @('profiles')
    New-Graphic '07-global.jpg' 'A world of stories.' @('tv-home','regions')
    New-Graphic '08-platforms-player.jpg' 'Discover more.' @('platforms','player')
    New-Graphic 'link-preview.jpg' 'Your cinema. Your world.' @('tv-home','mobile-home','windows-home') 1200 630
    $exports=@(Get-ChildItem $fb -Filter '0*.jpg' -File | Sort-Object Name)
    if ($exports.Count) {
        $cols=4; $rows=[int][Math]::Ceiling($exports.Count/$cols)
        $sheet=New-Object System.Drawing.Bitmap(1200,([int]($rows*375)))
        $g=[System.Drawing.Graphics]::FromImage($sheet)
        try {
            $g.Clear([System.Drawing.Color]::FromArgb(14,15,17))
            for ($i=0;$i -lt $exports.Count;$i++) {
                $img=[System.Drawing.Image]::FromFile($exports[$i].FullName)
                try { Draw-Fit $g $img (($i%$cols)*300+6) ([Math]::Floor($i/$cols)*375+6) 288 363 } finally { $img.Dispose() }
            }
            Save-Jpeg $sheet (Join-Path $out 'contact-sheet.jpg')
        } finally { $g.Dispose(); $sheet.Dispose() }
    }
    Write-Host "Exports in $out. Review rights, titles, privacy and image quality before sharing." -ForegroundColor Green
}
if ($ExportOnly) { Export-Captures; return }
while ($true) {
    Write-Host "`nISME.GG | Release capture station" -ForegroundColor Cyan
    Write-Host 'Use demo profiles only. No private data or unauthorized playback/downloads.'
    for ($i=0;$i -lt $shots.Count;$i++) {
        $s=$shots[$i]; $mark=if(Test-Path (Join-Path $raw ($s.id+'.png'))){'[x]'}else{'[ ]'}
        Write-Host "$mark $($i+1). $($s.label) ($($s.target))"
    }
    Write-Host 'E. Export captured images  |  Q. Quit'
    $key=Read-Host 'Choose a shot'
    if ($key -eq 'q') { break }
    if ($key -eq 'e') { Export-Captures; continue }
    if ($key -notmatch '^\d+$' -or [int]$key -lt 1 -or [int]$key -gt $shots.Count) { continue }
    $s=$shots[[int]$key-1]
    $target=$s.target
    if ($s.id -eq 'offline') { if ((Read-Host 'Use Windows instead of mobile? [y/N]') -eq 'y') { $target='Windows' } }
    $dest=Join-Path $raw ($s.id+'.png')
    if ((Test-Path $dest) -and (Read-Host 'Replace previous capture? [y/N]') -ne 'y') { continue }
    $temp=Join-Path $raw ('.capture-'+[Guid]::NewGuid().ToString('N')+'.png')
    try {
        if ($target -eq 'Windows') { Capture-Windows $temp } else { Capture-Android $target $temp }
        $img=[System.Drawing.Image]::FromFile($temp)
        try { $width=$img.Width; $height=$img.Height } finally { $img.Dispose() }
        if ($width -lt 100 -or $height -lt 100) { throw 'Invalid capture dimensions.' }
        Move-Item -LiteralPath $temp -Destination $dest -Force
        $region=Read-Host 'Content region (e.g. GLOBAL, JP; blank if not applicable)'
        $records[$s.id]=[ordered]@{id=$s.id;file="raw/$($s.id).png";intendedTitle=$s.title;platform=$target;region=$region;width=$width;height=$height;capturedPHT=[DateTimeOffset]::UtcNow.ToOffset([TimeSpan]::FromHours(8)).ToString('o');checkoutCommit=$commit;review='Pending manual identity, privacy, artwork rights and installed build verification'}
        @($records.Values | Sort-Object id) | ConvertTo-Json -Depth 5 | Set-Content -Encoding UTF8 $manifestPath
        Write-Host "Saved $dest ($width x $height)" -ForegroundColor Green
    } catch { Write-Warning $_.Exception.Message }
    finally { if(Test-Path $temp){Remove-Item -LiteralPath $temp -Force} }
}
