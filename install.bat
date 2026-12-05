@echo off
rem Double-click this file to run Install-DsdlApp.ps1 without opening
rem PowerShell yourself. It just launches that script with the flags needed
rem to bypass the execution-policy prompt, then keeps the window open so you
rem can read the result.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Install-DsdlApp.ps1"
echo.
pause
