@echo off
setlocal EnableExtensions

set "IMAGEROOT=%~d0"
set "LOGDIR=%IMAGEROOT%\Logs"
if not exist "%LOGDIR%" md "%LOGDIR%" >nul 2>&1
if not defined IMAGING_LOG set "IMAGING_LOG=%LOGDIR%\WinPE-Session.log"

echo.
echo === Disks ===
> "%TEMP%\show-disks-diskpart.txt" echo list disk
diskpart /s "%TEMP%\show-disks-diskpart.txt" > "%TEMP%\show-disks-output.txt" 2>&1
type "%TEMP%\show-disks-output.txt"
type "%TEMP%\show-disks-output.txt" >> "%IMAGING_LOG%"

echo.
echo === Volumes ===
> "%TEMP%\show-volumes-diskpart.txt" echo list volume
diskpart /s "%TEMP%\show-volumes-diskpart.txt" > "%TEMP%\show-volumes-output.txt" 2>&1
type "%TEMP%\show-volumes-output.txt"
type "%TEMP%\show-volumes-output.txt" >> "%IMAGING_LOG%"

echo.
echo === Driver folders on this USB ===
dir "%IMAGEROOT%\Drivers" /s /b 2>nul
dir "%IMAGEROOT%\Drivers" /s /b >> "%IMAGING_LOG%" 2>&1

del "%TEMP%\show-disks-diskpart.txt" >nul 2>&1
del "%TEMP%\show-disks-output.txt" >nul 2>&1
del "%TEMP%\show-volumes-diskpart.txt" >nul 2>&1
del "%TEMP%\show-volumes-output.txt" >nul 2>&1
exit /b 0
