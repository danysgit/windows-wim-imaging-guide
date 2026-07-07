@echo off
setlocal EnableExtensions

set "IMAGEROOT=%~d0"
set "LOGDIR=%IMAGEROOT%\Logs"
if not exist "%LOGDIR%" md "%LOGDIR%" >nul 2>&1
if not defined IMAGING_LOG set "IMAGING_LOG=%LOGDIR%\WinPE-Session.log"

echo.
echo Loading drivers from:
echo   %IMAGEROOT%\Drivers
echo.
echo [%DATE% %TIME%] Loading drivers from %IMAGEROOT%\Drivers>>"%IMAGING_LOG%"

for %%G in (Storage Network Input Platform) do (
    if exist "%IMAGEROOT%\Drivers\%%G" (
        echo.
        echo --- %%G drivers ---
        echo ----- %%G drivers ----- >> "%IMAGING_LOG%"
        for /R "%IMAGEROOT%\Drivers\%%G" %%F in (*.inf) do (
            echo drvload "%%F"
            echo drvload "%%F" >> "%IMAGING_LOG%"
            drvload "%%F" > "%TEMP%\drvload-output.txt" 2>&1
            type "%TEMP%\drvload-output.txt"
            type "%TEMP%\drvload-output.txt" >> "%IMAGING_LOG%"
            del "%TEMP%\drvload-output.txt" >nul 2>&1
        )
    )
)

echo.
echo Rescanning disks...
> "%TEMP%\driver-rescan.txt" echo rescan
diskpart /s "%TEMP%\driver-rescan.txt" > "%TEMP%\driver-rescan-output.txt" 2>&1
type "%TEMP%\driver-rescan-output.txt"
type "%TEMP%\driver-rescan-output.txt" >> "%IMAGING_LOG%"

del "%TEMP%\driver-rescan.txt" >nul 2>&1
del "%TEMP%\driver-rescan-output.txt" >nul 2>&1

echo.
echo Driver load pass complete.
echo [%DATE% %TIME%] Driver load pass complete.>>"%IMAGING_LOG%"
exit /b 0
