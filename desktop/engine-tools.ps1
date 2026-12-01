# Private, portable build tools. No administrator rights or system PATH changes.
$script:ToolRoot = Join-Path $PSScriptRoot '.engine-tools'

function Get-PortableTool {
    param([string]$Name,[string]$Uri,[string]$Algorithm,[string]$Hash,[string]$Folder,[string]$Executable)
    $destination = Join-Path $script:ToolRoot $Name
    $binary = Join-Path $destination $Executable
    $marker = Join-Path $destination '.archive-hash'
    if ((Test-Path -LiteralPath $binary -PathType Leaf) -and
        (Test-Path -LiteralPath $marker -PathType Leaf) -and
        ((Get-Content -LiteralPath $marker -Raw).Trim() -eq $Hash)) { return $destination }

    New-Item -ItemType Directory -Path $script:ToolRoot -Force | Out-Null
    $stage = Join-Path $script:ToolRoot ('.stage-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $stage | Out-Null
    $archive = Join-Path $stage 'tool.zip'
    $unpacked = Join-Path $stage 'unpacked'
    $oldProgress = $ProgressPreference
    try {
        $ProgressPreference = 'SilentlyContinue'
        Write-Host "Downloading $Name (first setup only)..."
        # Windows PowerShell 5.1 may otherwise negotiate obsolete TLS.
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -UseBasicParsing -Uri $Uri -OutFile $archive -TimeoutSec 300
        if ((Get-FileHash -LiteralPath $archive -Algorithm $Algorithm).Hash.ToLowerInvariant() -ne $Hash.ToLowerInvariant()) {
            throw "Checksum mismatch for $Name. Download rejected."
        }
        Expand-Archive -LiteralPath $archive -DestinationPath $unpacked
        $candidate = Join-Path $unpacked $Folder
        if (!(Test-Path -LiteralPath (Join-Path $candidate $Executable) -PathType Leaf)) {
            throw "Invalid archive layout for $Name."
        }
        Set-Content -LiteralPath (Join-Path $candidate '.archive-hash') -Value $Hash -Encoding ASCII
        if (Test-Path -LiteralPath $destination) { Remove-Item -LiteralPath $destination -Recurse -Force }
        Move-Item -LiteralPath $candidate -Destination $destination
        return $destination
    } finally {
        $ProgressPreference = $oldProgress
        Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Test-Jdk21([string]$HomePath) {
    if ([string]::IsNullOrWhiteSpace($HomePath)) { return $false }
    $release = Join-Path $HomePath 'release'
    return ((Test-Path -LiteralPath (Join-Path $HomePath 'bin\java.exe') -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $HomePath 'bin\jlink.exe') -PathType Leaf) -and
        (Test-Path -LiteralPath $release -PathType Leaf) -and
        ((Get-Content -LiteralPath $release -Raw) -match '(?m)^JAVA_VERSION="21(?:[."]|$)') -and
        ((Get-Content -LiteralPath $release -Raw) -match '(?m)^OS_ARCH="(?:amd64|x86_64)"'))
}

function Get-EngineJdk {
    if (Test-Jdk21 $env:JAVA_HOME) { return $env:JAVA_HOME }
    $java = Get-Command java.exe -ErrorAction SilentlyContinue
    if ($java) {
        $candidate = Split-Path -Parent (Split-Path -Parent $java.Source)
        if (Test-Jdk21 $candidate) { return $candidate }
    }
    return Get-PortableTool -Name 'temurin-21.0.9+10-x64' -Uri 'https://github.com/adoptium/temurin21-binaries/releases/download/jdk-21.0.9%2B10/OpenJDK21U-jdk_x64_windows_hotspot_21.0.9_10.zip' -Algorithm SHA256 -Hash '1c67df516e9795c0b09f5714bfe151da2e3cc988082042f5bbb60d75e4e63fb5' -Folder 'jdk-21.0.9+10' -Executable 'bin\jlink.exe'
}

function Get-EngineMaven {
    $existing = Get-Command mvn.cmd -ErrorAction SilentlyContinue
    if ($existing) { return $existing.Source }
    $homePath = Get-PortableTool -Name 'maven-3.9.11' -Uri 'https://repo.maven.apache.org/maven2/org/apache/maven/apache-maven/3.9.11/apache-maven-3.9.11-bin.zip' -Algorithm SHA512 -Hash '03e2d65d4483a3396980629f260e25cac0d8b6f7f2791e4dc20bc83f9514db8d0f05b0479e699a5f34679250c49c8e52e961262ded468a20de0be254d8207076' -Folder 'apache-maven-3.9.11' -Executable 'bin\mvn.cmd'
    return Join-Path $homePath 'bin\mvn.cmd'
}

function Get-LiveEngineGo {
    $existing = Get-Command go.exe -ErrorAction SilentlyContinue
    if ($existing) {
        $version = & $existing.Source version
        if ($LASTEXITCODE -eq 0 -and $version -match '^go version go1\.(\d+)\.\d+ windows/amd64$' -and [int]$Matches[1] -ge 24) {
            return $existing.Source
        }
    }
    $homePath = Get-PortableTool -Name 'go-1.26.5-windows-amd64' -Uri 'https://go.dev/dl/go1.26.5.windows-amd64.zip' -Algorithm SHA256 -Hash '97e6b2a833b6d89f9ff17d25419ac0a7e3b482a044e9ab18cdef834bd834fd38' -Folder 'go' -Executable 'bin\go.exe'
    return Join-Path $homePath 'bin\go.exe'
}
