param([string]$Version='0.1.0')
$ErrorActionPreference = 'Stop'
if ($Version -notmatch '^[0-9]+\.[0-9]+\.[0-9]+$') { throw 'Invalid desktop version.' }
$bundle=Join-Path $PSScriptRoot 'build\windows\x64\runner\Release'
foreach ($file in @('ismegg_desktop.exe','engine\classes\gg\isme\desktop\DesktopServer.class',
    'engine\native\lib\x86_64\libtorrent4j.dll','engine\runtime\bin\java.exe')) {
    if (!(Test-Path -LiteralPath (Join-Path $bundle $file) -PathType Leaf)) { throw "Incomplete bundle: $file" }
}
$compiler=Get-Command ISCC.exe -ErrorAction SilentlyContinue
$path=if($compiler){$compiler.Source}else{Join-Path "${env:ProgramFiles(x86)}" 'Inno Setup 6\ISCC.exe'}
if(!(Test-Path -LiteralPath $path -PathType Leaf)){throw 'Inno Setup 6 is required for installer packaging.'}
& $path "/DAppVersion=$Version" (Join-Path $PSScriptRoot 'packaging\windows.iss')
if ($LASTEXITCODE -ne 0) { throw 'Installer packaging failed.' }
