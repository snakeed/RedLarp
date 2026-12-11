@echo off
rem RedLarp launcher: the window (bin\redlarp-gui.ps1). redlarp-cli.cmd keeps the text menus.
start "" powershell -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%~dp0bin\redlarp-gui.ps1" %*
