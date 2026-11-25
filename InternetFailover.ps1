# ============================================================
# InternetFailover
# Primary: Ethernet
# Backup: USB Tethering
# ============================================================

param(
    [switch]$Install,
    [switch]$Uninstall
)

# -------------------- SCRIPT INFORMATION --------------------

$ScriptVersion = "1.5.0"

# -------------------- CONFIGURATION -------------------------

$InterfaceEthernet = "Ethernet"

$PrimaryMetric = 10
$BackupMetric = 9999

$TestHosts = @(
    "1.1.1.1",
    "8.8.8.8"
)

$FailureThreshold = 3
$SuccessThreshold = 2

$PrimaryCheckInterval = 10
$BackupCheckInterval = 60

$AdapterRetryInterval = 5

$PingTimeout = 1500

$MutexName = "Global\InternetFailoverMutex"
$StopEventName = "Global\InternetFailoverStopEvent"

$InstallDirectory = Join-Path $env:ProgramFiles "InternetFailover"
$InstalledScript = Join-Path $InstallDirectory "InternetFailover.ps1"
$TaskName = "InternetFailover"
$AssetDirectory = Join-Path $env:LOCALAPPDATA "InternetFailover\assets"
$DataDirectory = Join-Path $env:LOCALAPPDATA "InternetFailover\logs"
$LogFile = Join-Path $DataDirectory "InternetFailover.log"
$PreviousLogFile = Join-Path $DataDirectory "InternetFailover.prev.log"
$StatisticsFile = Join-Path $DataDirectory "InternetFailover.stats.txt"
$PreviousStatisticsFile = Join-Path $DataDirectory "InternetFailover.prev.stats.txt"

$StatisticsSaveInterval = 3600  # Seconds; 0 = disable periodic saving

# -------------------- ICON BASE64 ---------------------------

$IconGreenBase64 = @"
iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAACXBIWXMAAAsTAAALEwEAmpwYAAAFyWlUWHRYTUw6Y29tLmFkb2JlLnhtcAAAAAAAPD94cGFja2V0IGJlZ2luPSLvu78iIGlkPSJXNU0wTXBDZWhpSHpyZVN6TlRjemtjOWQiPz4gPHg6eG1wbWV0YSB4bWxuczp4PSJhZG9iZTpuczptZXRhLyIgeDp4bXB0az0iQWRvYmUgWE1QIENvcmUgOS4xLWMwMDEgNzkuMTQ2Mjg5OSwgMjAyMy8wNi8yNS0yMDowMTo1NSAgICAgICAgIj4gPHJkZjpSREYgeG1sbnM6cmRmPSJodHRwOi8vd3d3LnczLm9yZy8xOTk5LzAyLzIyLXJkZi1zeW50YXgtbnMjIj4gPHJkZjpEZXNjcmlwdGlvbiByZGY6YWJvdXQ9IiIgeG1sbnM6eG1wPSJodHRwOi8vbnMuYWRvYmUuY29tL3hhcC8xLjAvIiB4bWxuczpkYz0iaHR0cDovL3B1cmwub3JnL2RjL2VsZW1lbnRzLzEuMS8iIHhtbG5zOnBob3Rvc2hvcD0iaHR0cDovL25zLmFkb2JlLmNvbS9waG90b3Nob3AvMS4wLyIgeG1sbnM6eG1wTU09Imh0dHA6Ly9ucy5hZG9iZS5jb20veGFwLzEuMC9tbS8iIHhtbG5zOnN0RXZ0PSJodHRwOi8vbnMuYWRvYmUuY29tL3hhcC8xLjAvc1R5cGUvUmVzb3VyY2VFdmVudCMiIHhtcDpDcmVhdG9yVG9vbD0iQWRvYmUgUGhvdG9zaG9wIDI1LjEgKFdpbmRvd3MpIiB4bXA6Q3JlYXRlRGF0ZT0iMjAyNi0xMS0yNVQxNToxODozMyswMjowMCIgeG1wOk1vZGlmeURhdGU9IjIwMjYtMTEtMjVUMTU6NDQ6MTcrMDI6MDAiIHhtcDpNZXRhZGF0YURhdGU9IjIwMjYtMTEtMjVUMTU6NDQ6MTcrMDI6MDAiIGRjOmZvcm1hdD0iaW1hZ2UvcG5nIiBwaG90b3Nob3A6Q29sb3JNb2RlPSIzIiB4bXBNTTpJbnN0YW5jZUlEPSJ4bXAuaWlkOjI0M2NlODE2LWY2NTUtMGM0Ni05MWZhLWQyN2M5ZTkxNTAwZCIgeG1wTU06RG9jdW1lbnRJRD0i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
"@

$IconRedBase64 = @"
iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAACXBIWXMAAAsTAAALEwEAmpwYAAAFyWlUWHRYTUw6Y29tLmFkb2JlLnhtcAAAAAAAPD94cGFja2V0IGJlZ2luPSLvu78iIGlkPSJXNU0wTXBDZWhpSHpyZVN6TlRjemtjOWQiPz4gPHg6eG1wbWV0YSB4bWxuczp4PSJhZG9iZTpuczptZXRhLyIgeDp4bXB0az0iQWRvYmUgWE1QIENvcmUgOS4xLWMwMDEgNzkuMTQ2Mjg5OSwgMjAyMy8wNi8yNS0yMDowMTo1NSAgICAgICAgIj4gPHJkZjpSREYgeG1sbnM6cmRmPSJodHRwOi8vd3d3LnczLm9yZy8xOTk5LzAyLzIyLXJkZi1zeW50YXgtbnMjIj4gPHJkZjpEZXNjcmlwdGlvbiByZGY6YWJvdXQ9IiIgeG1sbnM6eG1wPSJodHRwOi8vbnMuYWRvYmUuY29tL3hhcC8xLjAvIiB4bWxuczpkYz0iaHR0cDovL3B1cmwub3JnL2RjL2VsZW1lbnRzLzEuMS8iIHhtbG5zOnBob3Rvc2hvcD0iaHR0cDovL25zLmFkb2JlLmNvbS9waG90b3Nob3AvMS4wLyIgeG1sbnM6eG1wTU09Imh0dHA6Ly9ucy5hZG9iZS5jb20veGFwLzEuMC9tbS8iIHhtbG5zOnN0RXZ0PSJodHRwOi8vbnMuYWRvYmUuY29tL3hhcC8xLjAvc1R5cGUvUmVzb3VyY2VFdmVudCMiIHhtcDpDcmVhdG9yVG9vbD0iQWRvYmUgUGhvdG9zaG9wIDI1LjEgKFdpbmRvd3MpIiB4bXA6Q3JlYXRlRGF0ZT0iMjAyNi0xMS0yNVQxNToxODozNCswMjowMCIgeG1wOk1vZGlmeURhdGU9IjIwMjYtMTEtMjVUMTU6MzY6NTMrMDI6MDAiIHhtcDpNZXRhZGF0YURhdGU9IjIwMjYtMTEtMjVUMTU6MzY6NTMrMDI6MDAiIGRjOmZvcm1hdD0iaW1hZ2UvcG5nIiBwaG90b3Nob3A6Q29sb3JNb2RlPSIzIiB4bXBNTTpJbnN0YW5jZUlEPSJ4bXAuaWlkOjJjYzMyM2Y2LWJlOTEtNWQ0Yy1iODFjLTJmYmEyYWI2NmY5YyIgeG1wTU06RG9jdW1lbnRJRD0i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
"@

