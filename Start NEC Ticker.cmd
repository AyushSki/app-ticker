@echo off
setlocal
set "NEC_TICKER_SCRIPT=%~dp0NecTicker.ps1"
start "" powershell.exe -NoLogo -NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -Command "try { & $env:NEC_TICKER_SCRIPT } catch { Add-Type -AssemblyName System.Windows.Forms; [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'NEC Ticker could not start'); exit 1 }"
