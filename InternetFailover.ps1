# ============================================================
# InternetFailover
# Primary: User-selected network adapter
# Backup: Any available alternative network connection
# ============================================================

param(
    [switch]$Install,
    [switch]$Uninstall,
    [switch]$Status,
    [switch]$Restart,
    [switch]$Config,
    [guid]$PrimaryAdapterGuid
)

# -------------------- SCRIPT INFORMATION ----------------------

$ScriptVersion = "1.0.1"

# -------------------- CONFIGURATION ---------------------------

# Application
$AppName = "InternetFailover"
$AppID = "InternetFailover"

# Network
$PrimaryMetric = 1
$BackupMetric = 9999

# Config
$ConfigDefinitions = [ordered]@{
    TestHosts = @{
        Default = @('1.1.1.1', '8.8.8.8')
        Type = 'IPv4List'
        MinCount = 1
        MaxCount = 3
        Unique = $true
        Description = 'IPv4 addresses for TCP connectivity checks'
        Allowed = '1-3 unique IPv4 addresses'
    }
    TcpPort = @{
        Default = 443
        Type = 'Integer'
        Min = 1
        Max = 65535
        Description = 'TCP connection port'
        Allowed = '1-65535'
    }
    TcpTimeout = @{
        Default = 1500
        Type = 'Integer'
        Min = 500
        Max = 5000
        Description = 'TCP connection timeout in milliseconds'
        Allowed = '500-5000'
    }
    PrimaryCheckInterval = @{
        Default = 10
        Type = 'Integer'
        Min = 5
        Max = 120
        Description = 'Check interval in PRIMARY mode (seconds)'
        Allowed = '5-120'
    }
    BackupCheckInterval = @{
        Default = 20
        Type = 'Integer'
        Min = 5
        Max = 120
        Description = 'Check interval in BACKUP mode (seconds)'
        Allowed = '5-120'
    }
    FailureThreshold = @{
        Default = 3
        Type = 'Integer'
        Min = 1
        Max = 5
        Description = 'Consecutive failures before switching to BACKUP'
        Allowed = '1-5'
    }
    SuccessThreshold = @{
        Default = 2
        Type = 'Integer'
        Min = 1
        Max = 5
        Description = 'Consecutive successes before returning to PRIMARY'
        Allowed = '1-5'
    }
}

foreach ($name in $ConfigDefinitions.Keys) {
    Set-Variable -Name $name -Value $ConfigDefinitions[$name].Default -Scope Script
}

$AdapterRetryInterval = 5
$ShutdownMargin = 15000

# Process synchronization
$MutexName = "Global\InternetFailoverMutex"
$StopEventName = "Global\InternetFailoverStopEvent"
$PrimaryModeEventName = "Global\InternetFailoverPrimaryMode"

# Installation
$InstallDirectory = Join-Path $env:ProgramFiles "InternetFailover"
$InstalledScript = Join-Path $InstallDirectory "InternetFailover.ps1"
$ConfigFilePath = Join-Path $InstallDirectory "config.psd1"
$TaskName = "InternetFailover"

