@echo off
rem RedLarp launcher, text menus (bin\redlarp.ps1). redlarp.cmd opens the window.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0bin\redlarp.ps1" %*
pause
