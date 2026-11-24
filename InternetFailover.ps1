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
iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAACXBIWXMAAAsTAAALEwEAmpwYAAAFyWlUWHRYTUw6Y29tLmFkb2JlLnhtcAAAAAAAPD94cGFja2V0IGJlZ2luPSLvu78iIGlkPSJXNU0wTXBDZWhpSHpyZVN6TlRjemtjOWQiPz4gPHg6eG1wbWV0YSB4bWxuczp4PSJhZG9iZTpuczptZXRhLyIgeDp4bXB0az0iQWRvYmUgWE1QIENvcmUgOS4xLWMwMDEgNzkuMTQ2Mjg5OSwgMjAyMy8wNi8yNS0yMDowMTo1NSAgICAgICAgIj4gPHJkZjpSREYgeG1sbnM6cmRmPSJodHRwOi8vd3d3LnczLm9yZy8xOTk5LzAyLzIyLXJkZi1zeW50YXgtbnMjIj4gPHJkZjpEZXNjcmlwdGlvbiByZGY6YWJvdXQ9IiIgeG1sbnM6eG1wPSJodHRwOi8vbnMuYWRvYmUuY29tL3hhcC8xLjAvIiB4bWxuczpkYz0iaHR0cDovL3B1cmwub3JnL2RjL2VsZW1lbnRzLzEuMS8iIHhtbG5zOnBob3Rvc2hvcD0iaHR0cDovL25zLmFkb2JlLmNvbS9waG90b3Nob3AvMS4wLyIgeG1sbnM6eG1wTU09Imh0dHA6Ly9ucy5hZG9iZS5jb20veGFwLzEuMC9tbS8iIHhtbG5zOnN0RXZ0PSJodHRwOi8vbnMuYWRvYmUuY29tL3hhcC8xLjAvc1R5cGUvUmVzb3VyY2VFdmVudCMiIHhtcDpDcmVhdG9yVG9vbD0iQWRvYmUgUGhvdG9zaG9wIDI1LjEgKFdpbmRvd3MpIiB4bXA6Q3JlYXRlRGF0ZT0iMjAyNi0xMS0xNVQxMzo0MzoxMiswMjowMCIgeG1wOk1vZGlmeURhdGU9IjIwMjYtMTEtMTVUMTg6MzA6NDIrMDI6MDAiIHhtcDpNZXRhZGF0YURhdGU9IjIwMjYtMTEtMTVUMTg6MzA6NDIrMDI6MDAiIGRjOmZvcm1hdD0iaW1hZ2UvcG5nIiBwaG90b3Nob3A6Q29sb3JNb2RlPSIzIiB4bXBNTTpJbnN0YW5jZUlEPSJ4bXAuaWlkOjM0N2JlZTZlLWFiMWMtMWI0YS04M2U1LTEyMGJkOWRkNDhiYSIgeG1wTU06RG9jdW1lbnRJRD0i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
"@

$IconRedBase64 = @"
iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAACXBIWXMAAAsTAAALEwEAmpwYAAAFyWlUWHRYTUw6Y29tLmFkb2JlLnhtcAAAAAAAPD94cGFja2V0IGJlZ2luPSLvu78iIGlkPSJXNU0wTXBDZWhpSHpyZVN6TlRjemtjOWQiPz4gPHg6eG1wbWV0YSB4bWxuczp4PSJhZG9iZTpuczptZXRhLyIgeDp4bXB0az0iQWRvYmUgWE1QIENvcmUgOS4xLWMwMDEgNzkuMTQ2Mjg5OSwgMjAyMy8wNi8yNS0yMDowMTo1NSAgICAgICAgIj4gPHJkZjpSREYgeG1sbnM6cmRmPSJodHRwOi8vd3d3LnczLm9yZy8xOTk5LzAyLzIyLXJkZi1zeW50YXgtbnMjIj4gPHJkZjpEZXNjcmlwdGlvbiByZGY6YWJvdXQ9IiIgeG1sbnM6eG1wPSJodHRwOi8vbnMuYWRvYmUuY29tL3hhcC8xLjAvIiB4bWxuczpkYz0iaHR0cDovL3B1cmwub3JnL2RjL2VsZW1lbnRzLzEuMS8iIHhtbG5zOnBob3Rvc2hvcD0iaHR0cDovL25zLmFkb2JlLmNvbS9waG90b3Nob3AvMS4wLyIgeG1sbnM6eG1wTU09Imh0dHA6Ly9ucy5hZG9iZS5jb20veGFwLzEuMC9tbS8iIHhtbG5zOnN0RXZ0PSJodHRwOi8vbnMuYWRvYmUuY29tL3hhcC8xLjAvc1R5cGUvUmVzb3VyY2VFdmVudCMiIHhtcDpDcmVhdG9yVG9vbD0iQWRvYmUgUGhvdG9zaG9wIDI1LjEgKFdpbmRvd3MpIiB4bXA6Q3JlYXRlRGF0ZT0iMjAyNi0xMS0xNVQxMzo0MzoxMiswMjowMCIgeG1wOk1vZGlmeURhdGU9IjIwMjYtMTEtMTVUMTg6MTU6NTArMDI6MDAiIHhtcDpNZXRhZGF0YURhdGU9IjIwMjYtMTEtMTVUMTg6MTU6NTArMDI6MDAiIGRjOmZvcm1hdD0iaW1hZ2UvcG5nIiBwaG90b3Nob3A6Q29sb3JNb2RlPSIzIiB4bXBNTTpJbnN0YW5jZUlEPSJ4bXAuaWlkOmFiNWMwOGU3LWVlZDgtYTA0OC1iYTkyLTJmMzQxNDY1YjY0MyIgeG1wTU06RG9jdW1lbnRJRD0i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
"@

