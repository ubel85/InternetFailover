
# ============================================================
# InternetFailover v1.3.2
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

# -------------------- ETHERNET INITIALIZATION ----------------

function Initialize-Ethernet {

    $Adapter = Get-NetAdapter `
        -Name $InterfaceEthernet `
        -ErrorAction SilentlyContinue

    if (-not $Adapter -or $Adapter.Status -ne "Up") {
        return $false
    }

    $InterfaceIndex = $Adapter.ifIndex

    $IPAddress = Get-NetIPAddress `
        -InterfaceIndex $InterfaceIndex `
        -AddressFamily IPv4 `
        -ErrorAction SilentlyContinue |
        Where-Object {
            $_.IPAddress -notlike "169.254.*" -and
            $_.IPAddress -ne "127.0.0.1"
        } |
        Select-Object -First 1

    if (-not $IPAddress) {
        return $false
    }

    $script:EthernetIndex = $InterfaceIndex
    $script:EthernetIP = $IPAddress.IPAddress

    return $true
}

# -------------------- INTERNET CHECK -------------------------

function Test-PrimaryInternet {

    if (-not $script:EthernetIP) {
        return $false
    }

    foreach ($HostAddress in $TestHosts) {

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

# -------------------- CHANGE ETHERNET METRIC -----------------

function Set-EthernetMetric {
    param(
        [int]$Metric
    )

    try {
        if (-not $script:EthernetIndex) {
            Write-Log "Ethernet interface index unavailable." "ERROR"
            return $false
        }

        Set-NetIPInterface `
            -InterfaceIndex $script:EthernetIndex `
            -AddressFamily IPv4 `
            -AutomaticMetric Disabled `
            -InterfaceMetric $Metric `
            -ErrorAction Stop

        return $true
    }
    catch {
        Write-Log "Metric change failed: $($_.Exception.Message)" "ERROR"
        return $false
    }
}

# -------------------- SHOW NETWORK METRICS -------------------

