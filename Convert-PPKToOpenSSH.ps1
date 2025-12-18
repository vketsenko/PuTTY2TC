# Convert PPK files to OpenSSH format (.pub and .pem)
# Based on https://github.com/scriptjunkie/puttykeys

param(
    [Parameter(Mandatory=$true)]
    [string]$PpkFile,
    [string]$OutputDir,
    [string]$Passphrase = ""
)

$ErrorActionPreference = "Stop"

function Read-BigEndianUInt32 {
    param([System.IO.BinaryReader]$reader)
    $bytes = $reader.ReadBytes(4)
    [Array]::Reverse($bytes)
    return [BitConverter]::ToUInt32($bytes, 0)
}

function Read-SshString {
    param([System.IO.BinaryReader]$reader)
    $len = Read-BigEndianUInt32 $reader
    return $reader.ReadBytes($len)
}

function Write-BigEndianUInt32 {
    param([int]$value)
    $bytes = [BitConverter]::GetBytes([uint32]$value)
    [Array]::Reverse($bytes)
    return $bytes
}

function Write-SshString {
    param([byte[]]$data)
    return (Write-BigEndianUInt32 $data.Length) + $data
}

function ConvertTo-Asn1Integer {
    param([byte[]]$bytes)
    # Add leading zero if high bit is set (to keep it positive)
    if ($bytes[0] -band 0x80) {
        $bytes = @([byte]0) + $bytes
    }
    # Tag 0x02 = INTEGER, then length encoding
    if ($bytes.Length -lt 128) {
        # Short form: length fits in 1 byte
        return @([byte]0x02, [byte]$bytes.Length) + $bytes
    } elseif ($bytes.Length -lt 256) {
        # Long form with 1 length byte: 0x81 LL
        return @([byte]0x02, [byte]0x81, [byte]$bytes.Length) + $bytes
    } else {
        # Long form with 2 length bytes: 0x82 HH LL
        return @([byte]0x02, [byte]0x82) + (Write-BigEndianUInt32 $bytes.Length)[-2..-1] + $bytes
    }
}

function ConvertTo-Asn1Sequence {
    param([byte[]]$content)
    # Tag 0x30 = SEQUENCE, then length encoding
    if ($content.Length -lt 128) {
        return @([byte]0x30, [byte]$content.Length) + $content
    } elseif ($content.Length -lt 256) {
        return @([byte]0x30, [byte]0x81, [byte]$content.Length) + $content
    } else {
        return @([byte]0x30, [byte]0x82) + (Write-BigEndianUInt32 $content.Length)[-2..-1] + $content
    }
}

function Convert-BytesToBigInt {
    param([byte[]]$bytes)
    # .NET BigInteger expects little-endian, PPK is big-endian
    $reversed = $bytes.Clone()
    [Array]::Reverse($reversed)
    # Add zero byte at end to ensure positive
    $reversed = $reversed + @([byte]0)
    return [System.Numerics.BigInteger]::new($reversed)
}

function Convert-BigIntToBytes {
    param([System.Numerics.BigInteger]$value)
    $bytes = $value.ToByteArray()
    # Remove trailing zeros and reverse to big-endian
    while ($bytes.Length -gt 1 -and $bytes[-1] -eq 0) {
        $bytes = $bytes[0..($bytes.Length-2)]
    }
    [Array]::Reverse($bytes)
    return $bytes
}