$IconYellowBase64 = @"
iVBORw0KGgoAAAANSUhEUgAAAGAAAABgCAYAAADimHc4AAAACXBIWXMAAAsTAAALEwEAmpwYAAAFyWlUWHRYTUw6Y29tLmFkb2JlLnhtcAAAAAAAPD94cGFja2V0IGJlZ2luPSLvu78iIGlkPSJXNU0wTXBDZWhpSHpyZVN6TlRjemtjOWQiPz4gPHg6eG1wbWV0YSB4bWxuczp4PSJhZG9iZTpuczptZXRhLyIgeDp4bXB0az0iQWRvYmUgWE1QIENvcmUgOS4xLWMwMDEgNzkuMTQ2Mjg5OSwgMjAyMy8wNi8yNS0yMDowMTo1NSAgICAgICAgIj4gPHJkZjpSREYgeG1sbnM6cmRmPSJodHRwOi8vd3d3LnczLm9yZy8xOTk5LzAyLzIyLXJkZi1zeW50YXgtbnMjIj4gPHJkZjpEZXNjcmlwdGlvbiByZGY6YWJvdXQ9IiIgeG1sbnM6eG1wPSJodHRwOi8vbnMuYWRvYmUuY29tL3hhcC8xLjAvIiB4bWxuczpkYz0iaHR0cDovL3B1cmwub3JnL2RjL2VsZW1lbnRzLzEuMS8iIHhtbG5zOnBob3Rvc2hvcD0iaHR0cDovL25zLmFkb2JlLmNvbS9waG90b3Nob3AvMS4wLyIgeG1sbnM6eG1wTU09Imh0dHA6Ly9ucy5hZG9iZS5jb20veGFwLzEuMC9tbS8iIHhtbG5zOnN0RXZ0PSJodHRwOi8vbnMuYWRvYmUuY29tL3hhcC8xLjAvc1R5cGUvUmVzb3VyY2VFdmVudCMiIHhtcDpDcmVhdG9yVG9vbD0iQWRvYmUgUGhvdG9zaG9wIDI1LjEgKFdpbmRvd3MpIiB4bXA6Q3JlYXRlRGF0ZT0iMjAyNi0xMS0xNVQxMzo0MzoxMiswMjowMCIgeG1wOk1vZGlmeURhdGU9IjIwMjYtMTEtMTVUMTg6NDM6NTMrMDI6MDAiIHhtcDpNZXRhZGF0YURhdGU9IjIwMjYtMTEtMTVUMTg6NDM6NTMrMDI6MDAiIGRjOmZvcm1hdD0iaW1hZ2UvcG5nIiBwaG90b3Nob3A6Q29sb3JNb2RlPSIzIiB4bXBNTTpJbnN0YW5jZUlEPSJ4bXAuaWlkOjU2YmMwNWYwLTRlYWItNDA0My04M2NhLTc1OThjNTYyZWRmZCIgeG1wTU06RG9jdW1lbnRJRD0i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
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

$ToastTitle = "InternetFailover"

$ToastGreenMessage1 = "Status: Ethernet Online"
$ToastGreenMessage2 = "Primary channel restored"

$ToastRedMessage1 = "Status: Ethernet Offline"
$ToastRedMessage2 = "Backup channel activated"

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
            <image placement="appLogoOverride" hint-crop="circle" src="$IconUri"/>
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
            -Message2 "InternetFailover monitoring started"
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
                Show-Toast -Type Yellow -Message1 'Status: Uninstalled' -Message2 'InternetFailover has been successfully uninstalled.'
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
            -Message2 "Toast notifications are now enabled"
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
