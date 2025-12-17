@echo off
powershell.exe -ExecutionPolicy Bypass -File "%~dp0Import-PuTTYToSftpPlug.ps1" -SftpPlugIni "%~1"
pause
