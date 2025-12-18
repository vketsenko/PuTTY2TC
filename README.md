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
Import-PuTTYToSftpPlug.cmd [path] [-ConvertKeys] [-WhatIf] [-Backup] [-List]
```

**Parameters:**
- `path` - Path to sftpplug.ini or directory containing it (optional, defaults to current directory)
- `-ConvertKeys` - Also convert PPK files to .pub/.pem format (optional)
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

# List all PuTTY sessions (no import)
Import-PuTTYToSftpPlug.cmd -List
```

**PowerShell:**

```powershell
.\Import-PuTTYToSftpPlug.ps1 -SftpPlugIni "C:\TC\sftpplug.ini" -ConvertKeys -Backup
.\Import-PuTTYToSftpPlug.ps1 -List
```

### Convert PPK Keys Only

```cmd
Convert-PPKToOpenSSH.cmd <ppk_file> [output_dir]
```

**Parameters:**
- `ppk_file` - Path to .ppk file to convert (required)
- `output_dir` - Directory for .pub/.pem files (optional, defaults to ppk_file directory)

**Examples:**

```cmd
# Convert key to same directory
Convert-PPKToOpenSSH.cmd "C:\Work\Keys\mykey.ppk"

# Convert key to specific directory
Convert-PPKToOpenSSH.cmd "C:\Work\Keys\mykey.ppk" "C:\Output"
```

**PowerShell:**

```powershell
.\Convert-PPKToOpenSSH.ps1 -PpkFile "C:\Work\Keys\mykey.ppk" -OutputDir "C:\Output"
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

## Key Conversion

The SFTP plugin requires keys in **old PEM format** (`-----BEGIN RSA PRIVATE KEY-----`), not the newer OpenSSH format.

The converter:
1. Reads PPK file (PuTTY's native format)
2. Extracts RSA key components
3. Generates `.pub` file (OpenSSH public key format)
4. Generates `.pem` file (old RSA PEM format)

Supported key types:
- RSA
- Ed25519

## Notes

- Existing connections in sftpplug.ini are not overwritten
- Existing .pub/.pem files are not overwritten
- Password-protected PPK files are supported (pass `-Passphrase` to PowerShell script)
- The plugin may not support servers using post-quantum cryptography (e.g., `sntrup761x25519-sha512@openssh.com`)

## Credits

PPK to OpenSSH conversion based on [puttykeys](https://github.com/scriptjunkie/puttykeys) by scriptjunkie.

## License

MIT License - see [LICENSE](LICENSE)
