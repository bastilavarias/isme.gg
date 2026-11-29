param([switch]$BundleRuntime)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$engine = Join-Path $root 'native-engine'
$target = Join-Path $engine 'target'
$maven = (Get-Command mvn -ErrorAction Stop).Source
& $maven -B -f (Join-Path $engine 'pom.xml') clean package
if ($LASTEXITCODE -ne 0) { throw 'Native engine compilation or tests failed.' }
$dll = Join-Path $target 'native\lib\x86_64\libtorrent4j.dll'
if (!(Test-Path $dll)) { throw 'Windows x64 native library missing.' }
if ($BundleRuntime) {
    $jlink = if ($env:JAVA_HOME) { Join-Path $env:JAVA_HOME 'bin\jlink.exe' } else { (Get-Command jlink -ErrorAction Stop).Source }
    $runtime = Join-Path $target 'runtime'
    & $jlink --add-modules java.se,jdk.httpserver,jdk.unsupported,jdk.crypto.ec,jdk.zipfs --output $runtime --strip-debug --no-header-files --no-man-pages
    if ($LASTEXITCODE -ne 0) { throw 'Java runtime packaging failed.' }
    # Validate that the bundled JVM can load the exact native DLL and complete the handshake.
    $cache = Join-Path ([System.IO.Path]::GetTempPath()) ('isme-session-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $cache | Out-Null
    $env:ISME_DESKTOP_CACHE = $cache
    $env:ISME_DESKTOP_TOKEN = 'a' * 64
    try {
        $java = Join-Path $runtime 'bin\java.exe'
        $classpath = (Join-Path $target 'classes') + ';' + (Join-Path $target 'dependency\*')
        $output = '' | & $java "-Dlibtorrent4j.jni.path=$dll" -cp $classpath gg.isme.desktop.DesktopServer
        if ($LASTEXITCODE -ne 0 -or -not ($output -match '"protocol":1')) { throw 'Bundled engine handshake failed.' }
    } finally {
        Remove-Item Env:ISME_DESKTOP_CACHE -ErrorAction SilentlyContinue
        Remove-Item Env:ISME_DESKTOP_TOKEN -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $cache -Recurse -Force -ErrorAction SilentlyContinue
    }
}
Write-Host "Engine ready: $target"
