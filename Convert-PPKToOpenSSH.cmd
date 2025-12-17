@echo off
REM Usage: Convert-PPKToOpenSSH.cmd <ppk_file> [output_dir]
REM   ppk_file   - Path to .ppk file to convert (required)
REM   output_dir - Directory for .pub/.pem files (optional, defaults to ppk_file directory)
REM
REM Examples:
REM   Convert-PPKToOpenSSH.cmd "C:\Work\Keys\mykey.ppk"
REM   Convert-PPKToOpenSSH.cmd "C:\Work\Keys\mykey.ppk" "C:\Output"

powershell.exe -ExecutionPolicy Bypass -File "%~dp0Convert-PPKToOpenSSH.ps1" -PpkFile "%~1" -OutputDir "%~2"
pause