# Registration
$StartMenu = Join-Path $env:APPDATA `
    "Microsoft\Windows\Start Menu\Programs"

$ShortcutPath = Join-Path $StartMenu "$AppName.lnk"
$PowerShellExe = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"

# Assets
$AssetDirectory = Join-Path $env:LOCALAPPDATA "InternetFailover\assets"
$LogoPath = Join-Path $AssetDirectory "logo-if.ico"

# Logging and statistics
$DataDirectory = Join-Path $env:LOCALAPPDATA "InternetFailover\logs"
$LogFile = Join-Path $DataDirectory "InternetFailover.log"
$PreviousLogFile = Join-Path $DataDirectory "InternetFailover.prev.log"
$StatisticsFile = Join-Path $DataDirectory "InternetFailover.stats.txt"
$PreviousStatisticsFile = Join-Path $DataDirectory "InternetFailover.prev.stats.txt"

$StatisticsSaveInterval = 3600  # Seconds; 0 = disable periodic saving

# Notifications
$ToastTitle = "InternetFailover v$ScriptVersion"

$ToastGreenMessage1 = "Primary connection restored"
$ToastGreenMessage2 = "Switched to PRIMARY mode"

$ToastRedMessage1 = "Primary connection unavailable"
$ToastRedMessage2 = "Switched to BACKUP mode"

# -------------------- ICON RESOURCES --------------------------

$IconGreenBase64 = '{{ICON_GREEN}}'
$IconRedBase64 = '{{ICON_RED}}'
$IconYellowBase64 = '{{ICON_YELLOW}}'
$LogoBase64 = '{{LOGO}}'

# -------------------- RUNTIME STATE ---------------------------

# Primary adapter
$script:PrimaryIP = $null
$script:PrimaryIndex = $null

# Monitoring session
$script:StartTime = $null

# Connection mode
$script:ModeStartTime = $null

# Mode duration
$script:PrimaryTime = [TimeSpan]::Zero
$script:BackupTime = [TimeSpan]::Zero

# Switch counters
$script:PrimarySwitchCount = 0
$script:BackupSwitchCount = 0

# Operation counters
$script:ErrorCount = 0
$script:TcpRequestCount = 0

# Statistics persistence
$script:LastStatisticsSave = $null

# -------------------- CONFIG FUNCTIONS ------------------------

function Test-ConfigIPv4Address {
    param(
        [object]$Value
    )

    if ($Value -isnot [string]) {
        return $false
    }

    if ($Value -notmatch '^(?<A>0|[1-9][0-9]{0,2})\.(?<B>0|[1-9][0-9]{0,2})\.(?<C>0|[1-9][0-9]{0,2})\.(?<D>0|[1-9][0-9]{0,2})$') {
        return $false
    }

    $Octets = @(
        [int]$Matches.A
        [int]$Matches.B
        [int]$Matches.C
        [int]$Matches.D
    )

    if ($Octets | Where-Object { $_ -gt 255 }) {
        return $false
    }

    if ($Value -eq '0.0.0.0' -or
        $Octets[0] -eq 127 -or
        ($Octets[0] -ge 224 -and $Octets[0] -le 239) -or
        $Value -eq '255.255.255.255') {
        return $false
    }

    return $true
}

function Test-ConfigIPv4List {
    param(
        [object]$Value,
        [hashtable]$Definition
    )

    if ($Value -isnot [array]) {
        return $false
    }

    if ($Value.Count -lt $Definition.MinCount -or
        $Value.Count -gt $Definition.MaxCount) {
        return $false
    }

    foreach ($Address in $Value) {
        if (-not (Test-ConfigIPv4Address -Value $Address)) {
            return $false
        }
    }

    if ($Definition.Unique) {
        $UniqueAddresses = @($Value | Select-Object -Unique)
        if ($UniqueAddresses.Count -ne $Value.Count) {
            return $false
        }
    }

    return $true
}

function Test-ConfigIntegerValue {
    param(
        [object]$Value,
        [hashtable]$Definition
    )

    if ($Value -isnot [byte] -and
        $Value -isnot [sbyte] -and
        $Value -isnot [int16] -and
        $Value -isnot [uint16] -and
        $Value -isnot [int32] -and
        $Value -isnot [uint32] -and
        $Value -isnot [int64] -and
        $Value -isnot [uint64]) {
        return $false
    }

    if ($Value -lt $Definition.Min -or
        $Value -gt $Definition.Max) {
        return $false
    }

    return $true
}

function Import-ConfigSettings {
    $ConfigSource = 'defaults (config.psd1 missing)'
    $LoadedConfig = $null

    if (Test-Path -LiteralPath $ConfigFilePath -PathType Leaf) {
        try {
            $LoadedConfig = Import-PowerShellDataFile `
                -Path $ConfigFilePath `
                -ErrorAction Stop

            if ($LoadedConfig -isnot [System.Collections.IDictionary]) {
                throw 'The configuration root must be a hashtable.'
            }

            $ConfigSource = 'config.psd1'
        }
        catch {
            Write-Log "Could not read config file; using all defaults. $($_.Exception.Message)" "WARNING"
            $LoadedConfig = $null
            $ConfigSource = 'defaults (invalid config.psd1)'
        }
    }

    if ($null -ne $LoadedConfig) {
        foreach ($Name in $LoadedConfig.Keys) {
            if (-not $ConfigDefinitions.Contains($Name)) {
                Write-Log "Unknown configuration key '$Name'; ignoring it." "WARNING"
            }
        }

        foreach ($Name in $ConfigDefinitions.Keys) {
            if (-not $LoadedConfig.Contains($Name)) {
                continue
            }

            $Definition = $ConfigDefinitions[$Name]
            $Value = $LoadedConfig[$Name]

            if ($Definition.Type -eq 'Integer') {
                $IsValid = Test-ConfigIntegerValue `
                    -Value $Value `
                    -Definition $Definition
            }
            else {
                $IsValid = Test-ConfigIPv4List `
                    -Value $Value `
                    -Definition $Definition
            }

            if (-not $IsValid) {
                if ($Definition.Type -eq 'IPv4List') {
                    $DefaultText = $Definition.Default -join ', '
                }
                else {
                    $DefaultText = [string]$Definition.Default
                }

                Write-Log "Invalid value for '$Name'; using default $DefaultText." "WARNING"
                continue
            }

            Set-Variable -Name $Name -Value $Value -Scope Script
        }
    }

    Write-Log "Configuration source: $ConfigSource"

    foreach ($Name in $ConfigDefinitions.Keys) {
        $Definition = $ConfigDefinitions[$Name]
        $EffectiveValue = (Get-Variable -Name $Name -Scope Script).Value

        if ($Definition.Type -eq 'IPv4List') {
            $EffectiveValue = @($EffectiveValue) -join ', '
        }

        Write-Log "Effective configuration: ${Name}=$EffectiveValue"
    }
}

function Ensure-ConfigFile {
    if (Test-Path -LiteralPath $ConfigFilePath -PathType Leaf) {
        return $true
    }

    try {
        $lines = @(
            '# InternetFailover configuration'
            '#'
            '# Uncomment a setting to override its default.'
            '# Comment it out to restore its default.'
            '# Delete this file or leave @{} to restore all defaults.'
            '# Restart monitoring to apply changes.'
            ''
            '@{'
        )

        foreach ($name in $ConfigDefinitions.Keys) {
            $definition = $ConfigDefinitions[$name]

            if ($definition.Type -eq 'IPv4List') {
                $defaultText = $definition.Default -join ', '
                $values = foreach ($address in $definition.Default) {
                    "'$address'"
                }
                $assignment = "@(" + ($values -join ', ') + ")"
            }
            else {
                $defaultText = [string]$definition.Default
                $assignment = $defaultText
            }

            $lines += "    # $($definition.Description)"
            $lines += "    # Default: $defaultText | Allowed: $($definition.Allowed)"
            $lines += "    # $name = $assignment"
            $lines += ''
        }

        $lines += '}'
        $content = ($lines -join "`r`n") + "`r`n"
        $encoding = New-Object System.Text.UTF8Encoding -ArgumentList $true
        [System.IO.File]::WriteAllText($ConfigFilePath, $content, $encoding)

        return $true
    }
    catch {
        Write-Warning "Could not create config file '$ConfigFilePath': $($_.Exception.Message)"
        return $false
    }
}

# -------------------- STORAGE FUNCTIONS -----------------------

function Initialize-Storage {
    try {
        [IO.Directory]::CreateDirectory($DataDirectory) | Out-Null
        # Rotate only after the mutex has been acquired.
        if (Test-Path -LiteralPath $LogFile -ErrorAction Stop) {
            Move-Item -LiteralPath $LogFile -Destination $PreviousLogFile -Force -ErrorAction Stop
        }
        if (Test-Path -LiteralPath $StatisticsFile -ErrorAction Stop) {
            Move-Item -LiteralPath $StatisticsFile -Destination $PreviousStatisticsFile -Force -ErrorAction Stop
        }

        Set-Content -LiteralPath $LogFile -Value "" -Encoding UTF8 -ErrorAction Stop
        return $true
    }
    catch {
        return $false
    }
}

# -------------------- LOGGING FUNCTIONS -----------------------

function Write-Log {
    param(
        [string]$Message,
        [string]$Level = "INFO",
        [switch]$SaveStats
    )

    $Time = Get-Date -Format "yyyy-MM-dd HH:mm:ss"

    $LogMessage = "[$Time] [$Level] $Message"

    try {
        Add-Content `
            -LiteralPath $LogFile `
            -Value $LogMessage `
            -Encoding UTF8 `
            -ErrorAction Stop
    }
    catch {
        # Logging failures must not interrupt monitoring.
    }

    if ($SaveStats -and $script:StartTime) {
        Save-Statistics
    }
}

# -------------------- STATISTICS FUNCTIONS --------------------

# Duration formatting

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

# State management

function Update-StatisticsTime {
    param(
        [datetime]$Now = (Get-Date)
    )

    if (-not $script:ModeStartTime) { return }
    $Elapsed = $Now - $script:ModeStartTime

    if ($script:Mode -eq "PRIMARY") {
        $script:PrimaryTime += $Elapsed
    }
    elseif ($script:Mode -eq "BACKUP") {
        $script:BackupTime += $Elapsed
    }

    $script:ModeStartTime = $Now
}

function Update-ModeStatistics {
    param(
        [string]$NewMode
    )

    Update-StatisticsTime

    if ($NewMode -eq "PRIMARY") {
        $script:PrimarySwitchCount++
    }
    elseif ($NewMode -eq "BACKUP") {
        $script:BackupSwitchCount++
    }
}

# Statistics persistence

function Save-Statistics {
    if (-not $script:StartTime) { return }

    $Now = Get-Date
    Update-StatisticsTime -Now $Now

    $TotalModeSeconds = ($script:PrimaryTime + $script:BackupTime).TotalSeconds

    $PrimaryPercent = 0
    $BackupPercent = 0

    # Calculate percentages only after more than one second of monitoring
    if ($TotalModeSeconds -gt 1) {
        $PrimaryPercent = [int][math]::Round(
            $script:PrimaryTime.TotalSeconds / $TotalModeSeconds * 100
        )
        $BackupPercent = 100 - $PrimaryPercent
    }

    $Switches = $script:PrimarySwitchCount + $script:BackupSwitchCount
    $Lines = @(
        "SessionStart=$($script:StartTime.ToString('dd.MM.yyyy HH:mm:ss'))"
        "TotalRuntime=$(Format-Duration ($Now - $script:StartTime))"
        "PrimaryTime=$(Format-Duration $script:PrimaryTime) ($PrimaryPercent%)"
        "BackupTime=$(Format-Duration $script:BackupTime) ($BackupPercent%)"
        "Switches=$Switches"
        "Errors=$script:ErrorCount"
        "TcpRequests=$script:TcpRequestCount"
    )

    try {
        Set-Content -LiteralPath $StatisticsFile -Value $Lines -Encoding UTF8 -ErrorAction Stop
        $script:LastStatisticsSave = $Now
    }
    catch {
        # Statistics write failures must not interrupt monitoring.
    }
}

function Save-StatisticsIfDue {
    if ($StatisticsSaveInterval -le 0 -or -not $script:StartTime) { return }
    if (-not $script:LastStatisticsSave -or
        ((Get-Date) - $script:LastStatisticsSave).TotalSeconds -ge $StatisticsSaveInterval) {
        Save-Statistics
    }
}

# -------------------- NETWORK FUNCTIONS -----------------------

# Primary adapter

function Get-PrimaryAdapter {
    param(
        [guid]$AdapterGuid = $PrimaryAdapterGuid
    )

    try {
        return [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() |
            Where-Object {
                [guid]$_.Id -eq $AdapterGuid
            } |
            Select-Object -First 1
    }
    catch {
        return $null
    }
}

function Initialize-PrimaryAdapter {

    param (
        $Adapter = (Get-PrimaryAdapter)
    )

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

        return [PSCustomObject]@{
            Name           = $Adapter.Name
            InterfaceGuid  = [guid]$Adapter.Id
            Description    = $Adapter.Description
            Status         = $Adapter.OperationalStatus
            InterfaceIndex = $IPv4Properties.Index
            IPv4           = if ($IPv4Address) {
                $IPv4Address.Address.IPAddressToString
            } else {
                $null
            }
            PrefixLength   = if ($IPv4Address) {
                $IPv4Address.PrefixLength
            } else {
                $null
            }
            MacAddress     = $Adapter.GetPhysicalAddress().ToString()
        }
    }
    catch {
        return $null
    }
}

function Update-PrimaryAdapterCache {
    param(
        $Adapter
    )

    $script:PrimaryIP = $Adapter.IPv4
    $script:PrimaryIndex = $Adapter.InterfaceIndex
}

# Internet connectivity

function Test-PrimaryInternet {

    if (-not $script:PrimaryIP -or -not $script:PrimaryIndex) {
        return $false
    }

    foreach ($HostAddress in $TestHosts) {

        $Socket = $null
        $WaitHandle = $null

        try {
            $Socket = [System.Net.Sockets.Socket]::new(
                [System.Net.Sockets.AddressFamily]::InterNetwork,
                [System.Net.Sockets.SocketType]::Stream,
                [System.Net.Sockets.ProtocolType]::Tcp
            )

            # IP_UNICAST_IF requires the interface index in network byte order.
            $Socket.SetSocketOption(
                [System.Net.Sockets.SocketOptionLevel]::IP,
                [System.Net.Sockets.SocketOptionName]31,
                [System.Net.IPAddress]::HostToNetworkOrder(
                    [int]$script:PrimaryIndex
                )
            )

            $Socket.Bind(
                [System.Net.IPEndPoint]::new(
                    [System.Net.IPAddress]::Parse($script:PrimaryIP), 0
                )
            )

            $script:TcpRequestCount++

            $Async = $Socket.BeginConnect(
                [System.Net.IPAddress]::Parse($HostAddress),
                $TcpPort, $null, $null
            )

            $WaitHandle = $Async.AsyncWaitHandle

            if ($WaitHandle.WaitOne($TcpTimeout)) {
                $Socket.EndConnect($Async)
                return $true
            }
        }
        catch {
            continue
        }
        finally {
            if ($Socket) {
                $Socket.Dispose()
            }

            if ($WaitHandle) {
                $WaitHandle.Dispose()
            }
        }
    }

    return $false
}

# Interface metrics

function Get-PrimaryMetric {
    return (
        Get-NetIPInterface `
            -InterfaceIndex $script:PrimaryIndex `
            -AddressFamily IPv4 `
            -ErrorAction Stop
    ).InterfaceMetric
}

