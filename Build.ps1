$ErrorActionPreference = 'Stop'

$LauncherFile = Join-Path $PSScriptRoot 'Launcher.bat'
$ScriptFile = Join-Path $PSScriptRoot 'InternetFailover.ps1'

$OutputDirectory = Join-Path $PSScriptRoot 'dist'
$OutputFile = Join-Path $OutputDirectory 'InternetFailover.bat'

$Launcher = [IO.File]::ReadAllText($LauncherFile, [Text.Encoding]::UTF8)
$Script = [IO.File]::ReadAllText($ScriptFile, [Text.Encoding]::UTF8)

New-Item -ItemType Directory -Path $OutputDirectory -Force |
    Out-Null

$Content = $Launcher.TrimEnd() + "`r`n" + $Script

[IO.File]::WriteAllText(
    $OutputFile,
    $Content,
    [Text.UTF8Encoding]::new($false)
)

Write-Host "Build completed successfully." -ForegroundColor Green
Write-Host "Output: $OutputFile"