$IconYellowBase64 = @"
iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAACXBIWXMAAAsTAAALEwEAmpwYAAAFyWlUWHRYTUw6Y29tLmFkb2JlLnhtcAAAAAAAPD94cGFja2V0IGJlZ2luPSLvu78iIGlkPSJXNU0wTXBDZWhpSHpyZVN6TlRjemtjOWQiPz4gPHg6eG1wbWV0YSB4bWxuczp4PSJhZG9iZTpuczptZXRhLyIgeDp4bXB0az0iQWRvYmUgWE1QIENvcmUgOS4xLWMwMDEgNzkuMTQ2Mjg5OSwgMjAyMy8wNi8yNS0yMDowMTo1NSAgICAgICAgIj4gPHJkZjpSREYgeG1sbnM6cmRmPSJodHRwOi8vd3d3LnczLm9yZy8xOTk5LzAyLzIyLXJkZi1zeW50YXgtbnMjIj4gPHJkZjpEZXNjcmlwdGlvbiByZGY6YWJvdXQ9IiIgeG1sbnM6eG1wPSJodHRwOi8vbnMuYWRvYmUuY29tL3hhcC8xLjAvIiB4bWxuczpkYz0iaHR0cDovL3B1cmwub3JnL2RjL2VsZW1lbnRzLzEuMS8iIHhtbG5zOnBob3Rvc2hvcD0iaHR0cDovL25zLmFkb2JlLmNvbS9waG90b3Nob3AvMS4wLyIgeG1sbnM6eG1wTU09Imh0dHA6Ly9ucy5hZG9iZS5jb20veGFwLzEuMC9tbS8iIHhtbG5zOnN0RXZ0PSJodHRwOi8vbnMuYWRvYmUuY29tL3hhcC8xLjAvc1R5cGUvUmVzb3VyY2VFdmVudCMiIHhtcDpDcmVhdG9yVG9vbD0iQWRvYmUgUGhvdG9zaG9wIDI1LjEgKFdpbmRvd3MpIiB4bXA6Q3JlYXRlRGF0ZT0iMjAyNi0xMS0yNVQxNToxODozNiswMjowMCIgeG1wOk1vZGlmeURhdGU9IjIwMjYtMTEtMjVUMTU6NDM6MzkrMDI6MDAiIHhtcDpNZXRhZGF0YURhdGU9IjIwMjYtMTEtMjVUMTU6NDM6MzkrMDI6MDAiIGRjOmZvcm1hdD0iaW1hZ2UvcG5nIiBwaG90b3Nob3A6Q29sb3JNb2RlPSIzIiB4bXBNTTpJbnN0YW5jZUlEPSJ4bXAuaWlkOmIyYmQ2OTM0LWM2ZWEtNmU0OS05NjdiLThmZGI0YTM3ZmNjNSIgeG1wTU06RG9jdW1lbnRJRD0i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
"@

# -------------------- SCRIPT VARIABLES ----------------------

$script:EthernetIP = $null
$script:EthernetIndex = $null

# -------------------- STATISTICS VARIABLES ------------------

$script:StartTime = $null

$script:CurrentMode = $null
$script:ModeStartTime = $null

$script:PrimaryTime = [TimeSpan]::Zero
$script:BackupTime = [TimeSpan]::Zero

$script:BackupSwitchCount = 0
$script:PrimarySwitchCount = 0

$script:ErrorCount = 0
$script:PingRequestCount = 0
$script:LastStatisticsSave = $null

# -------------------- LOGGING --------------------------------

function Write-Log {
    param(
        [string]$Message,
        [string]$Level = "INFO",
        [switch]$SaveStats
    )

    $Time = Get-Date -Format "yyyy-MM-dd HH:mm:ss"

    $LogMessage = "[$Time] [$Level] $Message"

    switch ($Level) {
        "SUCCESS" {
            Write-Host $LogMessage -ForegroundColor Green
        }

        "WARNING" {
            Write-Host $LogMessage -ForegroundColor Yellow
        }

        "ERROR" {
            Write-Host $LogMessage -ForegroundColor Red
        }

        default {
            Write-Host $LogMessage -ForegroundColor Gray
        }
    }

    try {
        Add-Content `
            -LiteralPath $LogFile `
            -Value $LogMessage `
            -Encoding UTF8 `
            -ErrorAction Stop

        if ($SaveStats -and $script:StartTime) {
            Save-Statistics
        }
    }
    catch {
        Write-Host "Cannot write to log file: $_" -ForegroundColor Red
    }
}

function Initialize-Storage {
    try {
        [IO.Directory]::CreateDirectory($DataDirectory) | Out-Null
        # Rotate only after the mutex has been acquired.
        if (Test-Path -LiteralPath $LogFile) {
            Move-Item -LiteralPath $LogFile -Destination $PreviousLogFile -Force -ErrorAction Stop
        }
        if (Test-Path -LiteralPath $StatisticsFile) {
            Move-Item -LiteralPath $StatisticsFile -Destination $PreviousStatisticsFile -Force -ErrorAction Stop
        }

        Set-Content -LiteralPath $LogFile -Value "" -Encoding UTF8 -ErrorAction Stop
        return $true
    }
    catch {
        Write-Host "Log initialization failed: $_" -ForegroundColor Red
        return $false
    }
}

# -------------------- STATISTICS FUNCTIONS ------------------

