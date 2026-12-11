# CI-only test. Installs two different real Windows preview builds on an
# ephemeral runner. No public release, live update server or signing bypass
# in the application. Silent flags here are only for unattended test setup.
$ErrorActionPreference = 'Stop'
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_OS -ne 'Windows') {
    throw 'This installer test is restricted to an ephemeral Windows CI runner.'
}
$root = $PSScriptRoot
$installer = Join-Path $root 'packaging\output\ismegg-desktop-setup.exe'
$checksums = Join-Path $root 'packaging\output\desktop-SHA256SUMS.txt'
$expected = ((Get-Content -LiteralPath $checksums -Raw).Trim() -split '\s+')[0]
if ((Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash -ne $expected) {
    throw 'Packaged installer checksum mismatch.'
}
$versionLine = Get-Content (Join-Path $root 'pubspec.yaml') | Where-Object { $_ -match '^version:' }
if ($versionLine -notmatch '^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+[0-9]+\s*$') { throw 'Invalid desktop version.' }
$version = $Matches[1]
$oldVersion = '0.0.0'
if ([version]$version -le [version]$oldVersion) { throw 'Expected a newer preview version.' }
$testRoot = Join-Path $env:RUNNER_TEMP ('ismegg-upgrade-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $testRoot | Out-Null
$installDir = Join-Path $testRoot 'Installed'
$exe = Join-Path $installDir 'ismegg_desktop.exe'
$oldInstaller = Join-Path $testRoot 'baseline.exe'

function Invoke-Installer([string]$Path, [string[]]$Extra = @()) {
    $arguments = @('/VERYSILENT','/SUPPRESSMSGBOXES','/NORESTART',('/DIR="' + $installDir + '"')) + $Extra
    $p = Start-Process -FilePath $Path -ArgumentList $arguments -PassThru
    # Do not use Start-Process -Wait: it also waits on the relaunched app.
    if (!$p.WaitForExit(120000)) { $p.Kill(); throw 'Installer timed out.' }
    if ($p.ExitCode -ne 0) { throw "Installer exited with $($p.ExitCode)." }
}
function Assert-Version([string]$Expected) {
    if (!(Test-Path -LiteralPath $exe -PathType Leaf)) { throw 'Installed executable missing.' }
    $info = [Diagnostics.FileVersionInfo]::GetVersionInfo($exe)
    $actual = "$($info.FileMajorPart).$($info.FileMinorPart).$($info.FileBuildPart)"
    if ($actual -ne $Expected) { throw "Installed executable version $actual; expected $Expected." }
}
function Get-TestApp {
    @(Get-Process -Name 'ismegg_desktop' -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -eq $exe })
}
function Wait-TestApp {
    $deadline = [DateTime]::UtcNow.AddSeconds(35)
    do {
        $apps = @(Get-TestApp)
        if ($apps.Count -eq 1) {
            $apps[0].Refresh()
            if ($apps[0].MainWindowHandle -ne 0) {
                Start-Sleep -Seconds 3
                if (@(Get-TestApp).Count -eq 1) { return }
            }
        }
        Start-Sleep -Milliseconds 250
    } while ([DateTime]::UtcNow -lt $deadline)
    throw 'Installed app did not open its window.'
}
function Stop-TestApp {
    foreach ($p in @(Get-TestApp)) {
        if (!$p.CloseMainWindow() -or !$p.WaitForExit(10000)) {
            $p.Kill()
            if (!$p.WaitForExit(5000)) { throw 'Test app did not exit.' }
        }
    }
}

try {
    # The candidate installer is already packaged and archived. Build an
    # older real executable in the ignored runner output solely for this test.
    Push-Location $root
    try {
        flutter build windows --release --no-pub --build-name=$oldVersion --build-number=1 "--dart-define=ISME_DESKTOP_VERSION=$oldVersion" --dart-define=ISME_DESKTOP_PUBLIC_BUILD=false
        if ($LASTEXITCODE -ne 0) { throw 'Baseline Windows build failed.' }
    } finally { Pop-Location }
    $bundle = Join-Path $root 'build\windows\x64\runner\Release'
    $engineDir = Join-Path $bundle 'engine'
    New-Item -ItemType Directory -Force $engineDir | Out-Null
    foreach ($part in @('classes','dependency','native','runtime')) {
        Copy-Item (Join-Path $root "native-engine\target\$part") $engineDir -Recurse -Force
    }
    $compiler = Get-Command ISCC.exe -ErrorAction SilentlyContinue
    $iscc = if ($compiler) { $compiler.Source } else { Join-Path "${env:ProgramFiles(x86)}" 'Inno Setup 6\ISCC.exe' }
    & $iscc "/DAppVersion=$oldVersion" "/O$testRoot" '/Fbaseline' (Join-Path $root 'packaging\windows.iss')
    if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath $oldInstaller)) { throw 'Baseline packaging failed.' }

    Invoke-Installer $oldInstaller
    Assert-Version $oldVersion
    Start-Process -FilePath $exe | Out-Null
    Wait-TestApp

    # Startup must create the v2 database even before the profile selector.
    # Both installers use the same current schema (only version differs).
    # Seed a scoped synthetic resume record and verify subsequent updates preserve it.
    $deadline = [DateTime]::UtcNow.AddSeconds(30)
    do {
        $dbs = @(Get-ChildItem -LiteralPath $env:APPDATA -Filter 'ismegg.sqlite3' -File -Recurse -ErrorAction SilentlyContinue |
            Where-Object { $_.Directory.Name -eq 'library' })
        if ($dbs.Count -eq 1) { break }
        if ($dbs.Count -gt 1) { throw 'Multiple app library databases found.' }
        Start-Sleep -Seconds 1
    } while ([DateTime]::UtcNow -lt $deadline)
    if ($dbs.Count -ne 1) { throw "Expected one app library database; found $($dbs.Count)." }
    $db = $dbs[0].FullName
    Stop-TestApp
    python -c "import sqlite3,sys; c=sqlite3.connect(sys.argv[1]); c.execute('INSERT OR REPLACE INTO library(key,value) VALUES(?,?)', ('profile:local-11111111111111111111111111111111:desktop.resume.imdb:tt1234567','123')); c.commit(); c.close()" $db
    if ($LASTEXITCODE -ne 0) { throw 'Could not seed test resume record.' }

    # Use the same upgrade switch as DesktopUpdates.launchInstaller.
    Invoke-Installer $installer @('/ISMEUPDATE=1')
    Assert-Version $version
    Wait-TestApp
    python -c "import sqlite3,sys; c=sqlite3.connect(sys.argv[1]); row=c.execute('SELECT value FROM library WHERE key=?',('profile:local-11111111111111111111111111111111:desktop.resume.imdb:tt1234567',)).fetchone(); c.close(); assert row == ('123',), 'Resume record not preserved'" $db
    if ($LASTEXITCODE -ne 0) { throw 'Library record not preserved.' }
    Write-Host "PASS: Windows installer upgraded $oldVersion to $version, relaunched the app, and preserved the SQLite resume record."
} finally {
    Stop-TestApp
}
