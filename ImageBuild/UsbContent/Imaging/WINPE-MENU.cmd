@echo off
setlocal EnableExtensions

title Windows WIM Deployment Menu
color 1F

set "IMAGEROOT=%~d0"
set "LOGDIR=%IMAGEROOT%\Logs"
if not exist "%LOGDIR%" md "%LOGDIR%" >nul 2>&1
if not defined IMAGING_LOG set "IMAGING_LOG=%LOGDIR%\WinPE-Session.log"

call :log "WINPE-MENU started from %~f0"

:menu
cls
echo ============================================================
echo  Windows WIM Deployment Menu
echo ============================================================
echo.
echo  D  Deploy local CustomBase.wim to this computer
echo  S  Show disks and volumes
echo  L  Load storage/network/input drivers from USB
echo  P  Open command prompt
echo  R  Reboot
echo.
echo Local image:
echo   %IMAGEROOT%\Images\CustomBase.wim
echo.
echo Use D only on a target computer you intend to erase.
echo.
set "MENUCHOICE="
set /P "MENUCHOICE=Choose [D,S,L,P,R]: "
set "MENUCHOICE=%MENUCHOICE:~0,1%"
call :log "Menu choice accepted: %MENUCHOICE%"

if /I "%MENUCHOICE%"=="D" goto deploy
if /I "%MENUCHOICE%"=="S" goto disks
if /I "%MENUCHOICE%"=="L" goto drivers
if /I "%MENUCHOICE%"=="P" goto shell
if /I "%MENUCHOICE%"=="R" goto reboot

echo.
echo Invalid choice: %MENUCHOICE%
pause
goto menu

:deploy
call :runlogged "DEPLOY-WIM-LOCAL.cmd"
pause
goto menu

:disks
call :runlogged "SHOW-DISKS.cmd"
pause
goto menu

:drivers
call :runlogged "LOAD-DRIVERS.cmd"
pause
goto menu

:shell
call :log "Opening command prompt."
cmd
goto menu

:reboot
call :log "Reboot selected."
wpeutil reboot
exit /b 0

:runlogged
set "RUNSCRIPT=%~1"
>> "%IMAGING_LOG%" echo.
>> "%IMAGING_LOG%" echo ============================================================
>> "%IMAGING_LOG%" echo Begin %RUNSCRIPT%: %DATE% %TIME%
>> "%IMAGING_LOG%" echo ============================================================
call "%~dp0%RUNSCRIPT%"
set "RUNRC=%ERRORLEVEL%"
>> "%IMAGING_LOG%" echo ============================================================
>> "%IMAGING_LOG%" echo End %RUNSCRIPT%: %DATE% %TIME% ExitCode=%RUNRC%
>> "%IMAGING_LOG%" echo ============================================================
exit /b %RUNRC%

:log
set "LOGMSG=%~1"
echo [%DATE% %TIME%] %LOGMSG%
if defined IMAGING_LOG echo [%DATE% %TIME%] %LOGMSG%>>"%IMAGING_LOG%"
if defined IMAGING_LATEST_LOG echo [%DATE% %TIME%] %LOGMSG%>>"%IMAGING_LATEST_LOG%"
exit /b 0