function Set-PrimaryMetric {
    param(
        [int]$Metric
    )

    try {
        Set-NetIPInterface `
            -InterfaceIndex $script:PrimaryIndex `
            -AddressFamily IPv4 `
            -AutomaticMetric Disabled `
            -InterfaceMetric $Metric `
            -ErrorAction Stop

        return $true
    }
    catch {
        $script:ErrorCount++

        Write-Log "Failed to change primary adapter metric to $Metric. Error: $($_.Exception.Message)" "ERROR" -SaveStats
        return $false
    }
}

function Restore-AdapterMetric {
    param(
        [Parameter(Mandatory = $true)]
        [guid]$AdapterGuid
    )

    $Adapter = Get-AdapterByGuid -AdapterGuid $AdapterGuid

    if ($null -eq $Adapter) {
        Write-Warning "Primary adapter not found (GUID: $AdapterGuid). Network metric could not be restored."
        return
    }

    Set-NetIPInterface `
        -InterfaceIndex $Adapter.InterfaceIndex `
        -AddressFamily IPv4 `
        -AutomaticMetric Enabled `
        -ErrorAction Stop
}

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

# -------------------- TOAST NOTIFICATION FUNCTIONS ------------

# Application registration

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

function Test-ToastApplication {
    if (-not (Test-Path $ShortcutPath)) {
        return $false
    }

    try {
        $RegisteredAppID = `
            [InternetFailoverRegistration.ShortcutRegistration]::GetAppID(
            $ShortcutPath
        )

        $WshShell = New-Object -ComObject WScript.Shell
        $ExistingShortcut = $WshShell.CreateShortcut($ShortcutPath)

        return ($RegisteredAppID -eq $AppID -and
            $ExistingShortcut.IconLocation -eq "$LogoPath,0")
    }
    catch {
        return $false
    }
}

function Register-ToastApplication {
    param([switch]$Force)

    if (-not $Force -and (Test-ToastApplication)) {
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
        $Shortcut.IconLocation = "$LogoPath,0"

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

# Notification resources

function Assert-IconFormat {
    param(
        [byte[]]$Bytes,
        [string]$FileName
    )

    switch ([IO.Path]::GetExtension($FileName).ToLowerInvariant()) {
        ".png" {
            if ($Bytes.Length -lt 8 -or
                [BitConverter]::ToString($Bytes[0..7]) -ne "89-50-4E-47-0D-0A-1A-0A") {
                throw "Data in $FileName is not a valid PNG."
            }
        }
        ".ico" {
            if ($Bytes.Length -lt 6 -or
                [BitConverter]::ToString($Bytes[0..3]) -ne "00-00-01-00" -or
                [BitConverter]::ToUInt16($Bytes, 4) -eq 0) {
                throw "Data in $FileName is not a valid ICO."
            }
        }
        default {
            throw "Unsupported icon format: $FileName"
        }
    }
}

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

    Assert-IconFormat -Bytes $Bytes -FileName $FileName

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

    if ($WriteRequired) {
        [IO.File]::WriteAllBytes($Path, $Bytes)
    }

    return ([System.Uri]::new($Path)).AbsoluteUri
}

function Initialize-ToastResources {
    param([switch]$Force)
    $ErrorActionPreference = 'Stop'

    if (-not ("InternetFailoverRegistration.ShortcutRegistration" -as [type])) {
        Add-Type -TypeDefinition $RegistrationSource `
            -Language CSharp -ErrorAction Stop
    }

    # Application logo validation and registration

    if ([string]::IsNullOrWhiteSpace($LogoBase64)) {
        throw "Base64 is not specified for the application logo. Fill in LogoBase64."
    }

    # Initialize application logo before shortcut registration
    $null = Save-ToastIcon `
        -Base64 $LogoBase64 `
        -FileName "logo-if.ico"

    $RegistrationPerformed = Register-ToastApplication -Force:$Force

    # Icon validation

    foreach ($Icon in @(
            @{ Name = "Green"; Data = $IconGreenBase64 },
            @{ Name = "Red"; Data = $IconRedBase64 },
            @{ Name = "Yellow"; Data = $IconYellowBase64 }
        )) {
        if ([string]::IsNullOrWhiteSpace($Icon.Data)) {
            throw "Base64 is not specified for the $($Icon.Name) icon. Fill in the corresponding variable."
        }
    }

    # Icon initialization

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

# Notification delivery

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

    $setting = $script:Notifier.Setting

    # Allow the first notification when Windows has not initialized the notification setting yet.
    if ($null -ne $setting -and $setting -ne "Enabled") {
        throw "Toast notifications are unavailable: $setting"
    }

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

        $ToastXml = New-Object Windows.Data.Xml.Dom.XmlDocument -ErrorAction Stop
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

# -------------------- PRIMARY ADAPTER SELECTION ---------------

# Adapter discovery

function Get-PrimaryAdapterCandidates {
    Get-NetAdapter |
        Where-Object { $_.HardwareInterface -eq $true }
}

function Get-AdapterByGuid {
    param(
        [Parameter(Mandatory = $true)]
        [guid]$AdapterGuid
    )

    Get-NetAdapter -ErrorAction Stop |
        Where-Object {
            [guid]$_.InterfaceGuid -eq $AdapterGuid
        } |
        Select-Object -First 1
}

function Get-AdapterConnectionDetails {
    param (
        $Adapter
    )

    if ($Adapter.Status -ne 'Up') {
        return $Adapter.Status
    }

    $addresses = @(
        Get-NetIPAddress `
            -InterfaceIndex $Adapter.InterfaceIndex `
            -AddressFamily IPv4 `
            -ErrorAction SilentlyContinue |
            Select-Object -ExpandProperty IPAddress
    )

    if ($addresses.Count -gt 0) {
        return ($addresses -join ', ')
    }

    return "No IPv4 address"
}

# Adapter selection

function Get-RecommendedPrimaryAdapter {
    param (
        [array]$Candidates
    )

    # Get IPv4 default routes
    $routes = @(
        Get-NetRoute -AddressFamily IPv4 |
            Where-Object { $_.DestinationPrefix -eq '0.0.0.0/0' }
    )

    # Rank eligible adapters
    $ranked = @(
        foreach ($adapter in $Candidates) {
            if ($adapter.Status -ne 'Up') {
                continue
            }

            $route = $routes |
                Where-Object {
                    $_.InterfaceIndex -eq $adapter.InterfaceIndex
                } |
                Sort-Object { $_.RouteMetric + $_.InterfaceMetric } |
                Select-Object -First 1

            if (-not $route) {
                continue
            }

            [PSCustomObject]@{
                Name          = $adapter.Name
                InterfaceGuid = [guid]$adapter.InterfaceGuid
                IsPCI         = $adapter.PnPDeviceID -like 'PCI\*'
                TotalMetric   = $route.RouteMetric + $route.InterfaceMetric
            }
        }
    )

    # Prioritize PCI adapters, then lowest total metric
    $ranked = @(
        $ranked | Sort-Object `
            @{Expression = 'IsPCI'; Descending = $true},
            @{Expression = 'TotalMetric'; Descending = $false}
    )

    # Determine the recommended adapter
    if ($ranked.Count -eq 1) {
        return $ranked[0]
    }

    if ($ranked.Count -gt 1) {
        if (
            $ranked[0].IsPCI -ne $ranked[1].IsPCI -or
            $ranked[0].TotalMetric -ne $ranked[1].TotalMetric
        ) {
            return $ranked[0]
        }
    }

    return $null
}

function Select-PrimaryAdapter {
    param (
        [array]$Candidates,
        $Recommended,
        $CurrentGuid = $null
    )

    $defaultChoice = $null
    $currentChoice = $null
    $recommendedChoice = $null

    Write-Host "Select the primary network adapter:"
    Write-Host ""

    for ($i = 0; $i -lt $Candidates.Count; $i++) {
        $adapter = $Candidates[$i]
        $adapterGuid = [guid]$adapter.InterfaceGuid
        $label = ""

        if (
            $Recommended -and
            $adapterGuid -eq $Recommended.InterfaceGuid
        ) {
            $label += " (Recommended)"
            $recommendedChoice = $i + 1
        }

        if (
            $null -ne $CurrentGuid -and
            $adapterGuid -eq [guid]$CurrentGuid
        ) {
            $label += " (Current)"
            $currentChoice = $i + 1
        }

        $details = Get-AdapterConnectionDetails -Adapter $adapter

        Write-Host "[$($i + 1)] $($adapter.Name) - $details$label"
    }

    Write-Host "[0] Cancel"
    Write-Host ""

    # Determine the default choice
    if ($Candidates.Count -eq 1) {
        $defaultChoice = 1
    }
    elseif ($null -ne $currentChoice) {
        $defaultChoice = $currentChoice
    }
    elseif ($null -ne $recommendedChoice) {
        $defaultChoice = $recommendedChoice
    }

    # Build the input prompt
    $prompt = "Select an adapter"

    if ($null -ne $defaultChoice) {
        $prompt += " [$defaultChoice]"
    }

    # Read and validate user input
    while ($true) {
        $choice = Read-Host $prompt

        if (
            $choice -eq "" -and
            $null -ne $defaultChoice
        ) {
            $choice = [string]$defaultChoice
        }

        $number = 0

        if ([int]::TryParse($choice, [ref]$number)) {
            if ($number -eq 0) {
                Write-Host "Selection cancelled."
                return $null
            }

            if ($number -ge 1 -and $number -le $Candidates.Count) {
                return $Candidates[$number - 1]
            }
        }

        Write-Host "Invalid choice. Please enter a number between 0 and $($Candidates.Count)." -ForegroundColor Yellow
    }
}

# -------------------- CONSOLE UI FUNCTIONS --------------------

function Start-LoadingAnimation {
    param ([string]$Message)

    if ([Console]::IsOutputRedirected -or $Host.Name -ne 'ConsoleHost') {
        return $null
    }

    $Worker = $null

    try {
        $Worker = [PowerShell]::Create()

        [void]$Worker.AddScript({
            param ($Message)
            $Dots = 0
            while ($true) {
                [Console]::Write("`r" + $Message + ('.' * $Dots) + (' ' * (3 - $Dots)))
                $Dots = ($Dots + 1) % 4
                Start-Sleep -Milliseconds 500
            }
        }).AddArgument($Message)
        $Handle = $Worker.BeginInvoke()
        return @{ Worker = $Worker; Handle = $Handle; Message = $Message }
    }
    catch {
        if ($null -ne $Worker) {
            try {
                $Worker.Dispose()
            }
            catch {
                # Animation cleanup is non-critical.
            }
        }

        return $null
    }
}

