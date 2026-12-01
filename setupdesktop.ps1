param(
    [switch]$Test,
    [switch]$Build,
    [switch]$Engine,
    [switch]$EngineOnly,
    [switch]$PreparedEngine,
    [switch]$PublicBuild,
    [switch]$LiveLab
)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
if ($LiveLab -and ($PublicBuild -or $EngineOnly)) { throw '-LiveLab is a development-only option.' }
if ($PublicBuild -and (!$Build -or $EngineOnly)) { throw '-PublicBuild requires -Build.' }
$versionLine = Get-Content (Join-Path $root 'desktop\pubspec.yaml') | Where-Object { $_ -match '^version:' }
if ($versionLine -notmatch '^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+[0-9]+\s*$') { throw 'Invalid desktop package version.' }
$desktopVersion = $Matches[1]
if ($env:ISME_DESKTOP_SIGNER -and $env:ISME_DESKTOP_SIGNER -notmatch '^[0-9a-fA-F]{40}$') { throw 'Invalid desktop signer pin.' }
# Reuse the owner's existing ignored Android metadata configuration for development.
# Never echo credentials, embed them in binaries, or pass them on a command line.
if (!$env:TMDB_READ_TOKEN -and !$env:TMDB_API_KEY) {
    $metadataFile = Join-Path $root 'android\metadata.properties'
    if (Test-Path -LiteralPath $metadataFile -PathType Leaf) {
        foreach ($line in (Get-Content -LiteralPath $metadataFile)) {
            if ($line -match '^\s*(TMDB_READ_TOKEN|TMDB_API_KEY)\s*=\s*(\S.*?)\s*$') {
                [Environment]::SetEnvironmentVariable($Matches[1], $Matches[2].Trim(), 'Process')
            }
        }
    }
}
if ($EngineOnly) {
    & (Join-Path $root 'desktop\prepare-engine.ps1') -BundleRuntime -Force:$Engine -ValidateOnly:$PreparedEngine
    return
}
$pin = Get-Content (Join-Path $root 'toolchain.json') -Raw | ConvertFrom-Json
if ($env:ISME_FLUTTER_DIR -and (Test-Path (Join-Path $env:ISME_FLUTTER_DIR 'bin\flutter.bat'))) {
    $flutter = Join-Path $env:ISME_FLUTTER_DIR 'bin\flutter.bat'
    $dart = Join-Path $env:ISME_FLUTTER_DIR 'bin\dart.bat'
} else {
    $flutter = (Get-Command flutter -ErrorAction Stop).Source
    $dart = (Get-Command dart -ErrorAction Stop).Source
}
function Invoke-Flutter {
    & $flutter @args
    if ($LASTEXITCODE -ne 0) { throw "Flutter failed ($LASTEXITCODE): $args" }
}
$version = & $flutter --version --machine | ConvertFrom-Json
if ($LASTEXITCODE -ne 0 -or $version.frameworkVersion -ne $pin.flutter -or $version.dartSdkVersion -ne $pin.dart) {
    throw "Required Flutter $($pin.flutter) / Dart $($pin.dart)."
}
Push-Location $root
try {
    & $dart tools/prepare_fonts.dart
    if ($LASTEXITCODE -ne 0) { throw 'Font preparation failed.' }
    # Every launch includes a validated torrent engine; never silently open browse-only mode.
    & (Join-Path $root 'desktop\prepare-engine.ps1') -BundleRuntime -Force:$Engine -ValidateOnly:$PreparedEngine
    $engineTarget = Join-Path $root 'desktop\native-engine\target'
    $env:ISME_DESKTOP_ENGINE = $engineTarget
    if ($LiveLab) {
        $go = (Get-Command go -ErrorAction Stop).Source
        Push-Location (Join-Path $root 'desktop\live-engine')
        try {
            & $go test ./...
            if ($LASTEXITCODE -ne 0) { throw 'Live engine tests failed.' }
            New-Item -ItemType Directory -Force bin | Out-Null
            & $go build -trimpath -o bin/isme-live-engine.exe .
            if ($LASTEXITCODE -ne 0) { throw 'Live engine build failed.' }
            $env:ISME_LIVE_ENGINE = (Resolve-Path bin/isme-live-engine.exe).Path
        } finally { Pop-Location }
    }
    Push-Location (Join-Path $root 'desktop')
    try {
        if (-not (Test-Path 'windows/CMakeLists.txt')) {
            Invoke-Flutter create --platforms=windows --project-name ismegg_desktop --org gg.isme --no-pub --empty .
        }
        & (Join-Path $root 'desktop\configure-windows-runner.ps1')
        Invoke-Flutter pub get
        if ($Test -or $Build) {
            Invoke-Flutter analyze --no-pub --no-fatal-infos
            Invoke-Flutter test --no-pub
        }
        if ($Build) {
            $publicFlag = if ($PublicBuild) { 'true' } else { 'false' }
            $defines = @("--dart-define=ISME_DESKTOP_VERSION=$desktopVersion", "--dart-define=ISME_DESKTOP_PUBLIC_BUILD=$publicFlag")
            if ($PublicBuild -and $env:ISME_DESKTOP_SIGNER) { $defines += "--dart-define=ISME_DESKTOP_SIGNER=$($env:ISME_DESKTOP_SIGNER)" }
            Invoke-Flutter build windows --release --no-pub @defines
            $release = Join-Path (Get-Location) 'build\windows\x64\runner\Release'
            $engineDir = Join-Path $release 'engine'
            New-Item -ItemType Directory -Force $engineDir | Out-Null
            Copy-Item 'native-engine\target\classes' $engineDir -Recurse -Force
            Copy-Item 'native-engine\target\dependency' $engineDir -Recurse -Force
            Copy-Item 'native-engine\target\native' $engineDir -Recurse -Force
            if (!(Test-Path 'native-engine\target\runtime\bin\java.exe')) { throw 'Prepared engine runtime missing.' }
            Copy-Item 'native-engine\target\runtime' $engineDir -Recurse -Force
            if ($LiveLab) { Copy-Item $env:ISME_LIVE_ENGINE (Join-Path $release 'isme-live-engine.exe') -Force }
            if ($PublicBuild -and (Test-Path (Join-Path $release 'isme-live-engine.exe'))) { throw 'Experimental live engine exists in the bundle. Clean the previous desktop build before a public build.' }
        } elseif (-not $Test) {
            Invoke-Flutter run -d windows --no-pub
        }
    } finally { Pop-Location }
} finally { Pop-Location }