function Format-Duration {
    param(
        [TimeSpan]$Duration
    )

    $Hours = [int][Math]::Floor($Duration.TotalHours)

    return "{0:00}:{1:00}:{2:00}" -f `
        $Hours,
    $Duration.Minutes,
    $Duration.Seconds
}

function Update-StatisticsTime {
    param(
        [datetime]$Now = (Get-Date)
    )

    if (-not $script:ModeStartTime) { return }
    $Elapsed = $Now - $script:ModeStartTime

    if ($script:CurrentMode -eq "PRIMARY") {
        $script:PrimaryTime += $Elapsed
    }
    elseif ($script:CurrentMode -eq "BACKUP") {
        $script:BackupTime += $Elapsed
    }

    $script:ModeStartTime = $Now
}

function Set-StatisticsMode {
    param(
        [string]$NewMode
    )

    Update-StatisticsTime

    if ($NewMode -eq "BACKUP") {
        $script:BackupSwitchCount++
    }
    elseif ($NewMode -eq "PRIMARY") {
        $script:PrimarySwitchCount++
    }

    $script:CurrentMode = $NewMode
}

function Save-Statistics {
    if (-not $script:StartTime) { return }

    $Now = Get-Date
    Update-StatisticsTime -Now $Now

    $TotalModeSeconds = ($script:PrimaryTime + $script:BackupTime).TotalSeconds

    $PrimaryPercent = 0
    $BackupPercent = 0

    # Ignore sub-second durations to match the displayed time precision
    if ($TotalModeSeconds -gt 1) {
        $PrimaryPercent = [int][math]::Round(
            $script:PrimaryTime.TotalSeconds / $TotalModeSeconds * 100
        )
        $BackupPercent = 100 - $PrimaryPercent
    }

    $Switches = $script:BackupSwitchCount + $script:PrimarySwitchCount
    $Lines = @(
        "SessionStart=$($script:StartTime.ToString('dd.MM.yyyy HH:mm:ss'))"
        "TotalRuntime=$(Format-Duration ($Now - $script:StartTime))"
        "PrimaryTime=$(Format-Duration $script:PrimaryTime) ($PrimaryPercent%)"
        "BackupTime=$(Format-Duration $script:BackupTime) ($BackupPercent%)"
        "Switches=$Switches"
        "Errors=$script:ErrorCount"
        "PingRequests=$script:PingRequestCount"
    )

    try {
        Set-Content -LiteralPath $StatisticsFile -Value $Lines -Encoding UTF8 -ErrorAction Stop
        $script:LastStatisticsSave = $Now
    }
    catch {
        Write-Host "Cannot write statistics file: $_" -ForegroundColor Red
    }
}

function Save-StatisticsIfDue {
    if ($StatisticsSaveInterval -le 0 -or -not $script:StartTime) { return }
    if (-not $script:LastStatisticsSave -or
        ((Get-Date) - $script:LastStatisticsSave).TotalSeconds -ge $StatisticsSaveInterval) {
        Save-Statistics
    }
}

# -------------------- ETHERNET INITIALIZATION ----------------

# Get adapter through .NET

function Get-EthernetAdapter {

    try {
        return [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() |
        Where-Object {
            $_.Name -eq $InterfaceEthernet
        } |
        Select-Object -First 1
    }
    catch {
        return $null
    }
}

# Initialize adapter parameters through .NET

function Initialize-Ethernet {

    $Adapter = Get-EthernetAdapter

    if (-not $Adapter) {
        return $null
    }

    try {
        $IPProperties = $Adapter.GetIPProperties()

        $IPv4Properties = $IPProperties.GetIPv4Properties()

        if (-not $IPv4Properties) {
            return $null
        }

        $IPv4Address = $IPProperties.UnicastAddresses |
        Where-Object {
            $_.Address.AddressFamily -eq
            [System.Net.Sockets.AddressFamily]::InterNetwork -and
            $_.Address.IPAddressToString -notlike "169.254.*" -and
            $_.Address.IPAddressToString -ne "127.0.0.1"
        } |
        Select-Object -First 1

        if (-not $IPv4Address) {
            return $null
        }

        return [PSCustomObject]@{
            Name           = $Adapter.Name
            Description    = $Adapter.Description
            Status         = $Adapter.OperationalStatus
            InterfaceIndex = $IPv4Properties.Index
            IPv4           = $IPv4Address.Address.IPAddressToString
            PrefixLength   = $IPv4Address.PrefixLength
            MacAddress     = $Adapter.GetPhysicalAddress().ToString()
        }
    }
    catch {
        return $null
    }
}

# -------------------- INTERNET CHECK -------------------------

function Test-PrimaryInternet {

    if (-not $script:EthernetIP) {
        return $false
    }

    foreach ($HostAddress in $TestHosts) {

        $script:PingRequestCount++

        $PingResult = & ping.exe -4 `
            -S $script:EthernetIP `
            -n 1 `
            -w $PingTimeout `
            $HostAddress 2>&1

        $Response = $PingResult -join "`n"

        if ($Response -match '(?i)\bTTL\s*=\s*\d+') {
            return $true
        }
    }

    return $false
}

# -------------------- CHANGE ETHERNET METRIC ----------------