function Convert-PPKToOpenSSH {
    param(
        [string]$PpkContent,
        [string]$Passphrase = ""
    )

    $lines = $PpkContent -split "`n" | ForEach-Object { $_.Trim() }

    # Check format
    if (-not $lines[0].StartsWith("PuTTY-User-Key-File-")) {
        throw "Not a valid PPK file"
    }

    # Check PPK version - v3 uses Argon2 which we don't support
    if ($lines[0] -match "PuTTY-User-Key-File-3:") {
        throw "PPK v3 format not supported. PuTTY 0.75+ uses Argon2id key derivation which requires native libraries. Please re-export your key from PuTTY as PPK v2 format (Conversions -> Export SSH key -> select 'PuTTY key file version 2')"
    }

    $comment = ""
    $encryption = "none"
    $keyDerivation = ""
    $pubLines = @()
    $privLines = @()
    $mac = ""

    $i = 0
    while ($i -lt $lines.Count) {
        $line = $lines[$i]

        if ($line.StartsWith("Encryption:")) {
            $encryption = $line.Substring(11).Trim()
        }
        elseif ($line.StartsWith("Key-Derivation:")) {
            $keyDerivation = $line.Substring(15).Trim()
            if ($keyDerivation -like "Argon2*") {
                throw "Argon2 key derivation not supported. Please re-export your key from PuTTY as PPK v2 format (Conversions -> Export SSH key -> select 'PuTTY key file version 2')"
            }
        }
        elseif ($line.StartsWith("Comment:")) {
            $comment = $line.Substring(9).Trim()
        }
        elseif ($line.StartsWith("Public-Lines:")) {
            $count = [int]$line.Split(":")[1].Trim()
            for ($j = 1; $j -le $count; $j++) {
                $pubLines += $lines[$i + $j]
            }
            $i += $count
        }
        elseif ($line.StartsWith("Private-Lines:")) {
            $count = [int]$line.Split(":")[1].Trim()
            for ($j = 1; $j -le $count; $j++) {
                $privLines += $lines[$i + $j]
            }
            $i += $count
        }
        elseif ($line.StartsWith("Private-MAC:")) {
            $mac = $line.Substring(13).Trim()
        }
        $i++
    }

    $pubBin = [Convert]::FromBase64String($pubLines -join "")
    $privBin = [Convert]::FromBase64String($privLines -join "")

    # Check if key is encrypted but no passphrase provided
    if ($encryption -and $encryption -ne "none" -and -not $Passphrase) {
        throw "Key is encrypted. Provide -Passphrase parameter."
    }

    # Handle encrypted keys
    if ($encryption -and $encryption -ne "none" -and $Passphrase) {
        # Decrypt private key with AES-256-CBC
        $sha1 = [System.Security.Cryptography.SHA1]::Create()
        $aes = $null
        $decryptor = $null
        try {
            $key0 = $sha1.ComputeHash([byte[]]@(0,0,0,0) + [System.Text.Encoding]::UTF8.GetBytes($Passphrase))
            $key1 = $sha1.ComputeHash([byte[]]@(0,0,0,1) + [System.Text.Encoding]::UTF8.GetBytes($Passphrase))
            $aesKey = $key0 + $key1[0..11]  # 32 bytes

            $aes = [System.Security.Cryptography.Aes]::Create()
            $aes.Key = $aesKey
            $aes.IV = [byte[]]::new(16)  # Zero IV
            $aes.Mode = [System.Security.Cryptography.CipherMode]::CBC
            $aes.Padding = [System.Security.Cryptography.PaddingMode]::None

            $decryptor = $aes.CreateDecryptor()
            $privBin = $decryptor.TransformFinalBlock($privBin, 0, $privBin.Length)
        }
        finally {
            if ($decryptor) { $decryptor.Dispose() }
            if ($aes) { $aes.Dispose() }
            $sha1.Dispose()
        }
    }

    # Parse public key
    $pubStream = [System.IO.MemoryStream]::new($pubBin)
    $pubReader = [System.IO.BinaryReader]::new($pubStream)
    $privStream = [System.IO.MemoryStream]::new($privBin)
    $privReader = [System.IO.BinaryReader]::new($privStream)

    try {
        $keyTypeBytes = Read-SshString $pubReader
        $keyTypeStr = [System.Text.Encoding]::ASCII.GetString($keyTypeBytes)

        $result = @{
            PublicKey = ""
            PrivateKey = ""
            KeyType = $keyTypeStr
        }

        if ($keyTypeStr -eq "ssh-rsa") {
            # Public key components
            $pubExp = Read-SshString $pubReader
            $modulus = Read-SshString $pubReader

            # Private key components
            $privExp = Read-SshString $privReader
            $p = Read-SshString $privReader
            $q = Read-SshString $privReader
            $iqmp = Read-SshString $privReader

            # Calculate dP and dQ (exponent1 and exponent2)
            $dBigInt = Convert-BytesToBigInt $privExp
            $pBigInt = Convert-BytesToBigInt $p
            $qBigInt = Convert-BytesToBigInt $q

            $dP = [System.Numerics.BigInteger]::Remainder($dBigInt, $pBigInt - 1)
            $dQ = [System.Numerics.BigInteger]::Remainder($dBigInt, $qBigInt - 1)

            $dPBytes = Convert-BigIntToBytes $dP
            $dQBytes = Convert-BigIntToBytes $dQ

            # Build ASN.1 DER structure for RSA private key
            $version = @([byte]0x02, [byte]0x01, [byte]0x00)  # INTEGER 0

            $sequence = $version
            $sequence += ConvertTo-Asn1Integer $modulus
            $sequence += ConvertTo-Asn1Integer $pubExp
            $sequence += ConvertTo-Asn1Integer $privExp
            $sequence += ConvertTo-Asn1Integer $p
            $sequence += ConvertTo-Asn1Integer $q
            $sequence += ConvertTo-Asn1Integer $dPBytes
            $sequence += ConvertTo-Asn1Integer $dQBytes
            $sequence += ConvertTo-Asn1Integer $iqmp

            $der = ConvertTo-Asn1Sequence $sequence
            $b64 = [Convert]::ToBase64String($der)

            # Format with 64-char lines
            $pemLines = @("-----BEGIN RSA PRIVATE KEY-----")
            for ($i = 0; $i -lt $b64.Length; $i += 64) {
                $pemLines += $b64.Substring($i, [Math]::Min(64, $b64.Length - $i))
            }
            $pemLines += "-----END RSA PRIVATE KEY-----"

            $result.PrivateKey = $pemLines -join "`n"

            # Public key in OpenSSH format
            $pubB64 = [Convert]::ToBase64String($pubBin)
            $result.PublicKey = if ($comment) { "$keyTypeStr $pubB64 $comment" } else { "$keyTypeStr $pubB64" }
        }
        elseif ($keyTypeStr -eq "ssh-ed25519") {
            # Ed25519 uses new OpenSSH format
            # pubBin already contains the wire format (key type + public key value)
            $pubVal = Read-SshString $pubReader
            $privVal = Read-SshString $privReader

            $checkInt = [byte[]]@(1, 0, 0, 0)  # Random check integers (same value)
            $lastPart = $checkInt + $checkInt + $pubBin
            $lastPart += Write-SshString ($privVal + $pubVal)
            $lastPart += Write-SshString ([System.Text.Encoding]::UTF8.GetBytes($comment))

            # Padding
            $padLen = 8 - ($lastPart.Length % 8)
            if ($padLen -lt 8) {
                for ($i = 1; $i -le $padLen; $i++) {
                    $lastPart += [byte]$i
                }
            }

            $header = [System.Text.Encoding]::ASCII.GetBytes("openssh-key-v1") + [byte]0
            $header += Write-SshString ([System.Text.Encoding]::ASCII.GetBytes("none"))
            $header += Write-SshString ([System.Text.Encoding]::ASCII.GetBytes("none"))
            $header += Write-BigEndianUInt32 0  # No KDF options
            $header += Write-BigEndianUInt32 1  # Number of keys
            $header += Write-SshString $pubBin
            $header += Write-SshString $lastPart

            $b64 = [Convert]::ToBase64String($header)

            $pemLines = @("-----BEGIN OPENSSH PRIVATE KEY-----")
            for ($i = 0; $i -lt $b64.Length; $i += 70) {
                $pemLines += $b64.Substring($i, [Math]::Min(70, $b64.Length - $i))
            }
            $pemLines += "-----END OPENSSH PRIVATE KEY-----"

            $result.PrivateKey = $pemLines -join "`n"
            $pubB64 = [Convert]::ToBase64String($pubBin)
            $result.PublicKey = if ($comment) { "$keyTypeStr $pubB64 $comment" } else { "$keyTypeStr $pubB64" }
        }
        else {
            throw "Unsupported key type: $keyTypeStr"
        }

        return $result
    }
    finally {
        $privReader.Dispose()
        $pubReader.Dispose()
        $privStream.Dispose()
        $pubStream.Dispose()
    }
}

