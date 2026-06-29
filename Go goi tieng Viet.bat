@echo off
setlocal
set "SCRIPT=%~dp0LanguagePack.ps1"
set "PS_EXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%SCRIPT%" (
    echo Khong tim thay script go cai dat noi bo.
    pause
    exit /b 1
)
if not exist "%PS_EXE%" set "PS_EXE=powershell.exe"
"%PS_EXE%" -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" -Uninstall -PauseAtEnd
if errorlevel 1 (
    echo.
    echo Script go cai dat that bai.
    pause
    exit /b 1
)
endlocal
