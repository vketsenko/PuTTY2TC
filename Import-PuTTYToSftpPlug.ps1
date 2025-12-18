# Import PuTTY sessions to Total Commander SFTP plugin (sftpplug.ini)
# - Loads SSH sessions from PuTTY registry
# - Adds new connections to sftpplug.ini
# - Skips existing connections (by name)
# - Converts key paths: .ppk -> .pub/.pem
# - Optionally converts PPK keys to OpenSSH format

param(
    [string]$SftpPlugIni,
    [switch]$ConvertKeys,
    [string]$Passphrase = "",
    [switch]$WhatIf,
    [switch]$Backup,
    [switch]$List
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

# Get key type from PPK file (without full conversion)
# Returns: "ssh-rsa", "ssh-ed25519", or $null if unknown/not found
function Get-PPKKeyType {
    param([string]$PpkPath)

    if (-not $PpkPath -or -not (Test-Path $PpkPath)) {
        return $null
    }

    try {
        $content = Get-Content $PpkPath -Raw
        if ($content -match "PuTTY-User-Key-File-\d+:\s*(\S+)") {
            return $matches[1]
        }
    }
    catch {
        return $null
    }
    return $null
}

# Define key conversion function (inline from Convert-PPKToOpenSSH.ps1)
# Returns: "converted", "skipped", or "failed"
function Convert-PPKFile {
    param(
        [string]$PpkPath,
        [string]$KeyPassphrase = ""
    )

    if (-not (Test-Path $PpkPath)) {
        return "failed"
    }

    $basePath = $PpkPath -replace '(?i)\.ppk$', ''
    $pubFile = "$basePath.pub"
    $pemFile = "$basePath.pem"

    # Skip if both files already exist
    if ((Test-Path $pubFile) -and (Test-Path $pemFile)) {
        return "skipped"
    }

    # Use the external script if available
    if (Test-Path $convertScript) {
        try {
            & $convertScript -PpkFile $PpkPath -OutputDir (Split-Path $PpkPath -Parent) -Passphrase $KeyPassphrase
            return "converted"
        }
        catch {
            # Return error message for display
            return "failed:$($_.Exception.Message)"
        }
    }

    return "failed:Converter script not found"
}

# Read existing connections from sftpplug.ini
function Get-ExistingConnections {
    param([string]$IniPath)

    $existing = @{}
    if ((Test-Path $IniPath) -and -not (Test-Path $IniPath -PathType Container)) {
        $content = Get-Content $IniPath -Raw -Encoding UTF8
        $sectionMatches = [regex]::Matches($content, '^\[([^\]]+)\]', 'Multiline')
        foreach ($match in $sectionMatches) {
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

    $basePath = $PpkPath -replace '(?i)\.ppk$', ''
    return @{
        Pub = "$basePath.pub"
        Pem = "$basePath.pem"
    }
}

# Format connection for ini file
function Format-Connection {
    param(
        $Session,
        [switch]$SkipKeyFiles
    )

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
    if ($keys.Pem -and -not $SkipKeyFiles) {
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

# List mode - just show PuTTY sessions and exit
if ($List) {
    Write-Host "=== PuTTY SSH Sessions ===" -ForegroundColor Cyan
    Write-Host ""

    $sessions = Get-PuTTYSessions
    if ($sessions.Count -eq 0) {
        Write-Host "No SSH sessions found in PuTTY" -ForegroundColor Yellow
    } else {
        foreach ($session in $sessions) {
            $portInfo = if ($session.Port -ne 22) { ":$($session.Port)" } else { "" }
            $userInfo = if ($session.User) { "$($session.User)@" } else { "" }
            $keyInfo = if ($session.KeyFile) { " [key: $($session.KeyFile)]" } else { "" }
            Write-Host "  $($session.Name)" -ForegroundColor Green -NoNewline
            Write-Host " -> $userInfo$($session.Host)$portInfo$keyInfo" -ForegroundColor Gray
        }
        Write-Host ""
        Write-Host "Total: $($sessions.Count) SSH sessions" -ForegroundColor Cyan
    }
    exit 0
}

$modeText = if ($WhatIf) { " (DRY RUN)" } else { "" }
Write-Host "=== PuTTY to SFTP Plugin Importer$modeText ===" -ForegroundColor Cyan
Write-Host ""

# Check if ini file exists, create with General section if not
if (-not (Test-Path $SftpPlugIni)) {
    if ($WhatIf) {
        Write-Host "Would create new sftpplug.ini..." -ForegroundColor Yellow
    } else {
        Write-Host "Creating new sftpplug.ini..." -ForegroundColor Yellow
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($SftpPlugIni, "[General]`r`nusepasswordmanager=1`r`n`r`n", $utf8NoBom)
    }
} elseif ($Backup) {
    # Backup existing ini file
    $timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
    $backupPath = $SftpPlugIni -replace '\.ini$', "_backup_$timestamp.ini"
    if ($WhatIf) {
        Write-Host "Would backup to: $backupPath" -ForegroundColor Yellow
    } else {
        Copy-Item -Path $SftpPlugIni -Destination $backupPath
        Write-Host "Backup created: $backupPath" -ForegroundColor Yellow
    }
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
$keysEd25519 = @()

foreach ($session in $sessions) {
    if ($existing.ContainsKey($session.Name)) {
        $skipped += $session.Name
        continue
    }

    # Check for Ed25519 keys (not supported by TC SFTP plugin)
    $skipKeyFiles = $false
    if ($session.KeyFile) {
        $keyType = Get-PPKKeyType -PpkPath $session.KeyFile
        if ($keyType -eq "ssh-ed25519") {
            $keysEd25519 += $session.KeyFile
            $skipKeyFiles = $true
            Write-Host "  WARNING: Ed25519 key not supported by SFTP plugin, skipping key files: $($session.KeyFile)" -ForegroundColor Yellow
        }
    }

    # Convert PPK keys if requested (and not Ed25519)
    if ($ConvertKeys -and $session.KeyFile -and -not $skipKeyFiles) {
        if ($WhatIf) {
            $keys = Convert-KeyPath -PpkPath $session.KeyFile
            if ((Test-Path $keys.Pub) -and (Test-Path $keys.Pem)) {
                $keysSkipped += $session.KeyFile
                Write-Host "  Key would be skipped (exists): $($session.KeyFile)" -ForegroundColor Yellow
            } elseif (Test-Path $session.KeyFile) {
                $keysConverted++
                Write-Host "  Key would be converted: $($session.KeyFile)" -ForegroundColor Gray
            } else {
                $keysFailed += $session.KeyFile
                Write-Host "  Key would fail (not found): $($session.KeyFile)" -ForegroundColor Red
            }
        } else {
            $result = Convert-PPKFile -PpkPath $session.KeyFile -KeyPassphrase $Passphrase
            if ($result -eq "converted") {
                $keysConverted++
                Write-Host "  Key converted: $($session.KeyFile)" -ForegroundColor Gray
            }
            elseif ($result -eq "skipped") {
                $keysSkipped += $session.KeyFile
                Write-Host "  Key skipped (exists): $($session.KeyFile)" -ForegroundColor Yellow
            }
            elseif ($result -like "failed:*") {
                $keysFailed += $session.KeyFile
                $errorMsg = $result.Substring(7)
                Write-Host "  Key failed: $($session.KeyFile) - $errorMsg" -ForegroundColor Red
            }
            else {
                $keysFailed += $session.KeyFile
                Write-Host "  Key failed: $($session.KeyFile)" -ForegroundColor Red
            }
        }
    }

    $connectionText = Format-Connection -Session $session -SkipKeyFiles:$skipKeyFiles
    if ($WhatIf) {
        $added++
        Write-Host "Would add: $($session.Name)" -ForegroundColor Green
    } else {
        # Use UTF8 without BOM to match the file creation encoding
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::AppendAllText($SftpPlugIni, $connectionText, $utf8NoBom)
        $added++
        Write-Host "Added: $($session.Name)" -ForegroundColor Green
    }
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

if ($keysEd25519.Count -gt 0) {
    Write-Host "Ed25519 keys skipped: $($keysEd25519.Count) (not supported by SFTP plugin)" -ForegroundColor Yellow
    Write-Host "  These sessions were added without key authentication - use password or convert to RSA keys" -ForegroundColor Gray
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