function Stop-LoadingAnimation {
    param ($Animation)

    if ($null -eq $Animation) { return }

    try {
        $Animation.Worker.Stop()
    }
    catch {
        # Animation shutdown is non-critical.
    }

    try {
        $Animation.Worker.Dispose()
    }
    catch {
        # Animation cleanup is non-critical.
    }

    try {
        [Console]::Write("`r" + (' ' * ($Animation.Message.Length + 3)) + "`r")
    }
    catch {
        # Console cleanup is non-critical.
    }
}

function Show-MonitoringStatus {
    $Animation = Start-LoadingAnimation -Message "Checking monitoring status"

    try {
        $Monitoring = Get-MonitoringStatus

        if ($Monitoring.State -ne "Not installed") {
            $Version = Get-InstalledVersion
            $Adapter = Get-MonitoringAdapterInfo -Task $Monitoring.Task
        }
    }
    finally {
        Stop-LoadingAnimation -Animation $Animation
    }

    if ($Monitoring.State -eq "Not installed") {
        Write-Host "InternetFailover is not installed."
        return
    }

    $ProcessId = "N/A"
    $Mode = "N/A"
    $SessionStart = "N/A"
    $Runtime = "N/A"

    if ($Monitoring.State -eq "Running") {
        $Process = $Monitoring.MonitoringProcess
        $ProcessId = $Process.ProcessId
        $Mode = Get-MonitoringMode

        if ($Process.CreationDate) {
            $SessionStart = $Process.CreationDate.ToString("dd.MM.yyyy HH:mm:ss")
            $Runtime = Format-Duration ((Get-Date) - $Process.CreationDate)
        }
    }

    $StateColor = switch ($Monitoring.State) {
        "Running" { "Green" }
        "Stopped" { "Red" }
        default   { "Yellow" }
    }

    $ModeColor = switch ($Mode) {
        "PRIMARY" { "Green" }
        "BACKUP"  { "Red" }
        "Unknown" { "Yellow" }
        default   { "Gray" }
    }

    Write-Host "Monitoring:       " -NoNewline
    Write-Host $Monitoring.State -ForegroundColor $StateColor
    Write-Host "Version:          $Version"
    Write-Host "Process ID:       $ProcessId"
    Write-Host "Mode:             " -NoNewline
    Write-Host $Mode -ForegroundColor $ModeColor
    Write-Host ""

    Write-Host "Primary adapter:  $($Adapter.Name)"
    Write-Host "IPv4 address:     $($Adapter.IPv4)"
    Write-Host "Interface metric: $($Adapter.InterfaceMetric)"
    Write-Host ""

    Write-Host "Session started:  $SessionStart"
    Write-Host "Runtime:          $Runtime"
}

# -------------------- MAINTENANCE FUNCTIONS -------------------

# Administrator privileges

