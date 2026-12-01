param([string]$Version='')
$ErrorActionPreference = 'Stop'
$versionLine = Get-Content (Join-Path $PSScriptRoot 'pubspec.yaml') | Where-Object { $_ -match '^version:' }
if ($versionLine -notmatch '^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+[0-9]+\s*$') { throw 'Invalid desktop package version.' }
$packageVersion = $Matches[1]
if (!$Version) { $Version = $packageVersion }
if ($Version -ne $packageVersion) { throw 'Installer version must match the desktop pubspec.' }
if ($Version -notmatch '^[0-9]+\.[0-9]+\.[0-9]+$') { throw 'Invalid desktop version.' }
$bundle=Join-Path $PSScriptRoot 'build\windows\x64\runner\Release'
foreach ($file in @('ismegg_desktop.exe','isme-live-engine.exe','engine\classes\gg\isme\desktop\DesktopServer.class',
    'engine\native\lib\x86_64\libtorrent4j.dll','engine\runtime\bin\java.exe')) {
    if (!(Test-Path -LiteralPath (Join-Path $bundle $file) -PathType Leaf)) { throw "Incomplete bundle: $file" }
}
$compiler=Get-Command ISCC.exe -ErrorAction SilentlyContinue
$path=if($compiler){$compiler.Source}else{Join-Path "${env:ProgramFiles(x86)}" 'Inno Setup 6\ISCC.exe'}
if(!(Test-Path -LiteralPath $path -PathType Leaf)){throw 'Inno Setup 6 is required for installer packaging.'}
& $path "/DAppVersion=$Version" (Join-Path $PSScriptRoot 'packaging\windows.iss')
if ($LASTEXITCODE -ne 0) { throw 'Installer packaging failed.' }
$installer = Join-Path $PSScriptRoot 'packaging\output\ismegg-desktop-setup.exe'
if (!(Test-Path -LiteralPath $installer -PathType Leaf)) { throw 'Installer missing.' }
$hash = (Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash.ToLowerInvariant()
"$hash  ismegg-desktop-setup.exe" | Set-Content -LiteralPath (Join-Path $PSScriptRoot 'packaging\output\desktop-SHA256SUMS.txt') -Encoding ascii