function Set-EthernetMetric {
    param(
        [int]$Metric
    )

    try {
        Set-NetIPInterface `
            -InterfaceIndex $script:EthernetIndex `
            -AddressFamily IPv4 `
            -AutomaticMetric Disabled `
            -InterfaceMetric $Metric `
            -ErrorAction Stop

        return $true
    }
    catch {
        $script:ErrorCount++

        Write-Log "Failed to change Ethernet metric to $Metric. Error: $_" "ERROR" -SaveStats
        return $false
    }
}

# -------------------- SHOW NETWORK METRICS -------------------

function Show-Metrics {

    $Interfaces = Get-NetIPInterface `
        -AddressFamily IPv4 `
        -ErrorAction SilentlyContinue

    foreach ($Interface in $Interfaces) {

        Write-Log (
            "Interface: {0} | Index: {1} | Metric: {2}" -f
            $Interface.InterfaceAlias,
            $Interface.InterfaceIndex,
            $Interface.InterfaceMetric
        )
    }
}

# -------------------- TOAST MODULE ------------------------

# -------------------- CONFIGURATION -------------------------

$AppName = "InternetFailover"
$AppID = "InternetFailover"

$ToastTitle = "InternetFailover v$ScriptVersion"

$ToastGreenMessage1 = "Status: Internet Restored"
$ToastGreenMessage2 = "Primary connection restored"

$ToastRedMessage1 = "Status: Internet Unavailable"
$ToastRedMessage2 = "Switched to backup connection"

# -------------------- REGISTRATION PATHS --------------------

$StartMenu = Join-Path $env:APPDATA `
    "Microsoft\Windows\Start Menu\Programs"

$ShortcutPath = Join-Path $StartMenu "$AppName.lnk"
$PowerShellExe = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"

# -------------------- APP USER MODEL ID ---------------------

$RegistrationSource = @"
using System;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;

namespace InternetFailoverRegistration
{
[StructLayout(LayoutKind.Sequential)]
public struct PROPERTYKEY
{
    public Guid fmtid;
    public uint pid;
}

[StructLayout(LayoutKind.Sequential)]
public struct PROPVARIANT
{
    public ushort vt;
    public ushort wReserved1;
    public ushort wReserved2;
    public ushort wReserved3;
    public IntPtr p;
    public IntPtr p2;
}

[ComImport]
[Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99")]
[InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
public interface IPropertyStore
{
    [PreserveSig]
    int GetCount(out uint count);

    [PreserveSig]
    int GetAt(uint index, out PROPERTYKEY key);

    [PreserveSig]
    int GetValue(ref PROPERTYKEY key, out PROPVARIANT value);

    [PreserveSig]
    int SetValue(ref PROPERTYKEY key, ref PROPVARIANT value);

    [PreserveSig]
    int Commit();
}

public static class ShortcutRegistration
{
    private static readonly Guid ShellLinkCLSID =
        new Guid("00021401-0000-0000-C000-000000000046");

    private static PROPERTYKEY AppUserModelIDKey =
        new PROPERTYKEY
        {
            fmtid = new Guid(
                "9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3"
            ),
            pid = 5
        };

    [DllImport("ole32.dll")]
    private static extern int PropVariantClear(
        ref PROPVARIANT value
    );

    public static void SetAppID(
        string shortcutPath,
        string appID
    )
    {
        object shellLink = Activator.CreateInstance(
            Type.GetTypeFromCLSID(ShellLinkCLSID)
        );

        try
        {
            IPersistFile persist = (IPersistFile)shellLink;

            persist.Load(shortcutPath, 2);

            IPropertyStore store = (IPropertyStore)shellLink;

            PROPVARIANT value = new PROPVARIANT
            {
                vt = 31,
                p = Marshal.StringToCoTaskMemUni(appID)
            };

            try
            {
                Marshal.ThrowExceptionForHR(
                    store.SetValue(ref AppUserModelIDKey, ref value)
                );

                Marshal.ThrowExceptionForHR(
                    store.Commit()
                );

                persist.Save(shortcutPath, true);
            }
            finally
            {
                PropVariantClear(ref value);
            }
        }
        finally
        {
            Marshal.ReleaseComObject(shellLink);
        }
    }

    public static string GetAppID(string shortcutPath)
    {
        object shellLink = Activator.CreateInstance(
            Type.GetTypeFromCLSID(ShellLinkCLSID)
        );

        try
        {
            IPersistFile persist = (IPersistFile)shellLink;

            persist.Load(shortcutPath, 0);

            IPropertyStore store = (IPropertyStore)shellLink;

            PROPVARIANT value = new PROPVARIANT();

            Marshal.ThrowExceptionForHR(
                store.GetValue(ref AppUserModelIDKey, out value)
            );

            try
            {
                if (value.vt != 31 || value.p == IntPtr.Zero)
                {
                    return null;
                }

                return Marshal.PtrToStringUni(value.p);
            }
            finally
            {
                PropVariantClear(ref value);
            }
        }
        finally
        {
            Marshal.ReleaseComObject(shellLink);
        }
    }
}
}
"@

# -------------------- REGISTER APPLICATION ------------------

function Register-ToastApplication {
    param([switch]$Force)

    $NeedsRegistration = $true

    if (-not $Force -and (Test-Path $ShortcutPath)) {
        try {
            $RegisteredAppID = `
                [InternetFailoverRegistration.ShortcutRegistration]::GetAppID(
                $ShortcutPath
            )

            if ($RegisteredAppID -eq $AppID) {
                $NeedsRegistration = $false
            }
        }
        catch {
            $NeedsRegistration = $true
        }
    }

    if (-not $NeedsRegistration) {
        return $false
    }

    try {
        if (-not (Test-Path $StartMenu)) {
            New-Item -Path $StartMenu `
                -ItemType Directory -Force | Out-Null
        }

        $WshShell = New-Object -ComObject WScript.Shell
        $Shortcut = $WshShell.CreateShortcut($ShortcutPath)

        $Shortcut.TargetPath = $PowerShellExe
        $Shortcut.Arguments = '-NoProfile -WindowStyle Hidden -Command "exit"'
        $Shortcut.WorkingDirectory = $PSHOME
        $Shortcut.Description = $AppName
        $Shortcut.IconLocation = "$PowerShellExe,0"

        $Shortcut.Save()

        [InternetFailoverRegistration.ShortcutRegistration]::SetAppID(
            $ShortcutPath,
            $AppID
        )

        if (-not (Test-Path $ShortcutPath)) {
            throw "Shortcut not found after saving."
        }

        $RegisteredAppID = `
            [InternetFailoverRegistration.ShortcutRegistration]::GetAppID(
            $ShortcutPath
        )

        if ([string]::IsNullOrWhiteSpace($RegisteredAppID)) {
            throw "AppUserModelID is missing from the shortcut properties."
        }

        if ($RegisteredAppID -ne $AppID) {
            throw "AppUserModelID mismatch. Expected: '$AppID'; received: '$RegisteredAppID'."
        }

        return $true
    }
    catch {
        throw "InternetFailover registration failed: $($_.Exception.Message)"
    }
}

# -------------------- ICON FUNCTION -------------------------

function Save-ToastIcon {
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Base64,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$FileName
    )

    $Base64 = $Base64 -replace '\s', ''

    try {
        $Bytes = [Convert]::FromBase64String($Base64)
    }
    catch {
        throw "Invalid Base64 for $FileName : $($_.Exception.Message)"
    }

    if ($Bytes.Length -lt 8) {
        throw "File $FileName is too small to be a PNG."
    }

    $Signature = [BitConverter]::ToString($Bytes[0..7])

    if ($Signature -ne "89-50-4E-47-0D-0A-1A-0A") {
        throw "Data in $FileName is not a valid PNG."
    }

    $IconDirectory = $AssetDirectory

    [IO.Directory]::CreateDirectory($IconDirectory) | Out-Null

    $Path = Join-Path $IconDirectory $FileName

    # Check whether the existing file matches the Base64 data
    $WriteRequired = $true

    if ([IO.File]::Exists($Path)) {
        $ExistingBytes = [IO.File]::ReadAllBytes($Path)

        if ($ExistingBytes.Length -eq $Bytes.Length) {
            $WriteRequired = $false

            for ($i = 0; $i -lt $Bytes.Length; $i++) {
                if ($ExistingBytes[$i] -ne $Bytes[$i]) {
                    $WriteRequired = $true
                    break
                }
            }
        }
    }

    # Create or update only when necessary
    if ($WriteRequired) {
        [IO.File]::WriteAllBytes($Path, $Bytes)
    }

    return ([System.Uri]::new($Path)).AbsoluteUri
}

# -------------------- INSTALLATION FUNCTIONS ----------------

function Initialize-ToastResources {
    param([switch]$Force)
    $ErrorActionPreference = 'Stop'
    # -------------------- COMPILE C# -------------------------

    if (-not ("InternetFailoverRegistration.ShortcutRegistration" -as [type])) {
        Add-Type -TypeDefinition $RegistrationSource `
            -Language CSharp -ErrorAction Stop
    }

    # -------------------- INITIALIZE APPLICATION ------------

    $RegistrationPerformed = Register-ToastApplication -Force:$Force

    # -------------------- VALIDATE ICONS --------------------

    foreach ($Icon in @(
            @{ Name = "Green"; Data = $IconGreenBase64 },
            @{ Name = "Red"; Data = $IconRedBase64 },
            @{ Name = "Yellow"; Data = $IconYellowBase64 }
        )) {
        if ([string]::IsNullOrWhiteSpace($Icon.Data)) {
            throw "Base64 is not specified for the $($Icon.Name) icon. Fill in the corresponding variable."
        }
    }

    # -------------------- INITIALIZE ICONS ------------------

    $script:IconGreenUri = Save-ToastIcon `
        -Base64 $IconGreenBase64 `
        -FileName "InternetFailover-Green.png"

    $script:IconRedUri = Save-ToastIcon `
        -Base64 $IconRedBase64 `
        -FileName "InternetFailover-Red.png"

    $script:IconYellowUri = Save-ToastIcon `
        -Base64 $IconYellowBase64 `
        -FileName "InternetFailover-Yellow.png"

    return $RegistrationPerformed
}

function Initialize-ToastNotifier {
    $ErrorActionPreference = 'Stop'
    $script:ToastAvailable = $false
    $script:Notifier = $null

    [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null

    [Windows.UI.Notifications.ToastNotification, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null

    [Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] | Out-Null

    $script:Notifier = [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($AppID)

    if ($null -eq $script:Notifier) {
        throw "Failed to create Toast Notifier."
    }

    if ($script:Notifier.Setting -ne "Enabled") {
        throw "Toast notifications are unavailable: $($script:Notifier.Setting)"
    }

    # Initialization successful
    $script:ToastAvailable = $true
}

function Show-Toast {
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet("Green", "Red", "Yellow")]
        [string]$Type,

        [string]$Title = $ToastTitle,

        [string]$Message1,

        [string]$Message2
    )

    if (-not $script:ToastAvailable) {
        return
    }

    try {
        switch ($Type) {
            "Green" {
                $IconUri = $IconGreenUri

                if (-not $Message1) {
                    $Message1 = $ToastGreenMessage1
                }

                if (-not $Message2) {
                    $Message2 = $ToastGreenMessage2
                }
            }

            "Red" {
                $IconUri = $IconRedUri

                if (-not $Message1) {
                    $Message1 = $ToastRedMessage1
                }

                if (-not $Message2) {
                    $Message2 = $ToastRedMessage2
                }
            }

            "Yellow" {
                $IconUri = $IconYellowUri

                if (-not $Message1) {
                    $Message1 = "Informational notification"
                }
            }
        }

        $SafeTitle = [System.Security.SecurityElement]::Escape($Title)
        $SafeMessage1 = [System.Security.SecurityElement]::Escape($Message1)
        $SafeMessage2 = [System.Security.SecurityElement]::Escape($Message2)

        $Xml = @"
<toast duration="long">
    <visual>
        <binding template="ToastGeneric">
            <image placement="appLogoOverride" src="$IconUri"/>
            <text>$SafeTitle</text>
            <text>$SafeMessage1</text>
            <text>$SafeMessage2</text>
        </binding>
    </visual>
</toast>
"@

        $ToastXml = New-Object Windows.Data.Xml.Dom.XmlDocument
        $ToastXml.LoadXml($Xml)

        $Toast = [Windows.UI.Notifications.ToastNotification]::new($ToastXml)

        $script:Notifier.Show($Toast)
    }
    catch {
        if ($Install -or $Uninstall) {
            Write-Warning "Toast notification failed: $($_.Exception.Message)"
        }
        else {
            Write-Log "Toast notification failed: $($_.Exception.Message)" "WARNING"
        }
    }
}

function Test-Administrator {
    $Identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $Principal = New-Object Security.Principal.WindowsPrincipal($Identity)
    return $Principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Register-FailoverTask {
    $User = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $ConHostExe = Join-Path $env:SystemRoot "System32\conhost.exe"
    $Arguments = '--headless "{0}" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{1}"' -f $PowerShellExe, $InstalledScript
    $Action = New-ScheduledTaskAction -Execute $ConHostExe -Argument $Arguments -WorkingDirectory $InstallDirectory
    $Trigger = New-ScheduledTaskTrigger -AtLogOn -User $User
    $Principal = New-ScheduledTaskPrincipal -UserId $User -LogonType Interactive -RunLevel Highest
    $Settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    Register-ScheduledTask -TaskName $TaskName -Action $Action -Trigger $Trigger -Principal $Principal -Settings $Settings -Description 'InternetFailover network monitoring' -Force -ErrorAction Stop | Out-Null
}

function Enter-MaintenanceMutex {
    param($OperationMutex, $ExistingTask)
    $Owned = $false
    try {
        try {
            $Owned = $OperationMutex.WaitOne(0)
        }
        catch [System.Threading.AbandonedMutexException] {
            $Owned = $true
        }

        if (-not $Owned) {
            try {
                $StopEvent = [System.Threading.EventWaitHandle]::OpenExisting($StopEventName)
            }
            catch [System.Threading.WaitHandleCannotBeOpenedException] {
                throw 'The running version does not expose a shutdown signal. Stop it manually and retry.'
            }

            try {
                Write-Host 'Stopping InternetFailover monitoring...'
                $null = $StopEvent.Set()
                Write-Host 'Waiting for monitoring process to exit...'
                try {
                    $Owned = $OperationMutex.WaitOne(10000)
                }
                catch [System.Threading.AbandonedMutexException] {
                    $Owned = $true
                }
            }
            finally {
                $StopEvent.Dispose()
            }

            if (-not $Owned) {
                throw 'Monitoring did not acknowledge the shutdown signal within the safety timeout.'
            }
        }

        # The mutex protects files; the task must also finish before it is replaced.
        if ($ExistingTask -and $ExistingTask.State -eq 'Running') {
            $ShutdownDeadline = [DateTime]::UtcNow.AddSeconds(10)
            do {
                $Task = Get-ScheduledTask -TaskName $TaskName -TaskPath '\' -ErrorAction Stop
                if ($Task.State -ne 'Running') { break }
                if ([DateTime]::UtcNow -ge $ShutdownDeadline) {
                    throw 'Monitoring released the mutex, but the scheduled task did not finish.'
                }
                Start-Sleep -Milliseconds 100
            } while ($true)
        }

        return $true
    }
    catch {
        if ($Owned) { $OperationMutex.ReleaseMutex() }
        throw
    }
}

function Install-InternetFailover {
    $ErrorActionPreference = 'Stop'

    if (-not (Test-Administrator)) {
        throw 'Run PowerShell as administrator under the Windows account that will use InternetFailover.'
    }

    $ExistingTask = Get-ScheduledTask -TaskName $TaskName -TaskPath '\' -ErrorAction SilentlyContinue
    $InstallMutex = New-Object System.Threading.Mutex($false, $MutexName)
    $Owned = $false
    try {
        $Owned = Enter-MaintenanceMutex -OperationMutex $InstallMutex -ExistingTask $ExistingTask

        [IO.Directory]::CreateDirectory($InstallDirectory) | Out-Null
        [IO.Directory]::CreateDirectory($DataDirectory) | Out-Null
        if ([IO.Path]::GetFullPath($PSCommandPath) -ne [IO.Path]::GetFullPath($InstalledScript)) {
            Copy-Item -LiteralPath $PSCommandPath -Destination $InstalledScript -Force -ErrorAction Stop
        }

        $RegistrationPerformed = Initialize-ToastResources -Force
        Register-FailoverTask
    }
    finally {
        if ($Owned) { $InstallMutex.ReleaseMutex() }
        $InstallMutex.Dispose()
    }

    Start-ScheduledTask -TaskName $TaskName -TaskPath '\' -ErrorAction Stop
    $Deadline = (Get-Date).AddSeconds(15)
    do {
        Start-Sleep -Milliseconds 500
        $Task = Get-ScheduledTask -TaskName $TaskName -TaskPath '\' -ErrorAction Stop
    } until ($Task.State -eq 'Running' -or (Get-Date) -ge $Deadline)

    if ($Task.State -ne 'Running') {
        throw 'Installation files and task were created, but the monitoring task did not enter Running state.'
    }
    Write-Host "InternetFailover v$ScriptVersion installed. Monitoring task started." -ForegroundColor Green

    try {
        if ($RegistrationPerformed) {
            Start-Sleep -Seconds 5
        }

        Initialize-ToastNotifier

        Show-Toast -Type Yellow `
            -Message1 "Status: Installation Successful" `
            -Message2 "Monitoring started"
    }
    catch {
        Write-Warning "Toast initialization failed: $($_.Exception.Message)"
    }
}

function Uninstall-InternetFailover {
    $ErrorActionPreference = 'Stop'
    if (-not (Test-Administrator)) {
        throw 'Run PowerShell as administrator under the Windows account that will use InternetFailover.'
    }

    $ExistingTask = Get-ScheduledTask -TaskName $TaskName -TaskPath '\' -ErrorAction SilentlyContinue
    $OperationMutex = New-Object System.Threading.Mutex($false, $MutexName)
    $Owned = $false
    try {
        $Owned = Enter-MaintenanceMutex -OperationMutex $OperationMutex -ExistingTask $ExistingTask
        $LocalDirectory = Split-Path -Parent $AssetDirectory
        $HasInstallation = $ExistingTask -or (Test-Path -LiteralPath $InstallDirectory) -or (Test-Path -LiteralPath $LocalDirectory) -or (Test-Path -LiteralPath $ShortcutPath)
        if (-not $HasInstallation) {
            Write-Host 'InternetFailover is not installed.'
            return
        }

        if ($ExistingTask) {
            Unregister-ScheduledTask -TaskName $TaskName -TaskPath '\' -Confirm:$false -ErrorAction Stop
        }

        $Ethernet = Get-NetIPInterface -AddressFamily IPv4 -ErrorAction Stop |
            Where-Object { $_.InterfaceAlias -eq $InterfaceEthernet }
        if (-not $Ethernet) {
            throw 'Ethernet interface not found. Network settings could not be restored.'
        }
        Set-NetIPInterface -InterfaceIndex $Ethernet.InterfaceIndex -AddressFamily IPv4 -AutomaticMetric Disabled -InterfaceMetric $PrimaryMetric -ErrorAction Stop
        Set-NetIPInterface -InterfaceIndex $Ethernet.InterfaceIndex -AddressFamily IPv4 -AutomaticMetric Enabled -ErrorAction Stop

        if (Test-Path -LiteralPath $InstallDirectory) {
            Remove-Item -LiteralPath $InstallDirectory -Recurse -Force -ErrorAction Stop
        }

        try {
            $YellowIconPath = Join-Path $AssetDirectory 'InternetFailover-Yellow.png'
            if ((Test-Path -LiteralPath $ShortcutPath) -and (Test-Path -LiteralPath $YellowIconPath)) {
                $script:IconYellowUri = ([System.Uri]::new($YellowIconPath)).AbsoluteUri
                Initialize-ToastNotifier
                Show-Toast -Type Yellow -Message1 'Status: Uninstallation Successful' -Message2 'Application removed'
                Start-Sleep -Seconds 1
            }
        }
        catch {
            Write-Warning "Toast notification unavailable: $($_.Exception.Message)"
        }

        if (Test-Path -LiteralPath $ShortcutPath) {
            Remove-Item -LiteralPath $ShortcutPath -Force -ErrorAction Stop
        }
        if (Test-Path -LiteralPath $LocalDirectory) {
            Remove-Item -LiteralPath $LocalDirectory -Recurse -Force -ErrorAction Stop
        }
        Write-Host 'InternetFailover successfully uninstalled.' -ForegroundColor Green
    }
    finally {
        if ($Owned) { $OperationMutex.ReleaseMutex() }
        $OperationMutex.Dispose()
    }
}

# -------------------- PARAMETER DISPATCH ---------------------

if ($Install -and $Uninstall) {
    Write-Host 'Specify only one maintenance parameter.' -ForegroundColor Red
    exit 1
}

if ($Install -or $Uninstall) {
    $Operation = if ($Install) { 'Installation' } else { 'Uninstallation' }
    try {
        if ($Install) { Install-InternetFailover } else { Uninstall-InternetFailover }
        exit 0
    }
    catch {
        $InstallationError = $_.Exception.Message
        Write-Host "$Operation failed: $InstallationError" -ForegroundColor Red
        try {
            # Do not create installation resources just to report a failure.
            $RedIconPath = Join-Path $AssetDirectory 'InternetFailover-Red.png'
            if ((Test-Path -LiteralPath $ShortcutPath) -and (Test-Path -LiteralPath $RedIconPath)) {
                $script:IconRedUri = ([System.Uri]::new($RedIconPath)).AbsoluteUri
                Initialize-ToastNotifier
                Show-Toast -Type Red -Message1 "Status: $Operation Failed" -Message2 $InstallationError
            }
        }
        catch {
            Write-Warning "Toast notification unavailable: $($_.Exception.Message)"
        }
        exit 1
    }
}

# -------------------- MUTEX ----------------------------------

$Mutex = New-Object System.Threading.Mutex($false, $MutexName)

$MutexOwned = $false
$LogInitialized = $false
$MonitorStopEvent = $null

# -------------------- MAIN -----------------------------------

try {

    # Prevent multiple script instances

    try {
        $MutexOwned = $Mutex.WaitOne(0)
    }
    catch [System.Threading.AbandonedMutexException] {
        $MutexOwned = $true
    }

    if (-not $MutexOwned) {

        Write-Host "InternetFailover is already running." -ForegroundColor Yellow

        return
    }

    $MonitorStopEvent = [System.Threading.EventWaitHandle]::new(
        $false, [System.Threading.EventResetMode]::ManualReset, $StopEventName
    )
    $null = $MonitorStopEvent.Reset()

    # Initialize log after acquiring mutex

    if (-not (Initialize-Storage)) {
        throw "Unable to initialize logging."
    }

    $LogInitialized = $true

    $script:StartTime = Get-Date

    Write-Log "InternetFailover v$ScriptVersion started." "SUCCESS" -SaveStats

    # -------------------- INITIALIZE TOAST MODULE ---------------

    $script:ToastAvailable = $false
    $RegistrationPerformed = $false

    try {
        $RegistrationPerformed = Initialize-ToastResources

        if ($RegistrationPerformed) {
            if ($MonitorStopEvent.WaitOne([TimeSpan]::FromSeconds(5))) { return }
        }

        Initialize-ToastNotifier
    }
    catch {
        $script:ToastAvailable = $false
        Write-Log "Toast initialization failed: $($_.Exception.Message)" "WARNING"
    }

    # -------------------- REGISTRATION NOTIFICATION -------------

    if ($RegistrationPerformed -and $script:ToastAvailable) {
        Show-Toast -Type Yellow `
            -Message1 "Status: Application Registered" `
            -Message2 "Toast notifications enabled"
    }

    # -------------------- ETHERNET STARTUP -------------------

    # Initialize Ethernet and cache its parameters

    $WaitingForEthernet = $true
    $Ethernet = $null

    while (-not $Ethernet) {
        if ($MonitorStopEvent.WaitOne(0)) { return }

        $Ethernet = Initialize-Ethernet

        if (-not $Ethernet) {

            if ($WaitingForEthernet) {
                Write-Log "Waiting for Ethernet adapter and IPv4 address..." "WARNING"
                $WaitingForEthernet = $false
            }

            if ($MonitorStopEvent.WaitOne([TimeSpan]::FromSeconds($AdapterRetryInterval))) { return }
        }
    }

    $script:EthernetIP = $Ethernet.IPv4
    $script:EthernetIndex = $Ethernet.InterfaceIndex

    Write-Log "Ethernet initialized. IP: $script:EthernetIP | Index: $script:EthernetIndex" "SUCCESS"

    Show-Metrics

    # Determine initial mode by checking actual Ethernet connectivity

    $CurrentMetric = (
        Get-NetIPInterface `
            -InterfaceIndex $script:EthernetIndex `
            -AddressFamily IPv4 `
            -ErrorAction Stop
    ).InterfaceMetric

    Write-Log "Current Ethernet metric: $CurrentMetric"

    $FailureCount = 0
    $SuccessCount = 0
    $Mode = $null

    while (-not $Mode) {
        if ($MonitorStopEvent.WaitOne(0)) { return }

        # Refresh adapter parameters if available
        $Ethernet = Initialize-Ethernet

        if ($Ethernet) {
            $script:EthernetIP = $Ethernet.IPv4
            $script:EthernetIndex = $Ethernet.InterfaceIndex
            $PrimaryAvailable = Test-PrimaryInternet
        }
        else {
            $PrimaryAvailable = $false
        }

        if ($PrimaryAvailable) {
            $SuccessCount++
            $FailureCount = 0

            if ($SuccessCount -ge $SuccessThreshold) {
                $Mode = "PRIMARY"
                $RequiredMetric = $PrimaryMetric
            }
        }
        else {
            $FailureCount++
            $SuccessCount = 0

            if ($FailureCount -ge $FailureThreshold) {
                $Mode = "BACKUP"
                $RequiredMetric = $BackupMetric
            }
        }

        if (-not $Mode) {
            if ($MonitorStopEvent.WaitOne([TimeSpan]::FromSeconds($PrimaryCheckInterval))) { return }
        }
    }

    # Apply the required metric only when it differs
    while ($true) {
        if ($MonitorStopEvent.WaitOne(0)) { return }

        $Ethernet = Initialize-Ethernet

        if (-not $Ethernet) {
            Write-Log "Waiting for Ethernet adapter to apply initial metric..." "WARNING"
            if ($MonitorStopEvent.WaitOne([TimeSpan]::FromSeconds($AdapterRetryInterval))) { return }
            continue
        }

        $script:EthernetIP = $Ethernet.IPv4
        $script:EthernetIndex = $Ethernet.InterfaceIndex

        try {
            $CurrentMetric = (
                Get-NetIPInterface `
                    -InterfaceIndex $script:EthernetIndex `
                    -AddressFamily IPv4 `
                    -ErrorAction Stop
            ).InterfaceMetric
        }
        catch {
            $script:ErrorCount++
            Write-Log "Failed to read Ethernet metric: $_" "ERROR" -SaveStats
            if ($MonitorStopEvent.WaitOne([TimeSpan]::FromSeconds($AdapterRetryInterval))) { return }
            continue
        }

        if ($CurrentMetric -eq $RequiredMetric) {
            break
        }

        if (Set-EthernetMetric -Metric $RequiredMetric) {
            Write-Log "Ethernet metric changed: $CurrentMetric -> $RequiredMetric" "WARNING"
            break
        }

        if ($MonitorStopEvent.WaitOne([TimeSpan]::FromSeconds($AdapterRetryInterval))) { return }
    }

    # Initialize mode statistics
    $script:CurrentMode = $Mode
    $script:ModeStartTime = Get-Date

    if ($Mode -eq "PRIMARY") {
        Write-Log "Initial mode: PRIMARY. Ethernet metric: $RequiredMetric" "SUCCESS" -SaveStats
    }
    else {
        Write-Log "Initial mode: BACKUP. Ethernet metric: $RequiredMetric" "WARNING" -SaveStats
    }

    # Initialize counters and state
    $FailureCount = 0
    $SuccessCount = 0
    $AdapterWasUnavailable = $false
    $BackupMetricPending = $false

    # -------------------- MAIN LOOP ---------------------------

    while ($true) {
        if ($MonitorStopEvent.WaitOne(0)) { return }

        # Select check interval

        if ($Mode -eq "PRIMARY") {
            if ($MonitorStopEvent.WaitOne([TimeSpan]::FromSeconds($PrimaryCheckInterval))) { return }
        }
        else {
            if ($MonitorStopEvent.WaitOne([TimeSpan]::FromSeconds($BackupCheckInterval))) { return }
        }

        Save-StatisticsIfDue

        # Check whether adapter exists through .NET

        $Adapter = Get-EthernetAdapter

        if (-not $Adapter) {

            if (-not $AdapterWasUnavailable) {

                Write-Log "Ethernet adapter is unavailable." "WARNING"

                $AdapterWasUnavailable = $true
            }

            if ($Mode -eq "PRIMARY") {

                $FailureCount++

                if ($FailureCount -ge $FailureThreshold) {

                    Write-Log "Primary connection lost: Ethernet adapter unavailable." "ERROR"

                    Set-StatisticsMode -NewMode "BACKUP"

                    $Mode = "BACKUP"

                    $FailureCount = 0
                    $SuccessCount = 0

                    $BackupMetricPending = $true

                    Write-Log "Switched to BACKUP mode. Waiting for Ethernet adapter." "WARNING" -SaveStats

                    Show-Toast -Type Red
                }
            }

            continue
        }

        # Refresh cached parameters only after adapter recovery

        if ($AdapterWasUnavailable) {

            $Ethernet = Initialize-Ethernet

            if (-not $Ethernet) {
                continue
            }

            $script:EthernetIP = $Ethernet.IPv4
            $script:EthernetIndex = $Ethernet.InterfaceIndex

            Write-Log "Ethernet adapter restored. IP: $script:EthernetIP | Index: $script:EthernetIndex" "SUCCESS"

            $AdapterWasUnavailable = $false

            if ($Mode -eq "BACKUP") {
                $BackupMetricPending = $true
            }
        }

        # Apply backup metric when necessary

        if ($Mode -eq "BACKUP" -and $BackupMetricPending) {

            if (Set-EthernetMetric -Metric $BackupMetric) {

                $BackupMetricPending = $false

                Write-Log "Ethernet metric set to $BackupMetric." "SUCCESS"
            }
        }

        # Check primary internet connection

        $PrimaryAvailable = Test-PrimaryInternet

        # -------------------- PRIMARY MODE --------------------

        if ($Mode -eq "PRIMARY") {

            if ($PrimaryAvailable) {

                $FailureCount = 0
            }
            else {

                $FailureCount++

                if ($FailureCount -ge $FailureThreshold) {

                    Write-Log "Primary internet connection lost." "ERROR"

                    if (Set-EthernetMetric -Metric $BackupMetric) {

                        Set-StatisticsMode -NewMode "BACKUP"

                        $Mode = "BACKUP"

                        $FailureCount = 0
                        $SuccessCount = 0

                        $BackupMetricPending = $false

                        Write-Log "Switched to BACKUP mode. Ethernet metric: $BackupMetric" "SUCCESS" -SaveStats

                        Show-Toast -Type Red
                    }
                    else {

                        $FailureCount = 0
                    }
                }
            }
        }

        # -------------------- BACKUP MODE ---------------------

        elseif ($Mode -eq "BACKUP") {

            if ($PrimaryAvailable) {

                $SuccessCount++

                if ($SuccessCount -ge $SuccessThreshold) {

                    if (Set-EthernetMetric -Metric $PrimaryMetric) {

                        Set-StatisticsMode -NewMode "PRIMARY"

                        $Mode = "PRIMARY"

                        $FailureCount = 0
                        $SuccessCount = 0

                        $BackupMetricPending = $false

                        Write-Log "Primary internet connection restored." "SUCCESS"

                        Write-Log "Switched to PRIMARY mode. Ethernet metric: $PrimaryMetric" "SUCCESS" -SaveStats

                        Show-Toast -Type Green
                    }
                    else {

                        $SuccessCount = 0
                    }
                }
            }
            else {

                $SuccessCount = 0
            }
        }
    }
}

# -------------------- ERROR HANDLING -------------------------

catch {

    $script:ErrorCount++

    if ($LogInitialized) {

        Write-Log "Fatal error: $_" "ERROR" -SaveStats
    }
    else {

        Write-Host "Fatal error: $_" -ForegroundColor Red
    }
}

# -------------------- CLEANUP --------------------------------

finally {

    if ($MutexOwned) {

        if ($LogInitialized) {

            Write-Log "InternetFailover stopped." "WARNING" -SaveStats
        }

        if ($null -ne $MonitorStopEvent) { $MonitorStopEvent.Dispose() }
        $Mutex.ReleaseMutex()
    }

    $Mutex.Dispose()
}