function Test-Administrator {
    $Identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $Principal = New-Object Security.Principal.WindowsPrincipal($Identity)
    return $Principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# Scheduled task management

function Get-InstalledPrimaryAdapterGuid {
    param(
        $Task
    )

    if ($null -eq $Task) {
        return $null
    }

    foreach ($Action in $Task.Actions) {
        if ($Action.Arguments -match '-PrimaryAdapterGuid\s+"([^"]+)"') {
            $AdapterGuid = [guid]::Empty

            if ([guid]::TryParse($Matches[1], [ref]$AdapterGuid)) {
                return $AdapterGuid
            }
        }
    }

    return $null
}

function Register-FailoverTask {
    param(
        [Parameter(Mandatory = $true)]
        [guid]$AdapterGuid
    )

    $User = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $ConHostExe = Join-Path $env:SystemRoot "System32\conhost.exe"
    $Arguments = '--headless "{0}" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{1}" -PrimaryAdapterGuid "{2}"' -f $PowerShellExe, $InstalledScript, $AdapterGuid
    $Action = New-ScheduledTaskAction -Execute $ConHostExe -Argument $Arguments -WorkingDirectory $InstallDirectory
    $Trigger = New-ScheduledTaskTrigger -AtLogOn -User $User
    $Principal = New-ScheduledTaskPrincipal -UserId $User -LogonType Interactive -RunLevel Highest
    $Settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    Register-ScheduledTask -TaskName $TaskName -Action $Action -Trigger $Trigger -Principal $Principal -Settings $Settings -Description 'InternetFailover network monitoring' -Force -ErrorAction Stop | Out-Null
}

function Start-FailoverTask {
    Start-ScheduledTask -TaskName $TaskName -TaskPath '\' -ErrorAction Stop

    $Deadline = (Get-Date).AddSeconds(15)

    do {
        Start-Sleep -Milliseconds 500
        $Task = Get-ScheduledTask -TaskName $TaskName -TaskPath '\' -ErrorAction Stop
    } until ($Task.State -eq 'Running' -or (Get-Date) -ge $Deadline)

    if ($Task.State -ne 'Running') {
        throw 'The monitoring task did not enter the Running state.'
    }
}

function Wait-FailoverTaskCompletion {
    param($ExistingTask)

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
}

# Process synchronization

function Enter-Mutex {
    param(
        [System.Threading.Mutex]$Mutex,
        [int]$Timeout = 0
    )

    try {
        return $Mutex.WaitOne($Timeout)
    }
    catch [System.Threading.AbandonedMutexException] {
        return $true
    }
}

function Enter-MaintenanceMutex {
    param($OperationMutex, $ExistingTask)
    $Owned = $false
    try {
        $Owned = Enter-Mutex -Mutex $OperationMutex

        if (-not $Owned) {
            try {
                $StopEvent = [System.Threading.EventWaitHandle]::OpenExisting($StopEventName)
            }
            catch [System.Threading.WaitHandleCannotBeOpenedException] {
                throw 'The running version does not expose a shutdown signal. Stop it manually and retry.'
            }

            try {
                $null = $StopEvent.Set()

                $ShutdownTimeout = ($ConfigDefinitions.TestHosts.MaxCount * $ConfigDefinitions.TcpTimeout.Max) + $ShutdownMargin
                $Owned = Enter-Mutex -Mutex $OperationMutex -Timeout $ShutdownTimeout
            }
            finally {
                $StopEvent.Dispose()
            }

            if (-not $Owned) {
                throw 'Monitoring did not acknowledge the shutdown signal within the safety timeout.'
            }
        }

        # The mutex protects files; the task must also finish before it is replaced.
        Wait-FailoverTaskCompletion -ExistingTask $ExistingTask

        return $true
    }
    catch {
        if ($Owned) { $OperationMutex.ReleaseMutex() }
        throw
    }
}

# Monitoring status

function Get-InstalledVersion {
    try {
        $Content = Get-Content -LiteralPath $InstalledScript `
            -Raw -ErrorAction Stop

        if ($Content -match '(?m)^\s*\$ScriptVersion\s*=\s*"([^"]+)"') {
            return $Matches[1]
        }
    }
    catch {
        return "Unknown"
    }

    return "Unknown"
}

function Get-MonitoringProcess {
    $EscapedPath = [regex]::Escape($InstalledScript)
    $Pattern = '(?:^|\s)-File\s+"?' + $EscapedPath + '"?(?:\s|$)'

    Get-CimInstance -ClassName Win32_Process `
        -Filter "Name = 'powershell.exe'" `
        -ErrorAction Stop |
        Where-Object {
            $_.CommandLine -match $Pattern -and
            $_.CommandLine -match '(?:^|\s)-PrimaryAdapterGuid\s+'
        }
}

function Get-MonitoringMode {
    $ModeEvent = $null

    try {
        $ModeEvent = [System.Threading.EventWaitHandle]::OpenExisting(
            $PrimaryModeEventName,
            [System.Security.AccessControl.EventWaitHandleRights]::Synchronize
        )

        if ($ModeEvent.WaitOne(0)) {
            return "PRIMARY"
        }

        return "BACKUP"
    }
    catch {
        return "Unknown"
    }
    finally {
        if ($null -ne $ModeEvent) {
            $ModeEvent.Dispose()
        }
    }
}

function Get-MonitoringAdapterInfo {
    param($Task)

    $Info = [PSCustomObject]@{
        Name            = "N/A"
        IPv4            = "N/A"
        InterfaceMetric = "N/A"
    }

    $AdapterGuid = Get-InstalledPrimaryAdapterGuid -Task $Task
    if ($null -eq $AdapterGuid) { return $Info }

    $Adapter = Get-PrimaryAdapter -AdapterGuid $AdapterGuid
    if ($null -eq $Adapter) { return $Info }

    $Info.Name = $Adapter.Name

    $CurrentAdapter = Initialize-PrimaryAdapter -Adapter $Adapter
    if ($null -eq $CurrentAdapter) { return $Info }

    if ($CurrentAdapter.IPv4) {
        $Info.IPv4 = $CurrentAdapter.IPv4
    }

    try {
        $Info.InterfaceMetric = (
            Get-NetIPInterface `
                -InterfaceIndex $CurrentAdapter.InterfaceIndex `
                -AddressFamily IPv4 `
                -ErrorAction Stop
        ).InterfaceMetric
    }
    catch {
        # Keep unavailable metric as N/A.
    }

    return $Info
}

function Get-MonitoringStatus {
    $State = "Unknown"
    $Task = $null
    $MonitoringProcess = $null
    $ScriptInstalled = $false

    try {
        $Task = Get-ScheduledTask -TaskPath '\' -ErrorAction Stop |
            Where-Object { $_.TaskName -eq $TaskName }

        $MonitoringProcess = Get-MonitoringProcess

        $ScriptInstalled = Test-Path -LiteralPath $InstalledScript `
            -PathType Leaf -ErrorAction Stop

        if (-not $Task -and -not $MonitoringProcess -and -not $ScriptInstalled) {
            $State = "Not installed"
        }
        elseif ($Task -and $ScriptInstalled) {
            if ($Task.State -eq "Running" -and $MonitoringProcess -and
                @($MonitoringProcess).Count -eq 1) {
                $State = "Running"
            }
            elseif ($Task.State -eq "Ready" -and -not $MonitoringProcess) {
                $State = "Stopped"
            }
        }
    }
    catch {
        $State = "Unknown"
    }

    return [PSCustomObject]@{
        State             = $State
        Task              = $Task
        MonitoringProcess = $MonitoringProcess
    }
}

# Installation, uninstallation and restart

function Reset-ConsoleView {
    Clear-Host

    if ($env:HEADER_BORDER -and $env:HEADER_TITLE) {
        Write-Host $env:HEADER_BORDER
        Write-Host $env:HEADER_TITLE
        Write-Host $env:HEADER_BORDER
        Write-Host ""
    }
}

function Install-InternetFailover {
    $ErrorActionPreference = 'Stop'

    if (-not (Test-Administrator)) {
        throw 'Run PowerShell as administrator under the Windows account that will use InternetFailover.'
    }

    while ($true) {

        $Animation = Start-LoadingAnimation -Message "Detecting network adapters"
        try {
            $ExistingTask = Get-ScheduledTask -TaskName $TaskName -TaskPath '\' -ErrorAction SilentlyContinue
            $CurrentGuid = Get-InstalledPrimaryAdapterGuid -Task $ExistingTask

            # Select the primary network adapter
            $Candidates = @(Get-PrimaryAdapterCandidates)
            if ($Candidates.Count -eq 0) {
                throw "No physical network adapters found."
            }

            $Recommended = Get-RecommendedPrimaryAdapter `
                -Candidates $Candidates
        }
        finally {
            Stop-LoadingAnimation -Animation $Animation
        }

        $SelectedAdapter = Select-PrimaryAdapter `
            -Candidates $Candidates `
            -Recommended $Recommended `
            -CurrentGuid $CurrentGuid

        if ($null -eq $SelectedAdapter) {
            exit 2
        }

        $SelectedGuid = [guid]$SelectedAdapter.InterfaceGuid

        # Verify that the selected adapter is still available
        if (Get-AdapterByGuid -AdapterGuid $SelectedGuid) {
            Reset-ConsoleView
            break
        }

        Write-Host "`nThe selected network adapter is no longer available." -ForegroundColor Yellow
        Write-Host "`nPress any key to continue . . ." -NoNewline
        [Console]::ReadKey($true) | Out-Null

        Reset-ConsoleView
    }

    $InstallWarnings = @()
    $Animation = Start-LoadingAnimation -Message "Installing InternetFailover"
    try {
        $InstallMutex = New-Object System.Threading.Mutex($false, $MutexName)
        $Owned = $false
        try {
            $Owned = Enter-MaintenanceMutex -OperationMutex $InstallMutex -ExistingTask $ExistingTask

            # Restore the previous adapter metric if the primary adapter has changed
            if ($null -ne $CurrentGuid -and $CurrentGuid -ne $SelectedGuid) {
                Restore-AdapterMetric -AdapterGuid $CurrentGuid `
                    -WarningAction SilentlyContinue `
                    -WarningVariable +InstallWarnings
            }

            [IO.Directory]::CreateDirectory($InstallDirectory) | Out-Null
            [IO.Directory]::CreateDirectory($DataDirectory) | Out-Null
            [void](Ensure-ConfigFile)
            if ([IO.Path]::GetFullPath($PSCommandPath) -ne [IO.Path]::GetFullPath($InstalledScript)) {
                Copy-Item -LiteralPath $PSCommandPath -Destination $InstalledScript -Force -ErrorAction Stop
            }

            $RegistrationPerformed = $false
            $ToastResourcesReady = $false

            try {
                $RegistrationPerformed = Initialize-ToastResources -Force
                $ToastResourcesReady = $true
            }
            catch {
                Write-Warning "Toast resource initialization failed: $($_.Exception.Message)" `
                    -WarningAction SilentlyContinue `
                    -WarningVariable +InstallWarnings
            }

            Register-FailoverTask -AdapterGuid $SelectedGuid
        }
        finally {
            if ($Owned) { $InstallMutex.ReleaseMutex() }
            $InstallMutex.Dispose()
        }

        Start-FailoverTask

        if ($ToastResourcesReady -and $RegistrationPerformed) {
            Start-Sleep -Seconds 5
        }
    }
    finally {
        Stop-LoadingAnimation -Animation $Animation

        foreach ($WarningMessage in $InstallWarnings) {
            Write-Warning $WarningMessage
        }
    }

    if ($ToastResourcesReady) {
        try {
            Initialize-ToastNotifier

            Show-Toast -Type Yellow `
                -Message1 "Installation successful" `
                -Message2 "Monitoring task started"
        }
        catch {
            Write-Warning "Toast initialization failed: $($_.Exception.Message)"
        }
    }

    Write-Host "InternetFailover v$ScriptVersion installed. Monitoring task started." -ForegroundColor Green
}

