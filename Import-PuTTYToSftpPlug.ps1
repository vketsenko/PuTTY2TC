# Import PuTTY sessions to Total Commander SFTP plugin (sftpplug.ini)
# - Loads SSH sessions from PuTTY registry
# - Adds new connections to sftpplug.ini
# - Skips existing connections (by name)
# - Converts key paths: .ppk -> .pub/.pem
# - Optionally converts PPK keys to OpenSSH format

param(
    [string]$SftpPlugIni,
    [switch]$ConvertKeys
)

$ErrorActionPreference = "Stop"

# Default to current directory if not provided or empty
if (-not $SftpPlugIni) {
    $SftpPlugIni = Join-Path (Get-Location) "sftpplug.ini"
}
else {
    # Trim trailing slashes and quotes to avoid path issues (\"  at end becomes escaped quote)
    $SftpPlugIni = $SftpPlugIni.Trim().TrimEnd('\', '/', '"')
    # If path is a directory, append sftpplug.ini
    if (Test-Path $SftpPlugIni -PathType Container) {
        $SftpPlugIni = Join-Path $SftpPlugIni "sftpplug.ini"
    }
}

Write-Host "Using ini file: $SftpPlugIni" -ForegroundColor Gray

Add-Type -AssemblyName System.Web
Add-Type -AssemblyName System.Numerics

# Import PPK conversion functions from Convert-PPKToOpenSSH.ps1
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$convertScript = Join-Path $scriptDir "Convert-PPKToOpenSSH.ps1"

# Define key conversion function (inline from Convert-PPKToOpenSSH.ps1)
# Returns: "converted", "skipped", or "failed"
function Convert-PPKFile {
    param(
        [string]$PpkPath
    )

    if (-not (Test-Path $PpkPath)) {
        return "failed"
    }

    $basePath = $PpkPath -replace '\.ppk$', ''
    $pubFile = "$basePath.pub"
    $pemFile = "$basePath.pem"

    # Skip if both files already exist
    if ((Test-Path $pubFile) -and (Test-Path $pemFile)) {
        return "skipped"
    }

    # Use the external script if available
    if (Test-Path $convertScript) {
        try {
            & $convertScript -PpkFile $PpkPath -OutputDir (Split-Path $PpkPath -Parent) 2>$null
            return "converted"
        }
        catch {
            return "failed"
        }
    }

    return "failed"
}

# Read existing connections from sftpplug.ini
function Get-ExistingConnections {
    param([string]$IniPath)

    $existing = @{}
    if ((Test-Path $IniPath) -and -not (Test-Path $IniPath -PathType Container)) {
        $content = Get-Content $IniPath -Raw
        $matches = [regex]::Matches($content, '^\[([^\]]+)\]', 'Multiline')
        foreach ($match in $matches) {
            $name = $match.Groups[1].Value
            if ($name -ne "General") {
                $existing[$name] = $true
            }
        }
    }
    return $existing
}

# Get PuTTY sessions from registry
function Get-PuTTYSessions {
    $sessions = @()
    $puttyRegPath = "HKCU:\Software\SimonTatham\PuTTY\Sessions"

    if (-not (Test-Path $puttyRegPath)) {
        Write-Host "PuTTY sessions not found in registry" -ForegroundColor Red
        return $sessions
    }

    $sessionKeys = Get-ChildItem -Path $puttyRegPath -ErrorAction SilentlyContinue

    foreach ($sessionKey in $sessionKeys) {
        $props = Get-ItemProperty -Path $sessionKey.PSPath
        $sessionName = [System.Web.HttpUtility]::UrlDecode($sessionKey.PSChildName)

        # Skip non-SSH sessions
        if ($props.Protocol -ne "ssh") {
            continue
        }

        # Skip if no hostname
        if (-not $props.HostName) {
            continue
        }

        $session = @{
            Name = $sessionName
            Host = $props.HostName
            Port = if ($props.PortNumber) { $props.PortNumber } else { 22 }
            User = $props.UserName
            KeyFile = $props.PublicKeyFile
        }

        $sessions += $session
    }

    return $sessions
}

# Convert PPK path to pub/pem paths
function Convert-KeyPath {
    param([string]$PpkPath)

    if (-not $PpkPath) {
        return @{ Pub = ""; Pem = "" }
    }

    $basePath = $PpkPath -replace '\.ppk$', ''
    return @{
        Pub = "$basePath.pub"
        Pem = "$basePath.pem"
    }
}

# Format connection for ini file
function Format-Connection {
    param($Session)

    $keys = Convert-KeyPath -PpkPath $Session.KeyFile

    # Combine host and port in server field
    $serverValue = if ($Session.Port -and $Session.Port -ne 22) {
        "$($Session.Host):$($Session.Port)"
    } else {
        $Session.Host
    }

    $lines = @()
    $lines += "[$($Session.Name)]"
    $lines += "server=$serverValue"
    if ($Session.User) {
        $lines += "user=$($Session.User)"
    }
    if ($keys.Pem) {
        $lines += "pubkeyfile=$($keys.Pub)"
        $lines += "privkeyfile=$($keys.Pem)"
    }
    $lines += "codepage=0"
    $lines += "proxynr=1"
    $lines += "unixlinebreaks=1"
    $lines += "filemod=664"
    $lines += "scpfordata=1"
    $lines += "largefilesupport=1"
    $lines += ""

    return $lines -join "`r`n"
}

# Main script
Write-Host "=== PuTTY to SFTP Plugin Importer ===" -ForegroundColor Cyan
Write-Host ""

# Check if ini file exists, create with General section if not
if (-not (Test-Path $SftpPlugIni)) {
    Write-Host "Creating new sftpplug.ini..." -ForegroundColor Yellow
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($SftpPlugIni, "[General]`r`nusepasswordmanager=1`r`n`r`n", $utf8NoBom)
}

# Get existing connections
$existing = Get-ExistingConnections -IniPath $SftpPlugIni
Write-Host "Found $($existing.Count) existing connections in sftpplug.ini" -ForegroundColor Gray

# Get PuTTY sessions
$sessions = Get-PuTTYSessions
Write-Host "Found $($sessions.Count) SSH sessions in PuTTY" -ForegroundColor Gray
Write-Host ""

# Process sessions
$added = 0
$skipped = @()
$keysConverted = 0
$keysSkipped = @()
$keysFailed = @()

foreach ($session in $sessions) {
    if ($existing.ContainsKey($session.Name)) {
        $skipped += $session.Name
        continue
    }

    # Convert PPK keys if requested
    if ($ConvertKeys -and $session.KeyFile) {
        $result = Convert-PPKFile -PpkPath $session.KeyFile
        switch ($result) {
            "converted" {
                $keysConverted++
                Write-Host "  Key converted: $($session.KeyFile)" -ForegroundColor Gray
            }
            "skipped" {
                $keysSkipped += $session.KeyFile
                Write-Host "  Key skipped (exists): $($session.KeyFile)" -ForegroundColor Yellow
            }
            "failed" {
                $keysFailed += $session.KeyFile
                Write-Host "  Key failed: $($session.KeyFile)" -ForegroundColor Red
            }
        }
    }

    $connectionText = Format-Connection -Session $session
    Add-Content -Path $SftpPlugIni -Value $connectionText -NoNewline
    $added++
    Write-Host "Added: $($session.Name)" -ForegroundColor Green
}

Write-Host ""
Write-Host "=== Summary ===" -ForegroundColor Cyan
Write-Host "Added: $added connections" -ForegroundColor Green

if ($ConvertKeys) {
    Write-Host "Keys converted: $keysConverted" -ForegroundColor Green
    if ($keysSkipped.Count -gt 0) {
        Write-Host "Keys skipped: $($keysSkipped.Count) (already exist)" -ForegroundColor Yellow
    }
    if ($keysFailed.Count -gt 0) {
        Write-Host "Keys failed: $($keysFailed.Count)" -ForegroundColor Red
        foreach ($key in $keysFailed) {
            Write-Host "  - $key" -ForegroundColor Red
        }
    }
}

if ($skipped.Count -gt 0) {
    Write-Host "Skipped: $($skipped.Count) connections (already exist):" -ForegroundColor Yellow
    foreach ($name in $skipped) {
        Write-Host "  - $name" -ForegroundColor Yellow
    }
    Write-Host ""
    Write-Host "To update a skipped connection: delete it from sftpplug.ini and run this script again" -ForegroundColor Gray
}

if (-not $ConvertKeys) {
    Write-Host ""
    Write-Host "NOTE: For key authentication, make sure you have .pub and .pem files" -ForegroundColor Cyan
    Write-Host "Use -ConvertKeys parameter to auto-convert PPK files, or run Convert-PPKToOpenSSH.ps1 manually" -ForegroundColor Cyan
}
