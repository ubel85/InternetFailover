
# ============================================================
# InternetFailover v1.3.2
# Primary: Ethernet
# Backup: USB Tethering
# ============================================================

# ---------------- CONFIGURATION ----------------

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

# ---------------- SCRIPT VARIABLES ----------------

$script:EthernetIP = $null
$script:EthernetIndex = $null

# ---------------- LOGGING ----------------

function Write-Log {
    param(
        [string]$Message,
        [string]$Level = "INFO"
    )

    $Time = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $LogMessage = "[$Time] [$Level] $Message"

    switch ($Level) {
        "ERROR"   { $Color = "Red" }
        "WARNING" { $Color = "Yellow" }
        "SUCCESS" { $Color = "Green" }
        default   { $Color = "Gray" }
    }

    Write-Host $LogMessage -ForegroundColor $Color

    try {
        Add-Content `
            -Path $LogFile `
            -Value $LogMessage `
            -Encoding UTF8 `
            -ErrorAction Stop
    }
    catch {
        Write-Warning "Unable to write log: $($_.Exception.Message)"
    }
}

function Initialize-Log {

    Set-Content `
        -Path $LogFile `
        -Value $null `
        -Encoding UTF8 `
        -ErrorAction Stop
}

# ---------------- ETHERNET INITIALIZATION ----------------

function Initialize-Ethernet {

    try {
        $Adapter = Get-NetAdapter `
            -Name $InterfaceEthernet `
            -ErrorAction Stop

        $script:EthernetIndex = $Adapter.InterfaceIndex

        if ($Adapter.Status -ne "Up") {
            $script:EthernetIP = $null
            return $false
        }

        $IP = Get-NetIPAddress `
            -InterfaceIndex $Adapter.InterfaceIndex `
            -AddressFamily IPv4 `
            -ErrorAction SilentlyContinue |
            Where-Object {
                $_.IPAddress -notlike "169.254.*" -and
                $_.IPAddress -ne "127.0.0.1"
            } |
            Select-Object -First 1

        if (-not $IP) {
            $script:EthernetIP = $null
            return $false
        }

        $script:EthernetIP = $IP.IPAddress

        return $true
    }
    catch {
        $script:EthernetIP = $null
        return $false
    }
}

# ---------------- INTERNET TEST ----------------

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

# ---------------- CHANGE ETHERNET METRIC ----------------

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

# ---------------- SHOW METRICS ----------------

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

# ---------------- MAIN ----------------

$MutexOwned = $false
$LogInitialized = $false
$Mutex = $null

try {

    # Prevent concurrent instances.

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
        Write-Host "Another InternetFailover instance is already running."
        return
    }

    # Initialize logging.

    Initialize-Log
    $LogInitialized = $true

    Write-Log "========================================"
    Write-Log "InternetFailover v1.3.2 started."
    Write-Log "========================================"

    # Wait for Ethernet initialization.

    $WaitingForEthernet = $false

    while (-not (Initialize-Ethernet)) {

        if (-not $WaitingForEthernet) {
            Write-Log "Waiting for Ethernet adapter and IPv4 address..." "WARNING"
            $WaitingForEthernet = $true
        }

        Start-Sleep -Seconds $AdapterRetryInterval
    }

    Write-Log "Ethernet initialized. IP: $script:EthernetIP" "SUCCESS"

    # Detect initial mode.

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

    # ---------------- MAIN LOOP ----------------

    while ($true) {

        if ($Mode -eq "Primary") {
            Start-Sleep -Seconds $PrimaryCheckInterval
        }
        else {
            Start-Sleep -Seconds $BackupCheckInterval
        }

        $AdapterAvailable = Initialize-Ethernet

        # ---------------- ADAPTER UNAVAILABLE ----------------

        if (-not $AdapterAvailable) {

            if (-not $AdapterWasUnavailable) {
                Write-Log "Ethernet unavailable." "WARNING"
                $AdapterWasUnavailable = $true
            }

            if ($Mode -eq "Primary") {

                $FailureCount++

                if ($FailureCount -ge $FailureThreshold) {

                    Write-Log "Ethernet unavailable. Entering BACKUP mode." "WARNING"

                    $Mode = "Backup"

                    $FailureCount = 0
                    $SuccessCount = 0
                }
            }
            else {
                $SuccessCount = 0
            }

            continue
        }

        # ---------------- ADAPTER RESTORED ----------------

        if ($AdapterWasUnavailable) {
            Write-Log "Ethernet adapter restored." "SUCCESS"
            $AdapterWasUnavailable = $false
        }

        # Ensure backup metric is applied.

        if ($Mode -eq "Backup") {

            $CurrentMetric = Get-NetIPInterface `
                -InterfaceIndex $script:EthernetIndex `
                -AddressFamily IPv4 `
                -ErrorAction Stop |
                Select-Object -ExpandProperty InterfaceMetric

            if ($CurrentMetric -ne $BackupMetric) {

                if (Set-EthernetMetric -Metric $BackupMetric) {
                    Write-Log "Ethernet backup metric restored." "SUCCESS"
                    Show-Metrics
                }
            }
        }

        # Test primary connection.

        $InternetAvailable = Test-PrimaryInternet

        # ---------------- PRIMARY MODE ----------------

        if ($Mode -eq "Primary") {

            if ($InternetAvailable) {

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

                        Write-Log "Switched to BACKUP mode." "WARNING"

                        Show-Metrics
                    }
                }
            }
        }

        # ---------------- BACKUP MODE ----------------

        elseif ($Mode -eq "Backup") {

            if ($InternetAvailable) {

                $SuccessCount++

                Write-Log "Primary internet available. Success $SuccessCount/$SuccessThreshold" "SUCCESS"

                if ($SuccessCount -ge $SuccessThreshold) {

                    if (Set-EthernetMetric -Metric $PrimaryMetric) {

                        $Mode = "Primary"

                        $FailureCount = 0
                        $SuccessCount = 0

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
catch {

    if ($LogInitialized) {
        Write-Log "Fatal error: $($_.Exception.Message)" "ERROR"
    }
    else {
        Write-Host "Fatal error: $($_.Exception.Message)" -ForegroundColor Red
    }
}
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
