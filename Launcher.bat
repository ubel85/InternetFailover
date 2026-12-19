@echo off
setlocal
title InternetFailover

set "HEADER_BORDER==============================="
set "HEADER_TITLE=      InternetFailover"

:: Check administrator privileges
fltmc >nul 2>&1
if errorlevel 1 (
    set "SOURCE=%~f0"
    powershell.exe -NoProfile -Command "Start-Process -FilePath $env:SOURCE -Verb RunAs"
    exit /b
)

:menu
cls
call :header

echo [1] Install
echo [2] Uninstall
echo [3] Monitoring status
echo [4] Open logs
echo [0] Exit
echo.
echo [R] Restart monitoring
echo [C] Config
echo.

set "OPTION="
set /p "OPTION=Select an option: "

if "%OPTION%"=="1" goto install
if "%OPTION%"=="2" goto uninstall
if "%OPTION%"=="3" goto status
if "%OPTION%"=="4" goto logs
if "%OPTION%"=="0" exit /b 0
if /i "%OPTION%"=="R" goto restart
if /i "%OPTION%"=="C" goto config

goto menu

:install
set "ACTION=-Install"
goto run

:uninstall
set "ACTION=-Uninstall"
goto run

:status
set "ACTION=-Status"
goto run

:restart
set "ACTION=-Restart"
goto run

:config
set "ACTION=-Config"
call :invoke
if errorlevel 1 (
    echo.
    pause
)
goto menu

:logs
if not exist "%LOCALAPPDATA%\InternetFailover\logs\" (
    echo.
    echo Log directory not found.
    pause
    goto menu
)

explorer.exe "%LOCALAPPDATA%\InternetFailover\logs"
goto menu

:run
cls
call :header
call :invoke

set "EXIT_CODE=%ERRORLEVEL%"

if "%EXIT_CODE%"=="2" goto menu

if not "%EXIT_CODE%"=="0" (
    echo.
    echo Operation failed. Exit code: %EXIT_CODE%
)

echo.
pause
goto menu

:invoke
set "SOURCE=%~f0"
powershell.exe -NoProfile -Command "$tmpPs1 = Join-Path ([IO.Path]::GetTempPath()) ('InternetFailover-' + [guid]::NewGuid().ToString('N') + '.ps1'); try { $content = [IO.File]::ReadAllText($env:SOURCE, [Text.Encoding]::UTF8); $marker = '# POWERSHELL_' + 'START'; $index = $content.IndexOf($marker); if ($index -lt 0) { throw 'Embedded PowerShell script not found.' }; $code = $content.Substring($index + $marker.Length).TrimStart(); [IO.File]::WriteAllText($tmpPs1, $code, [Text.UTF8Encoding]::new($true)); & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $tmpPs1 $env:ACTION; exit $LASTEXITCODE } catch { Write-Host 'Unable to complete the operation.'; exit 1 } finally { Remove-Item -LiteralPath $tmpPs1 -Force -ErrorAction SilentlyContinue }"
exit /b %ERRORLEVEL%

:header
echo %HEADER_BORDER%
echo %HEADER_TITLE%
echo %HEADER_BORDER%
echo.
exit /b

# POWERSHELL_START