function Uninstall-InternetFailover {
    $ErrorActionPreference = 'Stop'
    if (-not (Test-Administrator)) {
        throw 'Run PowerShell as administrator under the Windows account that will use InternetFailover.'
    }

    $OperationMutex = $null
    $Owned = $false
    $Animation = Start-LoadingAnimation -Message "Uninstalling InternetFailover"
    try {
        try {
            $ExistingTask = Get-ScheduledTask -TaskName $TaskName -TaskPath '\' -ErrorAction SilentlyContinue
            $CurrentGuid = Get-InstalledPrimaryAdapterGuid -Task $ExistingTask
            $OperationMutex = New-Object System.Threading.Mutex($false, $MutexName)
            $Owned = Enter-MaintenanceMutex -OperationMutex $OperationMutex -ExistingTask $ExistingTask
        }
        finally {
            Stop-LoadingAnimation -Animation $Animation
        }
        $LocalDirectory = Split-Path -Parent $AssetDirectory
        $HasInstallation = $ExistingTask -or (Test-Path -LiteralPath $InstallDirectory) -or (Test-Path -LiteralPath $LocalDirectory) -or (Test-Path -LiteralPath $ShortcutPath)
        if (-not $HasInstallation) {
            Write-Host 'InternetFailover is not installed.'
            return
        }

        # Restore the primary adapter metric before removing the stored GUID
        if ($ExistingTask) {
            if ($null -ne $CurrentGuid) {
                Restore-AdapterMetric -AdapterGuid $CurrentGuid
            }
            else {
                Write-Warning "Primary adapter GUID not found. Network settings could not be restored."
            }

            Unregister-ScheduledTask -TaskName $TaskName -TaskPath '\' -Confirm:$false -ErrorAction Stop
        }

        if (Test-Path -LiteralPath $InstallDirectory) {
            Remove-Item -LiteralPath $InstallDirectory -Recurse -Force -ErrorAction Stop
        }

        try {
            $YellowIconPath = Join-Path $AssetDirectory 'InternetFailover-Yellow.png'
            if ((Test-Path -LiteralPath $ShortcutPath) -and (Test-Path -LiteralPath $YellowIconPath)) {
                $script:IconYellowUri = ([System.Uri]::new($YellowIconPath)).AbsoluteUri
                Initialize-ToastNotifier
                Show-Toast -Type Yellow -Message1 'Uninstallation successful' -Message2 'Application removed'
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
        if ($null -ne $OperationMutex) { $OperationMutex.Dispose() }
    }
}

function Restart-InternetFailover {
    $ErrorActionPreference = 'Stop'

    if (-not (Test-Administrator)) {
        throw 'Run PowerShell as administrator under the Windows account that will use InternetFailover.'
    }

    $OperationMutex = $null
    $Owned = $false
    $Animation = Start-LoadingAnimation -Message "Restarting monitoring"

    try {
        $ExistingTask = Get-ScheduledTask -TaskPath '\' -ErrorAction Stop |
            Where-Object { $_.TaskName -eq $TaskName }

        $ScriptInstalled = Test-Path -LiteralPath $InstalledScript -PathType Leaf

        if ($ExistingTask -or $ScriptInstalled) {
            if (-not $ExistingTask -or -not $ScriptInstalled) {
                throw 'InternetFailover installation is incomplete. Please reinstall.'
            }

            try {
                $OperationMutex = [System.Threading.Mutex]::new($false, $MutexName)
                $Owned = Enter-MaintenanceMutex -OperationMutex $OperationMutex -ExistingTask $ExistingTask
            }
            finally {
                if ($Owned) { $OperationMutex.ReleaseMutex() }
                if ($null -ne $OperationMutex) { $OperationMutex.Dispose() }
            }

            Start-FailoverTask
        }
    }
    finally {
        Stop-LoadingAnimation -Animation $Animation
    }

    if (-not $ExistingTask -and -not $ScriptInstalled) {
        Write-Host 'InternetFailover is not installed.'
        return
    }

    Write-Host 'Monitoring task started.' -ForegroundColor Green
}

# -------------------- MONITORING FUNCTIONS --------------------

function Initialize-MonitoringToast {
    param(
        [System.Threading.EventWaitHandle]$MonitorStopEvent
    )

    $script:ToastAvailable = $false
    $RegistrationPerformed = $false

    try {
        $RegistrationPerformed = Initialize-ToastResources

        if ($RegistrationPerformed) {
            if ($MonitorStopEvent.WaitOne([TimeSpan]::FromSeconds(5))) {
                return $false
            }
        }

        Initialize-ToastNotifier
    }
    catch {
        $script:ToastAvailable = $false
        Write-Log "Toast initialization failed: $($_.Exception.Message)" "WARNING"
    }

    if ($RegistrationPerformed -and $script:ToastAvailable) {
        Show-Toast -Type Yellow `
            -Message1 "Notification setup complete" `
            -Message2 "Toast notifications ready"
    }

    return $true
}

function Wait-PrimaryAdapter {
    param(
        [System.Threading.EventWaitHandle]$MonitorStopEvent
    )

    $WaitingForPrimaryAdapter = $true
    $PrimaryAdapter = $null

    while (-not $PrimaryAdapter -or -not $PrimaryAdapter.IPv4) {
        if ($MonitorStopEvent.WaitOne(0)) { return $null }

        $PrimaryAdapter = Initialize-PrimaryAdapter

        if (-not $PrimaryAdapter -or -not $PrimaryAdapter.IPv4) {

            if ($WaitingForPrimaryAdapter) {
                Write-Log "Waiting for primary adapter and IPv4 address..." "WARNING"
                $WaitingForPrimaryAdapter = $false
            }

            if ($MonitorStopEvent.WaitOne([TimeSpan]::FromSeconds($AdapterRetryInterval))) {
                return $null
            }
        }
    }

    return $PrimaryAdapter
}

function Get-InitialMonitoringMode {
    param(
        [System.Threading.EventWaitHandle]$MonitorStopEvent
    )

    $FailureCount = 0
    $SuccessCount = 0
    $Mode = $null

    while (-not $Mode) {
        if ($MonitorStopEvent.WaitOne(0)) { return $null }

        $PrimaryAdapter = Initialize-PrimaryAdapter

        if ($PrimaryAdapter) {
            Update-PrimaryAdapterCache -Adapter $PrimaryAdapter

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
            }
        }
        else {
            $FailureCount++
            $SuccessCount = 0

            if ($FailureCount -ge $FailureThreshold) {
                $Mode = "BACKUP"
            }
        }

        if (-not $Mode) {
            if ($MonitorStopEvent.WaitOne([TimeSpan]::FromSeconds($PrimaryCheckInterval))) {
                return $null
            }
        }
    }

    return $Mode
}

function Set-InitialPrimaryMetric {
    param(
        [int]$RequiredMetric,
        [System.Threading.EventWaitHandle]$MonitorStopEvent
    )

    while ($true) {
        if ($MonitorStopEvent.WaitOne(0)) { return $false }

        $PrimaryAdapter = Initialize-PrimaryAdapter

        if (-not $PrimaryAdapter) {
            Write-Log "Waiting for primary adapter to apply initial metric..." "WARNING"
            if ($MonitorStopEvent.WaitOne([TimeSpan]::FromSeconds($AdapterRetryInterval))) { return $false }
            continue
        }

        Update-PrimaryAdapterCache -Adapter $PrimaryAdapter

        try {
            $CurrentMetric = Get-PrimaryMetric
        }
        catch {
            $script:ErrorCount++
            Write-Log "Failed to read primary adapter metric: $($_.Exception.Message)" "ERROR" -SaveStats
            if ($MonitorStopEvent.WaitOne([TimeSpan]::FromSeconds($AdapterRetryInterval))) { return $false }
            continue
        }

        if ($CurrentMetric -eq $RequiredMetric) {
            return $true
        }

        if (Set-PrimaryMetric -Metric $RequiredMetric) {
            Write-Log "Primary adapter metric changed: $CurrentMetric -> $RequiredMetric" "INFO"
            return $true
        }

        if ($MonitorStopEvent.WaitOne([TimeSpan]::FromSeconds($AdapterRetryInterval))) { return $false }
    }
}

function Initialize-PrimaryModeEvent {
    param(
        [ValidateSet("PRIMARY", "BACKUP")]
        [string]$Mode
    )

    try {
        $InitialState = ($Mode -eq "PRIMARY")
        $CreatedNew = $false

        $script:PrimaryModeEvent = [System.Threading.EventWaitHandle]::new(
            $InitialState,
            [System.Threading.EventResetMode]::ManualReset,
            $PrimaryModeEventName,
            [ref]$CreatedNew
        )

        # Synchronize an existing event with the current mode.
        if (-not $CreatedNew) {
            if ($InitialState) {
                $null = $script:PrimaryModeEvent.Set()
            }
            else {
                $null = $script:PrimaryModeEvent.Reset()
            }
        }
    }
    catch {
        if ($null -ne $script:PrimaryModeEvent) {
            $script:PrimaryModeEvent.Dispose()
            $script:PrimaryModeEvent = $null
        }

        Write-Log "Failed to initialize monitoring mode event: $($_.Exception.Message)" "WARNING"
    }
}

function Switch-MonitoringMode {
    param(
        [ValidateSet("PRIMARY", "BACKUP")]
        [string]$NewMode,

        [bool]$MetricPending = $false
    )

    Update-ModeStatistics -NewMode $NewMode

    $script:Mode = $NewMode

    $script:FailureCount = 0
    $script:SuccessCount = 0
    $script:BackupMetricPending = $MetricPending

    if ($null -ne $script:PrimaryModeEvent) {
        try {
            if ($NewMode -eq "PRIMARY") {
                $null = $script:PrimaryModeEvent.Set()
            }
            else {
                $null = $script:PrimaryModeEvent.Reset()
            }
        }
        catch {
            $script:PrimaryModeEvent.Dispose()
            $script:PrimaryModeEvent = $null

            Write-Log "Failed to update monitoring mode event: $($_.Exception.Message)" "WARNING"
        }
    }
}

function Handle-UnavailablePrimaryAdapter {
    param(
        $Adapter,
        $CurrentAdapter
    )

    if (-not $script:AdapterWasUnavailable) {

        if (-not $Adapter) {
            Write-Log "Primary adapter is unavailable." "WARNING"
        }
        else {
            Write-Log "Primary adapter has no usable IPv4 address." "WARNING"
        }

        if ($script:PrimaryIP) {
            Write-Log "Primary adapter IPv4 address changed: $script:PrimaryIP -> unavailable" "INFO"
        }

        $script:AdapterWasUnavailable = $true
    }

    $PreviousIndex = $script:PrimaryIndex
    $script:PrimaryIP = $null
    $script:PrimaryIndex = if ($CurrentAdapter) {
        $CurrentAdapter.InterfaceIndex
    } else {
        $null
    }

    if ($script:Mode -eq "BACKUP" -and $PreviousIndex -ne $script:PrimaryIndex) {
        $script:BackupMetricPending = $true
    }
    $script:SuccessCount = 0

    if ($script:Mode -eq "PRIMARY") {

        $script:FailureCount++

        if ($script:FailureCount -ge $FailureThreshold) {

            Write-Log "Primary connection unavailable: primary adapter or IPv4 unavailable." "WARNING"

            Switch-MonitoringMode -NewMode "BACKUP" -MetricPending $true

            Write-Log "Switched to BACKUP mode. Waiting for primary adapter and IPv4 address." "WARNING" -SaveStats

            Show-Toast -Type Red
        }
    }

    if ($script:Mode -eq "BACKUP" -and $script:BackupMetricPending -and $CurrentAdapter) {

        if (Set-PrimaryMetric -Metric $BackupMetric) {

            $script:BackupMetricPending = $false

            Write-Log "Primary adapter metric set to $BackupMetric." "SUCCESS"
        }
    }
}

function Update-PrimaryAdapterState {
    param(
        $CurrentAdapter
    )

    $PreviousIP = $script:PrimaryIP
    $PreviousIndex = $script:PrimaryIndex

    Update-PrimaryAdapterCache -Adapter $CurrentAdapter

    if ($PreviousIP -ne $script:PrimaryIP) {

        if (-not $PreviousIP) {
            $PreviousIP = "unavailable"
        }

        Write-Log "Primary adapter IPv4 address changed: $PreviousIP -> $script:PrimaryIP" "INFO"
    }

    if ($script:AdapterWasUnavailable) {

        Write-Log "Primary adapter available. IP: $script:PrimaryIP | Index: $script:PrimaryIndex" "SUCCESS"

        $script:AdapterWasUnavailable = $false

        if ($script:Mode -eq "BACKUP") {
            $script:BackupMetricPending = $true
        }
    }

    if ($script:Mode -eq "BACKUP" -and $PreviousIndex -ne $script:PrimaryIndex) {
        $script:BackupMetricPending = $true
    }
}

function Invoke-PrimaryMode {
    param(
        [bool]$PrimaryAvailable
    )

    if ($PrimaryAvailable) {

        $script:FailureCount = 0
    }
    else {

        $script:FailureCount++

        if ($script:FailureCount -ge $FailureThreshold) {

            Write-Log "Primary connection unavailable." "WARNING"

            if (Set-PrimaryMetric -Metric $BackupMetric) {

                Switch-MonitoringMode -NewMode "BACKUP"

                Write-Log "Switched to BACKUP mode. Primary adapter metric: $BackupMetric" "SUCCESS" -SaveStats

                Show-Toast -Type Red
            }
            else {

                $script:FailureCount = 0
            }
        }
    }
}

function Invoke-BackupMode {
    param(
        [bool]$PrimaryAvailable
    )

    if ($PrimaryAvailable) {

        $script:SuccessCount++

        if ($script:SuccessCount -ge $SuccessThreshold) {

            if (Set-PrimaryMetric -Metric $PrimaryMetric) {

                Switch-MonitoringMode -NewMode "PRIMARY"

                Write-Log "Primary connection restored." "SUCCESS"

                Write-Log "Switched to PRIMARY mode. Primary adapter metric: $PrimaryMetric" "SUCCESS" -SaveStats

                Show-Toast -Type Green
            }
            else {

                $script:SuccessCount = 0
            }
        }
    }
    else {

        $script:SuccessCount = 0
    }
}

# -------------------- PARAMETER DISPATCH ----------------------

if (@($Install, $Uninstall, $Status, $Restart, $Config).Where({ $_ }).Count -gt 1) {
    Write-Host 'Specify only one maintenance parameter.' -ForegroundColor Red
    exit 1
}

if ($Status) {
    Show-MonitoringStatus
    exit 0
}

if ($Restart) {
    try {
        Restart-InternetFailover
        exit 0
    }
    catch {
        Write-Host "Restart failed: $($_.Exception.Message)" -ForegroundColor Red
        exit 1
    }
}

if ($Config) {
    if (-not (Test-Path -LiteralPath $InstalledScript -PathType Leaf)) {
        Write-Host 'InternetFailover is not installed.' -ForegroundColor Yellow
        exit 2
    }

    if (-not (Ensure-ConfigFile)) {
        exit 2
    }

    try {
        Start-Process -FilePath 'notepad.exe' `
            -ArgumentList ('"{0}"' -f $ConfigFilePath)
        exit 0
    }
    catch {
        Write-Warning "Could not open config file: $($_.Exception.Message)"
        exit 2
    }
}

if ($Install -or $Uninstall) {
    $Operation = if ($Install) { 'Installation' } else { 'Uninstallation' }
    try {
        if ($Install) { Install-InternetFailover } else { Uninstall-InternetFailover }
        exit 0
    }
    catch {
        $OperationError = $_.Exception.Message
        Write-Host "$Operation failed: $OperationError" -ForegroundColor Red
        try {
            # Do not create installation resources just to report a failure.
            $RedIconPath = Join-Path $AssetDirectory 'InternetFailover-Red.png'
            if ((Test-Path -LiteralPath $ShortcutPath) -and (Test-Path -LiteralPath $RedIconPath)) {
                $script:IconRedUri = ([System.Uri]::new($RedIconPath)).AbsoluteUri
                Initialize-ToastNotifier
                Show-Toast -Type Red -Message1 "$Operation failed" -Message2 $OperationError
            }
        }
        catch {
            Write-Warning "Toast notification unavailable: $($_.Exception.Message)"
        }
        exit 1
    }
}

if ($null -eq $PrimaryAdapterGuid -or
    $PrimaryAdapterGuid -eq [guid]::Empty) {
    Write-Host "Primary adapter GUID is required." -ForegroundColor Red
    exit 1
}

# -------------------- PROCESS SYNCHRONIZATION -----------------

$Mutex = $null
$MutexOwned = $false
$LogInitialized = $false
$MonitorStopEvent = $null
$script:PrimaryModeEvent = $null

# -------------------- MONITORING EXECUTION --------------------

try {

    # ---- Initialization ----

    $Mutex = [System.Threading.Mutex]::new($false, $MutexName)
    $MutexOwned = Enter-Mutex -Mutex $Mutex

    if (-not $MutexOwned) {

        Write-Host "InternetFailover is already running." -ForegroundColor Yellow

        return
    }

    $MonitorStopEvent = [System.Threading.EventWaitHandle]::new(
        $false, [System.Threading.EventResetMode]::ManualReset, $StopEventName
    )
    $null = $MonitorStopEvent.Reset()

    if (-not (Initialize-Storage)) {
        throw "Unable to initialize logging."
    }

    $LogInitialized = $true

    Import-ConfigSettings

    $script:StartTime = Get-Date

    Write-Log "InternetFailover v$ScriptVersion started. PID: $PID" "SUCCESS" -SaveStats

    if (-not (Initialize-MonitoringToast -MonitorStopEvent $MonitorStopEvent)) {
        return
    }

    # Primary adapter initialization

    $PrimaryAdapter = Wait-PrimaryAdapter -MonitorStopEvent $MonitorStopEvent

    if (-not $PrimaryAdapter) { return }

    Update-PrimaryAdapterCache -Adapter $PrimaryAdapter

    Write-Log "Primary adapter initialized. Name: $($PrimaryAdapter.Name) | GUID: $PrimaryAdapterGuid | IP: $script:PrimaryIP | Index: $script:PrimaryIndex" "SUCCESS"

    Show-Metrics

    # Initial mode and required metric determination

    try {
        $CurrentMetric = Get-PrimaryMetric

        Write-Log "Current primary adapter metric: $CurrentMetric"
    }
    catch {
        Write-Log "Failed to read initial primary adapter metric: $($_.Exception.Message)" "WARNING"
    }

    $Mode = Get-InitialMonitoringMode -MonitorStopEvent $MonitorStopEvent

    if (-not $Mode) { return }

    $RequiredMetric = if ($Mode -eq "PRIMARY") {
        $PrimaryMetric
    }
    else {
        $BackupMetric
    }

    if (-not (Set-InitialPrimaryMetric -RequiredMetric $RequiredMetric -MonitorStopEvent $MonitorStopEvent)) {
        return
    }

    # Monitoring mode event initialization

    Initialize-PrimaryModeEvent -Mode $Mode

    # Mode statistics initialization

    $script:ModeStartTime = Get-Date

    if ($Mode -eq "PRIMARY") {
        Write-Log "Initial mode: PRIMARY. Primary adapter metric: $RequiredMetric" "SUCCESS" -SaveStats
    }
    else {
        Write-Log "Initial mode: BACKUP. Primary adapter metric: $RequiredMetric" "WARNING" -SaveStats

        Show-Toast -Type Red `
            -Message2 "Started in BACKUP mode"
    }

    # Monitoring state initialization

    $FailureCount = 0
    $SuccessCount = 0
    $AdapterWasUnavailable = $false
    $BackupMetricPending = $false

    # ---- Monitoring loop ----

    while ($true) {
        if ($MonitorStopEvent.WaitOne(0)) { return }

        # Mode-dependent check interval

        if ($Mode -eq "PRIMARY") {
            if ($MonitorStopEvent.WaitOne([TimeSpan]::FromSeconds($PrimaryCheckInterval))) { return }
        }
        else {
            if ($MonitorStopEvent.WaitOne([TimeSpan]::FromSeconds($BackupCheckInterval))) { return }
        }

        Save-StatisticsIfDue

        # Adapter availability and refresh

        $Adapter = Get-PrimaryAdapter
        $CurrentAdapter = Initialize-PrimaryAdapter -Adapter $Adapter

        if (-not $CurrentAdapter -or -not $CurrentAdapter.IPv4) {

            Handle-UnavailablePrimaryAdapter -Adapter $Adapter -CurrentAdapter $CurrentAdapter

            continue
        }

        Update-PrimaryAdapterState -CurrentAdapter $CurrentAdapter

        # Apply deferred backup metric

        if ($Mode -eq "BACKUP" -and $BackupMetricPending) {

            if (Set-PrimaryMetric -Metric $BackupMetric) {

                $BackupMetricPending = $false

                Write-Log "Primary adapter metric set to $BackupMetric." "SUCCESS"
            }
        }

        $PrimaryAvailable = Test-PrimaryInternet

        if ($Mode -eq "PRIMARY") {
            Invoke-PrimaryMode -PrimaryAvailable $PrimaryAvailable
        }
        elseif ($Mode -eq "BACKUP") {
            Invoke-BackupMode -PrimaryAvailable $PrimaryAvailable
        }
    }
}

# -------------------- ERROR HANDLING --------------------------

catch {

    $script:ErrorCount++

    if ($LogInitialized) {

        Write-Log "Fatal error: $($_.Exception.Message)" "ERROR" -SaveStats
    }

    exit 1
}

# -------------------- CLEANUP ---------------------------------

finally {

    try {
        if ($MutexOwned) {

            try {
                if ($LogInitialized) {
                    Write-Log "InternetFailover stopped." "WARNING" -SaveStats
                }
            }
            finally {
                try {
                    if ($null -ne $script:PrimaryModeEvent) {
                        $script:PrimaryModeEvent.Dispose()
                    }
                }
                finally {
                    try {
                        if ($null -ne $MonitorStopEvent) {
                            $MonitorStopEvent.Dispose()
                        }
                    }
                    finally {
                        $Mutex.ReleaseMutex()
                    }
                }
            }
        }
    }
    finally {
        if ($null -ne $Mutex) { $Mutex.Dispose() }
    }
}
