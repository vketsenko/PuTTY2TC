@echo off
REM Usage: Convert-PPKToOpenSSH.cmd <ppk_file> [output_dir] [-Passphrase "pass"]
REM   ppk_file           - Path to .ppk file to convert (required)
REM   output_dir         - Directory for .pub/.pem files (optional, defaults to ppk_file directory)
REM   -Passphrase "pass" - Passphrase for encrypted PPK files (optional)
REM
REM Examples:
REM   Convert-PPKToOpenSSH.cmd "C:\Work\Keys\mykey.ppk"
REM   Convert-PPKToOpenSSH.cmd "C:\Work\Keys\mykey.ppk" "C:\Output"
REM   Convert-PPKToOpenSSH.cmd "C:\Work\Keys\mykey.ppk" -Passphrase "mypassword"
REM   Convert-PPKToOpenSSH.cmd "C:\Work\Keys\mykey.ppk" "C:\Output" -Passphrase "mypassword"

set "SCRIPT_DIR=%~dp0"
set "PPK_FILE="
set "OUTPUT_DIR="
set "PASSPHRASE="

:parse_args
if "%~1"=="" goto run
if /i "%~1"=="-Passphrase" (
    set "PASSPHRASE=-Passphrase ""%~2"""
    shift
) else if "%PPK_FILE%"=="" (
    set "PPK_FILE=%~1"
) else (
    set "OUTPUT_DIR=%~1"
)
shift
goto parse_args

:run
if "%PPK_FILE%"=="" (
    echo Error: PPK file is required
    echo Usage: Convert-PPKToOpenSSH.cmd ^<ppk_file^> [output_dir] [-Passphrase "pass"]
    pause
    exit /b 1
)

if "%OUTPUT_DIR%"=="" (
    powershell.exe -ExecutionPolicy Bypass -File "%SCRIPT_DIR%Convert-PPKToOpenSSH.ps1" -PpkFile "%PPK_FILE%" %PASSPHRASE%
) else (
    powershell.exe -ExecutionPolicy Bypass -File "%SCRIPT_DIR%Convert-PPKToOpenSSH.ps1" -PpkFile "%PPK_FILE%" -OutputDir "%OUTPUT_DIR%" %PASSPHRASE%
)
pause
