# Local development only. No vendor installer is executed or redistributed.
# Download pinned, unchanged vendor archives; extract a private engine runtime.
$ErrorActionPreference = 'Stop'
$cache = Join-Path $env:LOCALAPPDATA 'ismegg\dependencies\ace'
$runtime = Join-Path $cache 'portable-3.2.8'
$engine = Join-Path $runtime 'engine'
$aceHash = '8171aff1be7bb0b8b3eab7627ee41b45928893a581315fe3c08254fe5e8a57f0'
$marker = Join-Path $runtime '.archive-hash'

function Test-PortableAce([string]$homePath) {
    foreach ($file in @('ace_console.exe','python38.dll','vcruntime140.dll','engine_version.json','acestream.conf','lib','python-libs','data','webui')) {
        if (!(Test-Path -LiteralPath (Join-Path $homePath $file))) { return $false }
    }
    return $true
}

# Avoid requiring a new download if the same official engine is already running.
try {
    $reply = Invoke-RestMethod -Uri 'http://127.0.0.1:6878/webui/api/service?method=get_version' -TimeoutSec 2 -MaximumRedirection 0
    if ($null -eq $reply.error -and $null -ne $reply.result.code -and $reply.result.platform -eq 'win32' -and [bool]$reply.result.version) {
        Write-Host 'Existing Ace Stream engine ready.'
        return
    }
} catch {}
if ((Test-PortableAce $engine) -and (Test-Path -LiteralPath $marker -PathType Leaf) -and
    ((Get-Content -LiteralPath $marker -Raw).Trim() -eq $aceHash)) {
    $env:ISME_ACE_ENGINE_ROOT = $engine
    Write-Host 'Portable Ace Stream engine ready for on-demand startup.'
    return
}

# Reuse an official installation if one exists rather than downloading another copy.
$entry = Get-ItemProperty -LiteralPath 'HKCU:\Software\ACEStream' -ErrorAction SilentlyContinue
$roots = @()
if ($entry -and $entry.InstallDir) { $roots += [string]$entry.InstallDir }
if ($env:APPDATA) { $roots += (Join-Path $env:APPDATA 'ACEStream') }
foreach ($rootPath in $roots) {
    foreach ($relative in @('engine\ace_console.exe','ace_console.exe','engine\ace_engine.exe','ace_engine.exe')) {
        if (Test-Path -LiteralPath (Join-Path $rootPath $relative) -PathType Leaf) {
            Write-Host 'Using existing Ace Stream installation.'
            return
        }
    }
}

Write-Host 'Live network search uses the Ace Stream engine and peer-to-peer network.'
Write-Host 'Review the vendor terms: https://www.acestream.org/about/user-agreement'
Write-Host 'For permitted content only. The runtime is downloaded and extracted locally, not installed system-wide.'
$answer = Read-Host 'Accept the vendor terms and prepare the private runtime? [y/N]'
if ($answer -notmatch '^(y|yes)$') { Write-Host 'Ace Stream setup skipped.'; return }

function Get-PinnedArchive([string]$uri,[string]$path,[string]$sha) {
    if ((Test-Path -LiteralPath $path -PathType Leaf) -and
        ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash -ieq $sha)) { return }
    $partial = "$path.$([Guid]::NewGuid().ToString('N')).part"
    $oldProgress = $ProgressPreference
    $oldProtocol = [Net.ServicePointManager]::SecurityProtocol
    try {
        $ProgressPreference = 'SilentlyContinue'
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -UseBasicParsing -Uri $uri -OutFile $partial -TimeoutSec 300
        if ((Get-FileHash -LiteralPath $partial -Algorithm SHA256).Hash -ine $sha) {
            throw "Checksum mismatch for $uri. Download rejected."
        }
        Move-Item -LiteralPath $partial -Destination $path -Force
    } finally {
        $ProgressPreference = $oldProgress
        [Net.ServicePointManager]::SecurityProtocol = $oldProtocol
        if (Test-Path -LiteralPath $partial) { Remove-Item -LiteralPath $partial -Force }
    }
}

