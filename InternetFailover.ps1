
# ============================================================
# InternetFailover v1.3.8
# Primary: Ethernet
# Backup: USB Tethering
# ============================================================

# -------------------- CONFIGURATION -------------------------

$InterfaceEthernet = "Ethernet"

$PrimaryMetric = 10
$BackupMetric = 50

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

$LogDirectory = [Environment]::GetFolderPath("Desktop")
$LogFile = Join-Path $LogDirectory "InternetFailover.log"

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

# -------------------- LOGGING --------------------------------

function Write-Log {
    param(
        [string]$Message,
        [string]$Level = "INFO"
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
    }
    catch {
        Write-Host "Cannot write to log file: $_" -ForegroundColor Red
    }
}

function Initialize-Log {
    try {
        Set-Content `
            -LiteralPath $LogFile `
            -Value "" `
            -Encoding UTF8 `
            -ErrorAction Stop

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

function Update-ModeStatistics {
    param(
        [string]$NewMode
    )

    $Now = Get-Date

    if ($script:CurrentMode -eq "PRIMARY") {

        $script:PrimaryTime += ($Now - $script:ModeStartTime)
    }
    elseif ($script:CurrentMode -eq "BACKUP") {

        $script:BackupTime += ($Now - $script:ModeStartTime)
    }

    if ($NewMode -eq "BACKUP") {
        $script:BackupSwitchCount++
    }
    elseif ($NewMode -eq "PRIMARY") {
        $script:PrimarySwitchCount++
    }

    $script:CurrentMode = $NewMode
    $script:ModeStartTime = $Now
}

function Write-FinalStatistics {

    $EndTime = Get-Date

    $TotalRuntime = $EndTime - $script:StartTime

    # Include time spent in the final mode

    if ($script:CurrentMode -eq "PRIMARY") {

        $script:PrimaryTime += ($EndTime - $script:ModeStartTime)
    }
    elseif ($script:CurrentMode -eq "BACKUP") {

        $script:BackupTime += ($EndTime - $script:ModeStartTime)
    }

    Write-Log "========== FINAL STATISTICS =========="

    Write-Log "Total runtime: $(Format-Duration $TotalRuntime)"

    Write-Log "BACKUP switches: $script:BackupSwitchCount"

    Write-Log "PRIMARY returns: $script:PrimarySwitchCount"

    Write-Log "Time in PRIMARY: $(Format-Duration $script:PrimaryTime)"

    Write-Log "Time in BACKUP: $(Format-Duration $script:BackupTime)"

    Write-Log "Errors: $script:ErrorCount"

    Write-Log "Ping requests: $script:PingRequestCount"

    if ($script:CurrentMode) {
        Write-Log "Final mode: $script:CurrentMode"
    }

    Write-Log "======================================"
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

        Write-Log "Failed to change Ethernet metric to $Metric. Error: $_" "ERROR"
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

# -------------------- MUTEX ----------------------------------

$Mutex = New-Object System.Threading.Mutex($false, $MutexName)

$MutexOwned = $false
$LogInitialized = $false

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

    # Initialize log after acquiring mutex

    if (-not (Initialize-Log)) {
        throw "Unable to initialize logging."
    }

    $LogInitialized = $true

    $script:StartTime = Get-Date

    Write-Log "InternetFailover v1.3.8 started." "SUCCESS"

    # Initialize Ethernet and cache its parameters

    $WaitingForEthernet = $true
    $Ethernet = $null

    while (-not $Ethernet) {

        $Ethernet = Initialize-Ethernet

        if (-not $Ethernet) {

            if ($WaitingForEthernet) {
                Write-Log "Waiting for Ethernet adapter and IPv4 address..." "WARNING"
                $WaitingForEthernet = $false
            }

            Start-Sleep -Seconds $AdapterRetryInterval
        }
    }

    $script:EthernetIP = $Ethernet.IPv4
    $script:EthernetIndex = $Ethernet.InterfaceIndex

    Write-Log "Ethernet initialized. IP: $script:EthernetIP | Index: $script:EthernetIndex" "SUCCESS"

    Show-Metrics

    # Determine initial mode

    $CurrentMetric = (
        Get-NetIPInterface `
            -InterfaceIndex $script:EthernetIndex `
            -AddressFamily IPv4
    ).InterfaceMetric

    if ($CurrentMetric -ge $BackupMetric) {

        $Mode = "BACKUP"

        Write-Log "Initial mode: BACKUP. Ethernet metric: $CurrentMetric" "WARNING"
    }
    else {

        $Mode = "PRIMARY"

        Write-Log "Initial mode: PRIMARY. Ethernet metric: $CurrentMetric" "SUCCESS"
    }

    # Initialize counters and state

    $FailureCount = 0
    $SuccessCount = 0

    $AdapterWasUnavailable = $false

    $BackupMetricPending = ($Mode -eq "BACKUP")

    # Initialize mode statistics

    $script:CurrentMode = $Mode
    $script:ModeStartTime = Get-Date

    # -------------------- MAIN LOOP ---------------------------

    while ($true) {

        # Select check interval

        if ($Mode -eq "PRIMARY") {
            Start-Sleep -Seconds $PrimaryCheckInterval
        }
        else {
            Start-Sleep -Seconds $BackupCheckInterval
        }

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

                    Update-ModeStatistics -NewMode "BACKUP"

                    $Mode = "BACKUP"

                    $FailureCount = 0
                    $SuccessCount = 0

                    $BackupMetricPending = $true

                    Write-Log "Switched to BACKUP mode. Waiting for Ethernet adapter." "WARNING"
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

                        Update-ModeStatistics -NewMode "BACKUP"

                        $Mode = "BACKUP"

                        $FailureCount = 0
                        $SuccessCount = 0

                        $BackupMetricPending = $false

                        Write-Log "Switched to BACKUP mode. Ethernet metric: $BackupMetric" "SUCCESS"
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

                        Update-ModeStatistics -NewMode "PRIMARY"

                        $Mode = "PRIMARY"

                        $FailureCount = 0
                        $SuccessCount = 0

                        $BackupMetricPending = $false

                        Write-Log "Primary internet connection restored." "SUCCESS"

                        Write-Log "Switched to PRIMARY mode. Ethernet metric: $PrimaryMetric" "SUCCESS"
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

        Write-Log "Fatal error: $_" "ERROR"
    }
    else {

        Write-Host "Fatal error: $_" -ForegroundColor Red
    }
}

# -------------------- CLEANUP --------------------------------

finally {

    if ($MutexOwned) {

        if ($LogInitialized) {

            Write-FinalStatistics

            Write-Log "InternetFailover stopped." "WARNING"
        }

        $Mutex.ReleaseMutex()
    }

    $Mutex.Dispose()
}
