param([switch]$BundleRuntime,[switch]$Force,[switch]$ValidateOnly)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$engine = Join-Path $root 'native-engine'
$target = Join-Path $engine 'target'
$stamp = Join-Path $target '.engine-fingerprint'
. (Join-Path $root 'engine-tools.ps1')

# Hash actual source contents (including uncommitted changes), not just Git HEAD.
$inputs = @((Get-Item -LiteralPath (Join-Path $engine 'pom.xml')),
    (Get-Item -LiteralPath $PSCommandPath),
    (Get-Item -LiteralPath (Join-Path $root 'engine-tools.ps1')))
$inputs += @(Get-ChildItem -LiteralPath (Join-Path $engine 'src') -Recurse -File)
$lines = @($inputs | Sort-Object FullName | ForEach-Object {
    $_.FullName.Substring($root.Length).Replace('\','/') + ':' + (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
})
$sha = [Security.Cryptography.SHA256]::Create()
try {
    $fingerprint = [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(($lines -join "`n")))).Replace('-','').ToLowerInvariant()
} finally { $sha.Dispose() }

function Test-EngineFiles {
    foreach ($file in @('classes\gg\isme\desktop\DesktopServer.class',
        'classes\gg\isme\desktop\AvailabilityCheck.class',
        'native\lib\x86_64\libtorrent4j.dll','runtime\bin\java.exe','runtime\lib\modules')) {
        if (!(Test-Path -LiteralPath (Join-Path $target $file) -PathType Leaf)) { return $false }
    }
    $dependencies = @(Get-ChildItem -LiteralPath (Join-Path $target 'dependency') -Filter '*.jar' -File -ErrorAction SilentlyContinue)
    return ($dependencies.Count -ge 3)
}

function Test-EngineHandshake {
    $cache = Join-Path ([IO.Path]::GetTempPath()) ('isme-session-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $cache | Out-Null
    $oldCache = $env:ISME_DESKTOP_CACHE
    $oldToken = $env:ISME_DESKTOP_TOKEN
    $env:ISME_DESKTOP_CACHE = $cache
    $env:ISME_DESKTOP_TOKEN = 'a' * 64
    try {
        $java = Join-Path $target 'runtime\bin\java.exe'
        $dll = Join-Path $target 'native\lib\x86_64\libtorrent4j.dll'
        $classpath = (Join-Path $target 'classes') + ';' + (Join-Path $target 'dependency\*')
        $output = '' | & $java "-Dlibtorrent4j.jni.path=$dll" -cp $classpath gg.isme.desktop.DesktopServer
        if ($LASTEXITCODE -ne 0) { return $false }
        foreach ($line in $output) {
            try {
                $value = $line | ConvertFrom-Json -ErrorAction Stop
                if ($value.protocol -eq 1 -and $value.port -gt 0 -and $value.port -le 65535) { return $true }
            } catch {}
        }
        return $false
    } finally {
        $env:ISME_DESKTOP_CACHE = $oldCache
        $env:ISME_DESKTOP_TOKEN = $oldToken
        Remove-Item -LiteralPath $cache -Recurse -Force -ErrorAction SilentlyContinue
    }
}

if (!$Force -and (Test-EngineFiles) -and (Test-Path -LiteralPath $stamp -PathType Leaf) -and
    ((Get-Content -LiteralPath $stamp -Raw).Trim() -eq $fingerprint)) {
    try {
        if (Test-EngineHandshake) {
            Write-Host "Engine ready (cached and validated): $target"
            return
        }
    } catch { Write-Warning 'Cached engine handshake failed.' }
}
if ($ValidateOnly) { throw 'Prepared native engine is missing, stale or failed its handshake.' }

Write-Host 'Preparing native torrent engine...'
$oldJava = $env:JAVA_HOME
$oldPath = $env:Path
try {
    $jdk = Get-EngineJdk
    $maven = Get-EngineMaven
    $env:JAVA_HOME = $jdk
    $env:Path = (Join-Path $jdk 'bin') + ';' + $oldPath
    # A failed or interrupted build must never leave a valid fingerprint.
    Remove-Item -LiteralPath $stamp -Force -ErrorAction SilentlyContinue
    & $maven -B -f (Join-Path $engine 'pom.xml') clean package
    if ($LASTEXITCODE -ne 0) { throw 'Native engine compilation or tests failed.' }
    $jlink = Join-Path $jdk 'bin\jlink.exe'
    $runtime = Join-Path $target 'runtime'
    & $jlink --add-modules java.se,jdk.httpserver,jdk.unsupported,jdk.crypto.ec,jdk.zipfs --output $runtime --strip-debug --no-header-files --no-man-pages
    if ($LASTEXITCODE -ne 0) { throw 'Java runtime packaging failed.' }
    if (!(Test-EngineFiles) -or !(Test-EngineHandshake)) { throw 'Bundled engine validation failed.' }
    Set-Content -LiteralPath $stamp -Value $fingerprint -Encoding ASCII
    Write-Host "Engine ready: $target"
} finally {
    $env:JAVA_HOME = $oldJava
    $env:Path = $oldPath
}