New-Item -ItemType Directory -Force -Path $cache | Out-Null
$stage = Join-Path $cache ('.stage-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $stage | Out-Null
try {
    $archive = Join-Path $cache 'Ace_Stream_Media_3.2.8.exe'
    Write-Host 'Preparing official Ace Stream 3.2.8 archive (~176 MiB)...'
    Get-PinnedArchive 'https://download.acestream.media/Ace_Stream_Media_3.2.8.exe' $archive $aceHash
    if ((Get-Item -LiteralPath $archive).Length -ne 184306184) { throw 'Unexpected Ace Stream package length.' }
    $signature = Get-AuthenticodeSignature -LiteralPath $archive
    if ($signature.Status -ne 'Valid' -or !$signature.SignerCertificate) { throw 'Ace Stream signature validation failed.' }
    $signer = $signature.SignerCertificate.GetNameInfo([System.Security.Cryptography.X509Certificates.X509NameType]::SimpleName,$false)
    if (($signer -replace '[,\s]','') -ine 'InnovativeDigitalTechnologiesLLC') { throw 'Unexpected Ace Stream publisher.' }

    # Bootstrap full 7-Zip without installing it. Release hashes are from
    # github.com/ip7z/7zip/releases/tag/26.06. 7zr can unpack its own 7z SFX.
    $bootstrap = Join-Path $cache '7zr-26.06.exe'
    $zipArchive = Join-Path $cache '7z2606-x64.exe'
    Get-PinnedArchive 'https://github.com/ip7z/7zip/releases/download/26.06/7zr.exe' $bootstrap 'e80db2dad715a6c5adabe292d31ed54e11f4e9b99ca349827b50573b175891bc'
    Get-PinnedArchive 'https://github.com/ip7z/7zip/releases/download/26.06/7z2606-x64.exe' $zipArchive '9b697f65ecc2d9b0152f5ee96d72dde522a7827690349d9307935dacf40f42ec'
    $tools = Join-Path $stage 'tools'
    & $bootstrap x -y "-o$tools" $zipArchive '7z.exe' '7z.dll' | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Portable archive tool preparation failed.' }
    $sevenZip = Join-Path $tools '7z.exe'
    if (!(Test-Path -LiteralPath $sevenZip -PathType Leaf) -or !(Test-Path -LiteralPath (Join-Path $tools '7z.dll') -PathType Leaf)) { throw 'Archive tool incomplete.' }
    $unpacked = Join-Path $stage 'unpacked'
    & $sevenZip x -y "-o$unpacked" $archive '$2/engine/*' '$2/License.txt' | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Ace Stream archive extraction failed.' }
    $candidate = Join-Path $unpacked '$2'
    $candidateEngine = Join-Path $candidate 'engine'
    if (!(Test-PortableAce $candidateEngine)) { throw 'Extracted engine is incomplete.' }
    $version = Get-Content -LiteralPath (Join-Path $candidateEngine 'engine_version.json') -Raw | ConvertFrom-Json
    if ($version.version_name -ne '3.2.8') { throw 'Unexpected extracted engine version.' }
    # The official package enables remote node monitoring in its default config.
    # Disable that option in this private local copy; never enable bind-all.
    $config = Join-Path $candidateEngine 'acestream.conf'
    $lines = @(Get-Content -LiteralPath $config | Where-Object { $_ -notmatch '^\s*--(?:service-remote-access|bind-all)(?:\s|$)' })
    Set-Content -LiteralPath $config -Value $lines -Encoding ASCII
    Set-Content -LiteralPath (Join-Path $candidate '.archive-hash') -Value $aceHash -Encoding ASCII
    if (Test-Path -LiteralPath $runtime) { throw 'Incomplete existing portable cache. Close isme.gg and remove only the portable-3.2.8 directory before retrying.' }
    Move-Item -LiteralPath $candidate -Destination $runtime
    $env:ISME_ACE_ENGINE_ROOT = $engine
    Write-Host 'Portable Ace Stream engine prepared. It will start when live network search is used.'
} finally {
    Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
}
