@echo off
REM Usage: Import-PuTTYToSftpPlug.cmd [path] [-ConvertKeys] [-Passphrase "pass"] [-WhatIf] [-Backup] [-List]
REM   path               - Path to sftpplug.ini or directory (optional)
REM   -ConvertKeys       - Also convert PPK files to .pub/.pem (optional)
REM   -Passphrase "pass" - Passphrase for encrypted PPK files (optional)
REM   -WhatIf            - Preview changes without modifying files (optional)
REM   -Backup            - Backup existing sftpplug.ini before modifying (optional)
REM   -List              - List PuTTY sessions without importing (optional)

set "SCRIPT_DIR=%~dp0"
set "CONVERT_KEYS="
set "PASSPHRASE="
set "WHAT_IF="
set "BACKUP="
set "LIST="
set "INI_PATH="

:parse_args
if "%~1"=="" goto run
if /i "%~1"=="-ConvertKeys" (
    set "CONVERT_KEYS=-ConvertKeys"
) else if /i "%~1"=="-Passphrase" (
    set "PASSPHRASE=-Passphrase ""%~2"""
    shift
) else if /i "%~1"=="-WhatIf" (
    set "WHAT_IF=-WhatIf"
) else if /i "%~1"=="-Backup" (
    set "BACKUP=-Backup"
) else if /i "%~1"=="-List" (
    set "LIST=-List"
) else (
    set "INI_PATH=%~1"
)
shift
goto parse_args

:run
if "%INI_PATH%"=="" (
    powershell.exe -ExecutionPolicy Bypass -File "%SCRIPT_DIR%Import-PuTTYToSftpPlug.ps1" %CONVERT_KEYS% %PASSPHRASE% %WHAT_IF% %BACKUP% %LIST%
) else (
    powershell.exe -ExecutionPolicy Bypass -File "%SCRIPT_DIR%Import-PuTTYToSftpPlug.ps1" -SftpPlugIni "%INI_PATH%" %CONVERT_KEYS% %PASSPHRASE% %WHAT_IF% %BACKUP% %LIST%
)
pause
