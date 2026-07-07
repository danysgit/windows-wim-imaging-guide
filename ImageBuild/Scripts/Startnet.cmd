@echo off
setlocal EnableExtensions EnableDelayedExpansion

set "BOOTLOG=X:\Windows\Temp\WinPE-Boot.log"
> "%BOOTLOG%" echo ============================================================
>> "%BOOTLOG%" echo WinPE boot started: %DATE% %TIME%
>> "%BOOTLOG%" echo Computer: %COMPUTERNAME%
>> "%BOOTLOG%" echo ============================================================

>> "%BOOTLOG%" echo Starting wpeinit...
wpeinit >> "%BOOTLOG%" 2>&1
>> "%BOOTLOG%" echo wpeinit exit code: %ERRORLEVEL%

set "MENU="
set "IMAGING_ROOT="

for %%D in (C D E F G H I J K L M N O P Q R S T U V W Y Z) do (
    if exist "%%D:\Imaging\WINPE-MENU.cmd" (
        set "MENU=%%D:\Imaging\WINPE-MENU.cmd"
        set "IMAGING_ROOT=%%D:"
        goto foundmenu
    )
)

:foundmenu
if defined MENU (
    if not exist "%IMAGING_ROOT%\Logs" md "%IMAGING_ROOT%\Logs" >nul 2>&1
    set "IMAGING_LOG=%IMAGING_ROOT%\Logs\WinPE-Session.log"
    set "IMAGING_LATEST_LOG=%IMAGING_ROOT%\Logs\WinPE-Latest.log"

    > "!IMAGING_LATEST_LOG!" echo Latest WinPE imaging boot session
    >> "!IMAGING_LATEST_LOG!" echo Started: %DATE% %TIME%
    >> "!IMAGING_LATEST_LOG!" echo Imaging root: %IMAGING_ROOT%\
    >> "!IMAGING_LATEST_LOG!" echo Menu: %MENU%
    type "%BOOTLOG%" >> "!IMAGING_LATEST_LOG!"

    >> "!IMAGING_LOG!" echo.
    >> "!IMAGING_LOG!" echo ============================================================
    >> "!IMAGING_LOG!" echo WinPE imaging session started: %DATE% %TIME%
    >> "!IMAGING_LOG!" echo Imaging root: %IMAGING_ROOT%\
    >> "!IMAGING_LOG!" echo Menu: %MENU%
    type "%BOOTLOG%" >> "!IMAGING_LOG!"

    call "%MENU%"
) else (
    >> "%BOOTLOG%" echo Imaging menu was not found on attached drives.
    echo Imaging menu was not found on attached drives.
    echo Opening command prompt.
    cmd
)
