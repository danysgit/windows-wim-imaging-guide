@echo off
setlocal EnableExtensions

title Deploy CustomBase WIM
color 1F

set "IMAGEROOT=%~d0"
set "IMAGEFILE=%IMAGEROOT%\Images\CustomBase.wim"
set "DRIVERROOT=%IMAGEROOT%\Drivers"
set "POSTSETUPSRC=%IMAGEROOT%\PostSetup"
set "INSTALLERSRC=%IMAGEROOT%\Installers"
set "UNATTENDSRC=%~dp0unattend\Unattend.xml"
set "POSTSETUPDEST=W:\ProgramData\ImageBuild\PostSetup"
set "LOGDIR=%IMAGEROOT%\Logs"

if not exist "%LOGDIR%" md "%LOGDIR%" >nul 2>&1
if not defined IMAGING_LOG set "IMAGING_LOG=%LOGDIR%\WinPE-Session.log"
set "DEPLOYLOG=%LOGDIR%\Deploy-WIM.log"

call :log "DEPLOY-WIM-LOCAL started from %~f0"

if not exist "%IMAGEFILE%" (
    echo ERROR: Image not found:
    echo   %IMAGEFILE%
    call :log "ERROR: Image not found: %IMAGEFILE%"
    exit /b 2
)

echo.
echo Deploy local CustomBase.wim to this computer
echo.
echo Image:
echo   %IMAGEFILE%
echo.
echo Driver root:
echo   %DRIVERROOT%
echo.

call :stage "1/7" "Loading WinPE drivers"
call "%~dp0LOAD-DRIVERS.cmd"

echo.
call :stage "2/7" "Showing disks and selecting target"
echo Review the disks below. Choose the INTERNAL SSD, not the USB drive.
call "%~dp0SHOW-DISKS.cmd"

echo.
set /P "TARGETDISK=Physical disk number to ERASE and deploy to: "
if "%TARGETDISK%"=="" (
    echo No disk selected.
    call :log "No disk selected."
    exit /b 3
)

echo.
echo This will ERASE PhysicalDrive%TARGETDISK% completely.
echo Do NOT continue if this is the USB drive.
echo.
set /P "CONFIRM=Type ERASE %TARGETDISK% to confirm deploy: "
if /I not "%CONFIRM%"=="ERASE %TARGETDISK%" (
    echo Confirmation did not match. Aborting.
    call :log "Deploy confirmation failed for disk %TARGETDISK%."
    exit /b 4
)

call :log "Confirmed deploy to PhysicalDrive%TARGETDISK%."

set "DPSCRIPT=%TEMP%\deploy-wim-partition.txt"
> "%DPSCRIPT%" echo select disk %TARGETDISK%
>> "%DPSCRIPT%" echo clean
>> "%DPSCRIPT%" echo convert gpt
>> "%DPSCRIPT%" echo create partition efi size=384
>> "%DPSCRIPT%" echo format quick fs=fat32 label="System"
>> "%DPSCRIPT%" echo assign letter=S
>> "%DPSCRIPT%" echo create partition msr size=128
>> "%DPSCRIPT%" echo create partition primary
>> "%DPSCRIPT%" echo format quick fs=ntfs label="Windows"
>> "%DPSCRIPT%" echo assign letter=W
>> "%DPSCRIPT%" echo list volume
>> "%DPSCRIPT%" echo exit

echo.
call :stage "3/7" "Partitioning target disk"
call :runshow "diskpart partition target" "diskpart /s ""%DPSCRIPT%"""
if errorlevel 1 exit /b 10

if not exist "W:\" (
    echo ERROR: W:\ was not assigned to the Windows partition.
    call :log "ERROR: W:\ was not assigned after partitioning."
    exit /b 11
)

if not exist "S:\" (
    echo ERROR: S:\ was not assigned to the EFI partition.
    call :log "ERROR: S:\ was not assigned after partitioning."
    exit /b 12
)

echo.
call :stage "4/7" "Applying Windows image. This can take a while."
call :runshow "DISM Apply-Image" "dism /Apply-Image /ImageFile:""%IMAGEFILE%"" /Index:1 /ApplyDir:W:\ /CheckIntegrity /LogPath:""%LOGDIR%\DISM-Apply-WIM.log"""
if errorlevel 1 exit /b 20

if exist "%DRIVERROOT%" (
    echo.
    call :stage "5/7" "Injecting drivers into deployed Windows"
    call :runshow "DISM Add-Driver" "dism /Image:W:\ /Add-Driver /Driver:""%DRIVERROOT%"" /Recurse /LogPath:""%LOGDIR%\DISM-Add-Drivers.log"""
    if errorlevel 1 exit /b 21
) else (
    call :stage "5/7" "No staged driver folder found; skipping offline driver injection"
)

echo.
call :stage "6/7" "Staging post-setup files"
call :stagepostsetup
if errorlevel 1 exit /b 25

echo.
call :stage "7/7" "Creating UEFI boot files"
call :runshow "BCDBoot" "bcdboot W:\Windows /s S: /f UEFI"
if errorlevel 1 exit /b 30

call :runshow "BCD timeout" "bcdedit /store S:\EFI\Microsoft\Boot\BCD /timeout 0"