function Show-Metrics {

    try {
        $Interfaces = Get-NetIPInterface `
            -AddressFamily IPv4 `
            -ErrorAction Stop |
            Where-Object {
                $_.ConnectionState -eq "Connected"
            }

        foreach ($Interface in $Interfaces) {

            Write-Log (
                "Interface: {0}, Index: {1}, Metric: {2}" -f `
                $Interface.InterfaceAlias,
                $Interface.InterfaceIndex,
                $Interface.InterfaceMetric
            )
        }
    }
    catch {
        Write-Log "Unable to retrieve network metrics: $($_.Exception.Message)" "ERROR"
    }
}

# -------------------- MUTEX ----------------------------------

$Mutex = $null
$MutexOwned = $false
$LogInitialized = $false

# -------------------- MAIN -----------------------------------

try {

    $Mutex = New-Object System.Threading.Mutex(
        $false,
        $MutexName
    )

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

    if (-not (Initialize-Log)) {
        throw "Unable to initialize logging."
    }

    $LogInitialized = $true

    Write-Log "========================================"
    Write-Log "InternetFailover v1.3.2 started."
    Write-Log "========================================"

    # Initialize Ethernet and cache its parameters.

    $WaitingForEthernet = $true

    while (-not (Initialize-Ethernet)) {

        if ($WaitingForEthernet) {
            Write-Log "Waiting for Ethernet adapter and IPv4 address..." "WARNING"
            $WaitingForEthernet = $false
        }

        Start-Sleep -Seconds $AdapterRetryInterval
    }

    Write-Log "Ethernet initialized. IP: $script:EthernetIP | Index: $script:EthernetIndex" "SUCCESS"

    # Determine initial mode.

    $CurrentMetric = Get-NetIPInterface `
        -InterfaceIndex $script:EthernetIndex `
        -AddressFamily IPv4 `
        -ErrorAction Stop |
        Select-Object -ExpandProperty InterfaceMetric

    if ($CurrentMetric -ge $BackupMetric) {

        $Mode = "Backup"

        Write-Log "Initial mode: BACKUP. Ethernet metric: $CurrentMetric" "WARNING"
    }
    else {

        $Mode = "Primary"

        Write-Log "Initial mode: PRIMARY. Ethernet metric: $CurrentMetric" "SUCCESS"
    }

    Show-Metrics

    $FailureCount = 0
    $SuccessCount = 0

    $AdapterWasUnavailable = $false

    # Indicates whether backup metric still needs to be applied.

    $BackupMetricPending = ($Mode -eq "Backup")

    # -------------------- MAIN LOOP ---------------------------

    while ($true) {

        if ($Mode -eq "Primary") {
            Start-Sleep -Seconds $PrimaryCheckInterval
        }
        else {
            Start-Sleep -Seconds $BackupCheckInterval
        }

        # Check adapter state without refreshing cached IP.

        $Adapter = Get-NetAdapter `
            -Name $InterfaceEthernet `
            -ErrorAction SilentlyContinue

        if (-not $Adapter -or $Adapter.Status -ne "Up") {

            if (-not $AdapterWasUnavailable) {
                Write-Log "Ethernet adapter is unavailable." "WARNING"
                $AdapterWasUnavailable = $true
            }

            if ($Mode -eq "Primary") {

                $FailureCount++

                if ($FailureCount -ge $FailureThreshold) {

                    Write-Log "Ethernet unavailable. Entering BACKUP mode." "WARNING"

                    $Mode = "Backup"

                    $FailureCount = 0
                    $SuccessCount = 0

                    $BackupMetricPending = $true
                }
            }
            else {
                $SuccessCount = 0
            }

            continue
        }

        # Refresh cached parameters only after adapter recovery.

        if ($AdapterWasUnavailable) {

            if (-not (Initialize-Ethernet)) {
                continue
            }

            Write-Log "Ethernet adapter restored. IP: $script:EthernetIP | Index: $script:EthernetIndex" "SUCCESS"

            $AdapterWasUnavailable = $false

            if ($Mode -eq "Backup") {
                $BackupMetricPending = $true
            }
        }

        # Apply backup metric only when necessary.

        if ($Mode -eq "Backup" -and $BackupMetricPending) {

            if (Set-EthernetMetric -Metric $BackupMetric) {

                $BackupMetricPending = $false

                Write-Log "Ethernet metric set to $BackupMetric." "SUCCESS"
            }
        }

        $PrimaryAvailable = Test-PrimaryInternet

        # -------------------- PRIMARY MODE --------------------

        if ($Mode -eq "Primary") {

            if ($PrimaryAvailable) {

                $FailureCount = 0
            }
            else {

                $FailureCount++

                Write-Log "Primary internet unavailable. Failure $FailureCount/$FailureThreshold" "WARNING"

                if ($FailureCount -ge $FailureThreshold) {

                    if (Set-EthernetMetric -Metric $BackupMetric) {

                        $Mode = "Backup"

                        $FailureCount = 0
                        $SuccessCount = 0

                        $BackupMetricPending = $false

                        Write-Log "Switched to BACKUP mode." "WARNING"

                        Show-Metrics
                    }
                }
            }
        }

        # -------------------- BACKUP MODE ---------------------

        elseif ($Mode -eq "Backup") {

            if ($PrimaryAvailable) {

                $SuccessCount++

                Write-Log "Primary internet available. Success $SuccessCount/$SuccessThreshold" "SUCCESS"

                if ($SuccessCount -ge $SuccessThreshold) {

                    if (Set-EthernetMetric -Metric $PrimaryMetric) {

                        $Mode = "Primary"

                        $FailureCount = 0
                        $SuccessCount = 0

                        $BackupMetricPending = $false

                        Write-Log "Switched to PRIMARY mode." "SUCCESS"

                        Show-Metrics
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
            Write-Log "InternetFailover stopped." "WARNING"
        }

        try {
            $Mutex.ReleaseMutex()
        }
        catch {
            # Ignore mutex release errors.
        }
    }

    if ($Mutex) {
        $Mutex.Dispose()
    }
}
