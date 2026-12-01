# Standard developer launcher dependency. No redistribution or repackaging.
# The official installer presents its own license/optional component choices.
$ErrorActionPreference = 'Stop'
function Test-AceReady {
    try {
        $reply = Invoke-RestMethod -Uri 'http://127.0.0.1:6878/webui/api/service?method=get_version' -TimeoutSec 2 -MaximumRedirection 0
        return ($null -eq $reply.error -and $null -ne $reply.result.code -and $reply.result.platform -eq 'win32' -and [bool]$reply.result.version)
    } catch { return $false }
}
function Find-AceEngine {
    $entry = Get-ItemProperty -LiteralPath 'HKCU:\Software\ACEStream' -ErrorAction SilentlyContinue
    $roots = @()
    if ($entry -and $entry.InstallDir) { $roots += [string]$entry.InstallDir }
    if ($env:APPDATA) { $roots += (Join-Path $env:APPDATA 'ACEStream') }
    foreach ($root in $roots) {
        if ($root -notmatch '^[A-Za-z]:[\\/]') { continue }
        foreach ($relative in @('engine\ace_console.exe','ace_console.exe','engine\ace_engine.exe','ace_engine.exe')) {
            $path = Join-Path $root $relative
            if (Test-Path -LiteralPath $path -PathType Leaf) { return $path }
        }
    }
    return $null
}
if (Test-AceReady) { Write-Host 'Ace Stream engine ready.'; return }
$engine = Find-AceEngine
if (!$engine) {
    # Pin the official stable Windows artifact observed on the vendor's product page.
    $url = 'https://download.acestream.media/Ace_Stream_Media_3.2.8.exe'
    $expectedBytes = 184306184
    $cache = Join-Path $env:LOCALAPPDATA 'ismegg\dependencies\ace'
    $installer = Join-Path $cache 'Ace_Stream_Media_3.2.8.exe'
    $partial = Join-Path $cache ('Ace_Stream_Media_3.2.8.' + [Guid]::NewGuid().ToString('N') + '.exe')
    function Test-AceInstaller([string]$path) {
        if (!(Test-Path -LiteralPath $path -PathType Leaf)) { return $false }
        if ((Get-Item -LiteralPath $path).Length -ne $expectedBytes) { return $false }
        $signature = Get-AuthenticodeSignature -LiteralPath $path
        if ($signature.Status -ne 'Valid' -or !$signature.SignerCertificate) { return $false }
        $signer = $signature.SignerCertificate.GetNameInfo([System.Security.Cryptography.X509Certificates.X509NameType]::SimpleName,$false)
        return ($signer -replace '[,\s]','') -ieq 'InnovativeDigitalTechnologiesLLC'
    }
    Write-Host 'Ace Stream is required for live network search. Preparing the official Windows installer (~176 MiB).'
    Write-Host 'The vendor installer will ask you to review its terms and installation options.'
    New-Item -ItemType Directory -Force -Path $cache | Out-Null
    if (!(Test-AceInstaller $installer)) {
        try {
            # Never follow redirects to another download host or run a partial artifact.
            $previousProtocol = [Net.ServicePointManager]::SecurityProtocol
            $previousProgress = $ProgressPreference
            try {
                [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
                $ProgressPreference = 'SilentlyContinue'
                Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $partial -MaximumRedirection 0 -TimeoutSec 300
            } finally {
                [Net.ServicePointManager]::SecurityProtocol = $previousProtocol
                $ProgressPreference = $previousProgress
            }
            if (!(Test-AceInstaller $partial)) { throw 'Official installer size or Authenticode publisher verification failed.' }
            Move-Item -LiteralPath $partial -Destination $installer -Force
        } finally {
            if (Test-Path -LiteralPath $partial) { Remove-Item -LiteralPath $partial -Force }
        }
    }
    if (!(Test-AceInstaller $installer)) { throw 'Ace Stream installer verification failed.' }
    $process = Start-Process -FilePath $installer -PassThru
    # Wait for the installer itself, not the long-running engine it may launch.
    $process.WaitForExit()
    if ($process.ExitCode -ne 0) { throw "Ace Stream setup ended with exit code $($process.ExitCode)." }
    if (Test-AceReady) { Write-Host 'Ace Stream engine ready.'; return }
    $engine = Find-AceEngine
    if (!$engine) { throw 'The vendor installer did not install the engine.' }
}
# Do not start another engine when an existing process already owns the port.
$listener = Get-NetTCPConnection -LocalPort 6878 -State Listen -ErrorAction SilentlyContinue
if ($listener) { throw 'Port 6878 is occupied, but the Ace Stream API did not respond.' }
if ([IO.Path]::GetFileName($engine) -ieq 'ace_console.exe') {
    Start-Process -FilePath $engine -ArgumentList '--client-console' -WorkingDirectory (Split-Path -Parent $engine) -WindowStyle Hidden
} else {
    Start-Process -FilePath $engine -WorkingDirectory (Split-Path -Parent $engine)
}
$deadline = [DateTime]::UtcNow.AddSeconds(35)
do {
    if (Test-AceReady) { Write-Host 'Ace Stream engine ready.'; return }
    Start-Sleep -Milliseconds 500
} while ([DateTime]::UtcNow -lt $deadline)
throw 'Ace Stream started but its local API did not become ready.'
