# PuTTY2TC

Import PuTTY SSH sessions to Total Commander's SFTP plugin (sftpplug.ini).

## Features

- Import PuTTY sessions from Windows registry to Total Commander SFTP plugin
- Convert PPK keys to OpenSSH format (.pub and .pem)
- Skip existing connections and keys (no overwrites)
- Pure PowerShell - no external dependencies

## Requirements

- Windows with PowerShell 5.1+
- PuTTY sessions stored in registry (`HKCU:\Software\SimonTatham\PuTTY\Sessions`)
- Total Commander with SFTP plugin (Ghisler's SFTP 3.x)

## Usage

### Import PuTTY Sessions

```cmd
Import-PuTTYToSftpPlug.cmd [path] [-ConvertKeys] [-Passphrase "pass"] [-WhatIf] [-Backup] [-List]
```

**Parameters:**
- `path` - Path to sftpplug.ini or directory containing it (optional, defaults to current directory)
- `-ConvertKeys` - Also convert PPK files to .pub/.pem format (optional)
- `-Passphrase "pass"` - Passphrase for encrypted PPK files (optional)
- `-WhatIf` - Preview changes without modifying files (optional)
- `-Backup` - Backup existing sftpplug.ini before modifying (optional)
- `-List` - List PuTTY sessions without importing (optional)

**Examples:**

```cmd
# Import to current directory
Import-PuTTYToSftpPlug.cmd

# Import to specific directory
Import-PuTTYToSftpPlug.cmd "C:\TC"

# Import and convert all PPK keys
Import-PuTTYToSftpPlug.cmd "C:\TC" -ConvertKeys

# Import to current directory and convert all PPK keys
Import-PuTTYToSftpPlug.cmd -ConvertKeys

# Preview what would be imported (dry run)
Import-PuTTYToSftpPlug.cmd "C:\TC" -WhatIf

# Preview import with key conversion
Import-PuTTYToSftpPlug.cmd "C:\TC" -ConvertKeys -WhatIf

# Backup before importing
Import-PuTTYToSftpPlug.cmd "C:\TC" -ConvertKeys -Backup

# Convert encrypted PPK keys with passphrase
Import-PuTTYToSftpPlug.cmd "C:\TC" -ConvertKeys -Passphrase "mypassword"

# List all PuTTY sessions (no import)
Import-PuTTYToSftpPlug.cmd -List
```

**PowerShell:**

```powershell
.\Import-PuTTYToSftpPlug.ps1 -SftpPlugIni "C:\TC\sftpplug.ini" -ConvertKeys -Backup
.\Import-PuTTYToSftpPlug.ps1 -SftpPlugIni "C:\TC\sftpplug.ini" -ConvertKeys -Passphrase "mypassword"
.\Import-PuTTYToSftpPlug.ps1 -List
```

### Convert PPK Keys Only

```cmd
Convert-PPKToOpenSSH.cmd <ppk_file> [output_dir] [-Passphrase "pass"]
```

**Parameters:**
- `ppk_file` - Path to .ppk file to convert (required)
- `output_dir` - Directory for .pub/.pem files (optional, defaults to ppk_file directory)
- `-Passphrase "pass"` - Passphrase for encrypted PPK files (optional)

**Examples:**

```cmd
# Convert key to same directory
Convert-PPKToOpenSSH.cmd "C:\Work\Keys\mykey.ppk"

# Convert key to specific directory
Convert-PPKToOpenSSH.cmd "C:\Work\Keys\mykey.ppk" "C:\Output"

# Convert encrypted key with passphrase
Convert-PPKToOpenSSH.cmd "C:\Work\Keys\mykey.ppk" -Passphrase "mypassword"
```

**PowerShell:**

```powershell
.\Convert-PPKToOpenSSH.ps1 -PpkFile "C:\Work\Keys\mykey.ppk" -OutputDir "C:\Output"
.\Convert-PPKToOpenSSH.ps1 -PpkFile "C:\Work\Keys\mykey.ppk" -Passphrase "mypassword"
```

## Output Format

The import script creates sftpplug.ini entries like:

```ini
[MyServer]
server=example.com:22
user=myuser
pubkeyfile=C:\Work\Keys\mykey.pub
privkeyfile=C:\Work\Keys\mykey.pem
codepage=0
proxynr=1
unixlinebreaks=1
filemod=664
scpfordata=1
largefilesupport=1
```

**Default settings applied to all imported connections:**
- `codepage=0` - Auto-detect character encoding
- `proxynr=1` - No proxy (direct connection)
- `unixlinebreaks=1` - Use Unix line endings (LF)
- `filemod=664` - Default file permissions (rw-rw-r--)
- `scpfordata=1` - Use SCP protocol for file transfers
- `largefilesupport=1` - Enable large file support (>2GB)

To change these defaults, edit the connections in sftpplug.ini after import.

## Key Conversion

The SFTP plugin requires keys in **old PEM format** (`-----BEGIN RSA PRIVATE KEY-----`), not the newer OpenSSH format.

The converter:
1. Reads PPK file (PuTTY's native format)
2. Extracts RSA key components
3. Generates `.pub` file (OpenSSH public key format)
4. Generates `.pem` file (old RSA PEM format)

Supported key types:
- **RSA** - Converted to old PEM format (supported by SFTP plugin)
- **Ed25519** - Converted to new OpenSSH format (may not work with SFTP plugin)

## Notes

- Existing connections in sftpplug.ini are not overwritten
- Existing .pub/.pem files are not overwritten
- Password-protected PPK files are supported (use `-Passphrase "pass"` parameter) - **PPK v2 only**
- PPK v3 format (PuTTY 0.75+, Argon2id) is not supported - re-export as PPK v2 from PuTTY
- Converted .pem files are **unencrypted** (required for the SFTP plugin to work without prompting)
- The plugin may not support servers using post-quantum cryptography (e.g., `sntrup761x25519-sha512@openssh.com`)

## Credits

PPK to OpenSSH conversion based on [puttykeys](https://github.com/scriptjunkie/puttykeys) by scriptjunkie.

## License

MIT License - see [LICENSE](LICENSE)