# Main
Add-Type -AssemblyName System.Numerics

if (-not (Test-Path $PpkFile)) {
    throw "PPK file not found: $PpkFile"
}

$ppkContent = Get-Content $PpkFile -Raw

if (-not $OutputDir) {
    $OutputDir = Split-Path $PpkFile -Parent
}

$baseName = [System.IO.Path]::GetFileNameWithoutExtension($PpkFile)
$pubFile = Join-Path $OutputDir "$baseName.pub"
$pemFile = Join-Path $OutputDir "$baseName.pem"

Write-Host "Converting: $PpkFile" -ForegroundColor Cyan

try {
    $keys = Convert-PPKToOpenSSH -PpkContent $ppkContent -Passphrase $Passphrase

    # Warn about Ed25519 compatibility
    if ($keys.KeyType -eq "ssh-ed25519") {
        Write-Host "  WARNING: Ed25519 key uses new OpenSSH format - may not work with TC SFTP plugin" -ForegroundColor Yellow
    }

    # Write public key (no trailing newline)
    $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
    [System.IO.File]::WriteAllText($pubFile, $keys.PublicKey, $utf8NoBom)
    Write-Host "  Created: $pubFile" -ForegroundColor Green

    # Write private key (with trailing newline)
    [System.IO.File]::WriteAllText($pemFile, $keys.PrivateKey + "`n", $utf8NoBom)
    Write-Host "  Created: $pemFile" -ForegroundColor Green
}
catch {
    throw "Failed to convert: $_"
}
