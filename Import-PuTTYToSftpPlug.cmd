@echo off
REM Usage: Import-PuTTYToSftpPlug.cmd [path] [-ConvertKeys]
REM   path        - Path to sftpplug.ini or directory (optional)
REM   -ConvertKeys - Also convert PPK files to .pub/.pem (optional)

set "SCRIPT_DIR=%~dp0"
set "CONVERT_KEYS="
set "INI_PATH="

:parse_args
if "%~1"=="" goto run
if /i "%~1"=="-ConvertKeys" (
    set "CONVERT_KEYS=-ConvertKeys"
) else (
    set "INI_PATH=%~1"
)
shift
goto parse_args

:run
if "%INI_PATH%"=="" (
    powershell.exe -ExecutionPolicy Bypass -File "%SCRIPT_DIR%Import-PuTTYToSftpPlug.ps1" %CONVERT_KEYS%
) else (
    powershell.exe -ExecutionPolicy Bypass -File "%SCRIPT_DIR%Import-PuTTYToSftpPlug.ps1" -SftpPlugIni "%INI_PATH%" %CONVERT_KEYS%
)
pause
