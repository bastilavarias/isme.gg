param(
    [switch]$Test,
    [switch]$Build,
    [switch]$Engine,
    [switch]$EngineOnly,
    [switch]$PreparedEngine,
    [switch]$PublicBuild
)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
if ($PublicBuild -and (!$Build -or $EngineOnly)) { throw '-PublicBuild requires -Build.' }
$versionLine = Get-Content (Join-Path $root 'desktop\pubspec.yaml') | Where-Object { $_ -match '^version:' }
if ($versionLine -notmatch '^version:\s*([0-9]+\.[0-9]+\.[0-9]+)\+[0-9]+\s*$') { throw 'Invalid desktop package version.' }
$desktopVersion = $Matches[1]
if ($env:ISME_DESKTOP_SIGNER -and $env:ISME_DESKTOP_SIGNER -notmatch '^[0-9a-fA-F]{40}$') { throw 'Invalid desktop signer pin.' }
# Reuse the owner's existing ignored Android metadata configuration.
# Only app-distributable, read-only TMDB client credentials are supported.
# Do not use private/admin tokens: compiled client values are extractable.
# Never echo values or place them in tracked files or command-line arguments.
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
$defineFile = $null
$clientDefines = @()
Push-Location $root
try {
    # Only the normal run/build receives distributable client configuration.
    # Test/analyze runs use explicit mocks, not the real provider credential.
    if (!$Test -or $Build) {
        $credential = if ($env:TMDB_READ_TOKEN) { $env:TMDB_READ_TOKEN.Trim() } elseif ($env:TMDB_API_KEY) { $env:TMDB_API_KEY.Trim() } else { '' }
        if ($credential -and ($credential.Length -gt 2048 -or $credential -notmatch '^[A-Za-z0-9._~+/-]+=*$')) {
            throw 'Invalid build-managed TMDB client credential.'
        }
        if ($PublicBuild -and !$credential) { throw 'Public Windows builds require the app-managed TMDB read credential.' }
        $defineFile = Join-Path ([IO.Path]::GetTempPath()) ('isme-client-' + [Guid]::NewGuid().ToString('N') + '.json')
        $config = @{
            ISME_TMDB_CLIENT_CREDENTIAL = $credential
            ISME_LIVE_DIRECTORIES = [string]$env:ISME_LIVE_DIRECTORIES
        } | ConvertTo-Json -Compress
        [IO.File]::WriteAllText($defineFile,$config,(New-Object System.Text.UTF8Encoding($false)))
        $clientDefines = @("--dart-define-from-file=$defineFile")
    }
    & $dart tools/prepare_fonts.dart
    if ($LASTEXITCODE -ne 0) { throw 'Font preparation failed.' }
    # Every launch includes a validated torrent engine; never silently open browse-only mode.
    & (Join-Path $root 'desktop\prepare-engine.ps1') -BundleRuntime -Force:$Engine -ValidateOnly:$PreparedEngine
    $engineTarget = Join-Path $root 'desktop\native-engine\target'
    $env:ISME_DESKTOP_ENGINE = $engineTarget
    # Provision Ace only for interactive development launches, never on CI or
    # packaging jobs. Movie playback remains usable if portable preparation fails.
    if (!$Test -and !$Build) {
        try { & (Join-Path $root 'desktop\prepare-ace.ps1') }
        catch { Write-Warning "Live network dependency unavailable: $($_.Exception.Message)" }
    }
    . (Join-Path $root 'desktop\engine-tools.ps1')
    $go = Get-LiveEngineGo
    Push-Location (Join-Path $root 'desktop\live-engine')
    try {
        if ($Test -or $Build) {
            & $go test -mod=readonly ./...
            if ($LASTEXITCODE -ne 0) { throw 'Live engine tests failed.' }
        }
        New-Item -ItemType Directory -Force bin | Out-Null
        & $go build -mod=readonly -trimpath -o bin/isme-live-engine.exe .
        if ($LASTEXITCODE -ne 0) { throw 'Live engine build failed.' }
        $env:ISME_LIVE_ENGINE = (Resolve-Path bin/isme-live-engine.exe).Path
    } finally { Pop-Location }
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
            Invoke-Flutter build windows --release --no-pub @defines @clientDefines
            $release = Join-Path (Get-Location) 'build\windows\x64\runner\Release'
            $engineDir = Join-Path $release 'engine'
            New-Item -ItemType Directory -Force $engineDir | Out-Null
            Copy-Item 'native-engine\target\classes' $engineDir -Recurse -Force
            Copy-Item 'native-engine\target\dependency' $engineDir -Recurse -Force
            Copy-Item 'native-engine\target\native' $engineDir -Recurse -Force
            if (!(Test-Path 'native-engine\target\runtime\bin\java.exe')) { throw 'Prepared engine runtime missing.' }
            Copy-Item 'native-engine\target\runtime' $engineDir -Recurse -Force
            Copy-Item $env:ISME_LIVE_ENGINE (Join-Path $release 'isme-live-engine.exe') -Force
        } elseif (-not $Test) {
            Invoke-Flutter run -d windows --no-pub @clientDefines
        }
    } finally { Pop-Location }
} finally {
    if ($defineFile -and (Test-Path -LiteralPath $defineFile)) { Remove-Item -LiteralPath $defineFile -Force }
    Pop-Location
}
