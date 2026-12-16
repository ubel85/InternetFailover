$ErrorActionPreference = 'Stop'

$LauncherFile = Join-Path $PSScriptRoot 'Launcher.bat'
$ScriptFile = Join-Path $PSScriptRoot 'InternetFailover.ps1'
$AssetDirectory = Join-Path $PSScriptRoot 'assets'

$OutputDirectory = Join-Path $PSScriptRoot 'dist'
$OutputFile = Join-Path $OutputDirectory 'InternetFailover.bat'

$Launcher = [IO.File]::ReadAllText($LauncherFile, [Text.Encoding]::UTF8)
$Script = [IO.File]::ReadAllText($ScriptFile, [Text.Encoding]::UTF8)

$Resources = @{
    '{{ICON_GREEN}}'  = 'icon-green.png'
    '{{ICON_RED}}'    = 'icon-red.png'
    '{{ICON_YELLOW}}' = 'icon-yellow.png'
    '{{LOGO}}'        = 'logo-if.ico'
}

foreach ($Placeholder in $Resources.Keys) {
    $AssetPath = Join-Path $AssetDirectory $Resources[$Placeholder]
    $Bytes = [IO.File]::ReadAllBytes($AssetPath)

    if ($Bytes.Length -eq 0) {
        throw "Empty resource file: $AssetPath"
    }

    $Script = $Script.Replace($Placeholder, [Convert]::ToBase64String($Bytes))
}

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