echo.
echo ============================================================
echo Deploy completed successfully.
echo Remove the USB when the computer starts rebooting.
echo ============================================================
call :log "Deploy completed successfully. Rebooting in 15 seconds."
timeout /t 15
wpeutil reboot
exit /b 0

:stagepostsetup
if not exist "%UNATTENDSRC%" (
    echo ERROR: Unattend file not found:
    echo   %UNATTENDSRC%
    call :log "ERROR: Unattend file not found: %UNATTENDSRC%"
    exit /b 1
)

if not exist "%POSTSETUPSRC%" (
    echo ERROR: PostSetup folder not found:
    echo   %POSTSETUPSRC%
    call :log "ERROR: PostSetup folder not found: %POSTSETUPSRC%"
    exit /b 2
)

if not exist "%POSTSETUPDEST%" md "%POSTSETUPDEST%"
if not exist "W:\Windows\Panther" md "W:\Windows\Panther"

call :log "Copying postsetup scripts from %POSTSETUPSRC% to %POSTSETUPDEST%."
robocopy "%POSTSETUPSRC%" "%POSTSETUPDEST%" /MIR /R:2 /W:1 /NFL /NDL /NP > "%TEMP%\robocopy-postsetup-output.txt" 2>&1
set "ROBORC=%ERRORLEVEL%"
type "%TEMP%\robocopy-postsetup-output.txt"
type "%TEMP%\robocopy-postsetup-output.txt" >> "%DEPLOYLOG%"
type "%TEMP%\robocopy-postsetup-output.txt" >> "%IMAGING_LOG%"
del "%TEMP%\robocopy-postsetup-output.txt" >nul 2>&1
if %ROBORC% GTR 7 (
    call :log "ERROR: Robocopy PostSetup failed with exit code %ROBORC%."
    exit /b 3
)

if exist "%INSTALLERSRC%" (
    call :log "Copying installers from %INSTALLERSRC% to %POSTSETUPDEST%\Installers."
    if not exist "%POSTSETUPDEST%\Installers" md "%POSTSETUPDEST%\Installers"
    robocopy "%INSTALLERSRC%" "%POSTSETUPDEST%\Installers" /E /R:2 /W:1 /NFL /NDL /NP > "%TEMP%\robocopy-installers-output.txt" 2>&1
    set "ROBORC=%ERRORLEVEL%"
    type "%TEMP%\robocopy-installers-output.txt"
    type "%TEMP%\robocopy-installers-output.txt" >> "%DEPLOYLOG%"
    type "%TEMP%\robocopy-installers-output.txt" >> "%IMAGING_LOG%"
    del "%TEMP%\robocopy-installers-output.txt" >nul 2>&1
    if %ROBORC% GTR 7 (
        call :log "ERROR: Robocopy Installers failed with exit code %ROBORC%."
        exit /b 4
    )
)

copy /Y "%UNATTENDSRC%" "W:\Windows\Panther\Unattend.xml" > "%TEMP%\copy-unattend-output.txt" 2>&1
set "COPYRC=%ERRORLEVEL%"
type "%TEMP%\copy-unattend-output.txt"
type "%TEMP%\copy-unattend-output.txt" >> "%DEPLOYLOG%"
type "%TEMP%\copy-unattend-output.txt" >> "%IMAGING_LOG%"
del "%TEMP%\copy-unattend-output.txt" >nul 2>&1
if not "%COPYRC%"=="0" (
    call :log "ERROR: Failed to copy unattend file."
    exit /b 5
)

call :log "Post-setup automation staged successfully."
exit /b 0

:runshow
set "RUNLABEL=%~1"
set "RUNCMD=%~2"
call :log "Starting: %RUNLABEL%"
echo ----- %RUNLABEL% ----- > "%TEMP%\deploy-run-output.txt"
%RUNCMD% >> "%TEMP%\deploy-run-output.txt" 2>&1
set "RUNRC=%ERRORLEVEL%"
type "%TEMP%\deploy-run-output.txt"
type "%TEMP%\deploy-run-output.txt" >> "%DEPLOYLOG%"
type "%TEMP%\deploy-run-output.txt" >> "%IMAGING_LOG%"
del "%TEMP%\deploy-run-output.txt" >nul 2>&1
call :log "Finished: %RUNLABEL% ExitCode=%RUNRC%"
exit /b %RUNRC%

:stage
set "STAGENUM=%~1"
set "STAGEMSG=%~2"
echo.
echo ============================================================
echo  [%STAGENUM%] %STAGEMSG%
echo ============================================================
call :log "STAGE [%STAGENUM%] %STAGEMSG%"
exit /b 0

:log
set "LOGMSG=%~1"
echo [%DATE% %TIME%] %LOGMSG%
echo [%DATE% %TIME%] %LOGMSG%>>"%DEPLOYLOG%"
if defined IMAGING_LOG echo [%DATE% %TIME%] %LOGMSG%>>"%IMAGING_LOG%"
if defined IMAGING_LATEST_LOG echo [%DATE% %TIME%] %LOGMSG%>>"%IMAGING_LATEST_LOG%"
exit /b 0
