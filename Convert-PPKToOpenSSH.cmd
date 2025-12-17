@echo off
powershell.exe -ExecutionPolicy Bypass -File "%~dp0Convert-PPKToOpenSSH.ps1" -PpkFile "%~1" -OutputDir "%~2"
pause
