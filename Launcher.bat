@echo off
setlocal
title InternetFailover

:menu
cls
echo ==============================
echo       InternetFailover
echo ==============================
echo.
echo [1] Install
echo [2] Uninstall
echo [3] Open logs
echo [0] Exit
echo.

choice /c 1230 /n /m "Select an option: "

if errorlevel 255 goto menu
if errorlevel 4 exit /b 0
if errorlevel 3 goto logs
if errorlevel 2 goto uninstall
if errorlevel 1 goto install
goto menu

:install
set "ACTION=-Install"
goto run

:uninstall
set "ACTION=-Uninstall"
goto run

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
echo.
set "SOURCE=%~f0"

powershell.exe -NoProfile -Command "$tmpPs1 = Join-Path ([IO.Path]::GetTempPath()) ('InternetFailover-' + [guid]::NewGuid().ToString('N') + '.ps1'); try { $content = [IO.File]::ReadAllText($env:SOURCE, [Text.Encoding]::UTF8); $marker = '# POWERSHELL_' + 'START'; $index = $content.IndexOf($marker); if ($index -lt 0) { throw 'Embedded PowerShell script not found.' }; $code = $content.Substring($index + $marker.Length).TrimStart(); [IO.File]::WriteAllText($tmpPs1, $code, [Text.UTF8Encoding]::new($true)); $arguments = '-NoProfile -ExecutionPolicy Bypass -File ' + [char]34 + $tmpPs1 + [char]34 + ' ' + $env:ACTION; $process = Start-Process powershell.exe -Verb RunAs -ArgumentList $arguments -Wait -PassThru -ErrorAction Stop; exit $process.ExitCode } catch { Write-Host 'Unable to complete the operation. Administrator permission may be required.'; exit 1 } finally { Remove-Item -LiteralPath $tmpPs1 -Force -ErrorAction SilentlyContinue }"

set "EXIT_CODE=%ERRORLEVEL%"

echo.
echo Exit code: %EXIT_CODE%
pause
goto menu

# POWERSHELL_START