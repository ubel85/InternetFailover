
# ============================================================
# InternetFailover v1.3.0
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

# ---------------- SCRIPT VARIABLES ----------------

$script:EthernetIP = $null
$script:EthernetIndex = $null

$script:FailureCount = 0
$script:SuccessCount = 0

$script:Mode = "Primary"

$script:Mutex = $null

# ---------------- LOGGING ----------------

function Write-Log {
    param(
        [string]$Message,
        [string]$Level = "INFO"
    )

    $Time = Get-Date -Format "yyyy-MM-dd HH:mm:ss"

    switch ($Level) {
        "ERROR" {
            $Color = "Red"
        }
        "WARNING" {
            $Color = "Yellow"
        }
        "SUCCESS" {
            $Color = "Green"
        }
        default {
            $Color = "White"
        }
    }

    Write-Host "[$Time] [$Level] $Message" -ForegroundColor $Color
}

# ---------------- ETHERNET INITIALIZATION ----------------

function Initialize-Ethernet {

    try {

        $Adapter = Get-NetAdapter `
            -Name $InterfaceEthernet `
            -ErrorAction Stop

        if ($Adapter.Status -ne "Up") {

            $script:EthernetIndex = $Adapter.InterfaceIndex
            $script:EthernetIP = $null

            Write-Log "Ethernet adapter is not UP." "WARNING"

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

            $script:EthernetIndex = $Adapter.InterfaceIndex
            $script:EthernetIP = $null

            Write-Log "Ethernet IPv4 address not found." "WARNING"

            return $false
        }

        $script:EthernetIndex = $Adapter.InterfaceIndex
        $script:EthernetIP = $IP.IPAddress

        return $true
    }
    catch {

        $script:EthernetIP = $null

        Write-Log "Ethernet initialization error: $($_.Exception.Message)" "ERROR"

        return $false
    }
}

# ---------------- PRIMARY INTERNET TEST ----------------

function Test-PrimaryInternet {

    if (-not $script:EthernetIP) {
        return $false
    }

    foreach ($HostAddress in $TestHosts) {

        Write-Log "Testing $HostAddress via $script:EthernetIP"

        $PingResult = & ping.exe -4 `
            -S $script:EthernetIP `
            -n 1 `
            -w $PingTimeout `
            $HostAddress 2>&1

        $Response = $PingResult -join "`n"

        # Only a real Echo Reply containing TTL counts as success.
        if ($Response -match '(?i)\bTTL\s*=\s*\d+') {

            Write-Log "Successful reply from $HostAddress." "SUCCESS"

            return $true
        }

        Write-Log "No valid reply from $HostAddress." "WARNING"
    }

    return $false
}

# ---------------- SET ETHERNET METRIC ----------------

function Set-EthernetMetric {
    param(
        [int]$Metric
    )

    Set-NetIPInterface `
        -InterfaceIndex $script:EthernetIndex `
        -AddressFamily IPv4 `
        -AutomaticMetric Disabled `
        -InterfaceMetric $Metric `
        -ErrorAction Stop
}

# ---------------- SHOW NETWORK METRICS ----------------

function Show-Metrics {

    Write-Host ""

    Get-NetIPInterface -AddressFamily IPv4 |
        Where-Object {
            $_.ConnectionState -eq "Connected"
        } |
        Format-Table InterfaceAlias, InterfaceMetric, ConnectionState -AutoSize

    Write-Host ""
}

# ---------------- MAIN ----------------

$MutexOwned = $false

try {

    $script:Mutex = [System.Threading.Mutex]::new(
        $false,
        $MutexName
    )

    try {
        $MutexOwned = $script:Mutex.WaitOne(0)
    }
    catch [System.Threading.AbandonedMutexException] {
        $MutexOwned = $true
    }

    if (-not $MutexOwned) {

        Write-Log "Another InternetFailover instance is already running." "WARNING"

        return
    }

    Write-Log "========================================" "SUCCESS"
    Write-Log "InternetFailover started."
    Write-Log "Console logging enabled."
    Write-Log "========================================" "SUCCESS"

    # Wait for initial Ethernet availability.

    while (-not (Initialize-Ethernet)) {

        Write-Log "Retrying Ethernet initialization in $AdapterRetryInterval seconds..." "WARNING"

        Start-Sleep -Seconds $AdapterRetryInterval
    }

    Write-Log "Ethernet initialized. IP: $script:EthernetIP" "SUCCESS"

    # Initialize metric.

    Set-NetIPInterface `
        -InterfaceIndex $script:EthernetIndex `
        -AddressFamily IPv4 `
        -AutomaticMetric Disabled `
        -ErrorAction Stop

    $CurrentMetric = (
        Get-NetIPInterface `
            -InterfaceIndex $script:EthernetIndex `
            -AddressFamily IPv4 `
            -ErrorAction Stop
    ).InterfaceMetric

    if ($CurrentMetric -eq $BackupMetric) {
        $script:Mode = "Backup"
        Write-Log "Starting in BACKUP mode. Metric: $CurrentMetric" "WARNING"
    }
    else {
        $script:Mode = "Primary"

        if ($CurrentMetric -ne $PrimaryMetric) {
            Set-EthernetMetric -Metric $PrimaryMetric
        }

        Write-Log "Starting in PRIMARY mode. Metric: $PrimaryMetric" "SUCCESS"
    }

    Show-Metrics

    Write-Log "Monitoring started."

    # ---------------- MAIN LOOP ----------------

    while ($true) {

        try {

            # Refresh adapter information.

            $AdapterAvailable = Initialize-Ethernet

            $InternetAvailable = $false

            if ($AdapterAvailable) {

                $InternetAvailable = Test-PrimaryInternet
            }

            # ---------------- PRIMARY MODE ----------------

            if ($script:Mode -eq "Primary") {

                if ($InternetAvailable) {

                    $script:FailureCount = 0
                }
                else {

                    $script:FailureCount++

                    Write-Log "Primary internet unavailable. Failure $script:FailureCount/$FailureThreshold" "WARNING"

                    if ($script:FailureCount -ge $FailureThreshold) {

                        if (-not $AdapterAvailable) {

                            Write-Log "Ethernet unavailable. Waiting for recovery." "WARNING"

                            $script:Mode = "Backup"

                            $script:FailureCount = 0
                            $script:SuccessCount = 0
                        }
                        else {

                            Set-EthernetMetric -Metric $BackupMetric

                            $script:Mode = "Backup"

                            $script:FailureCount = 0
                            $script:SuccessCount = 0

                            Write-Log "Internet unavailable. Switching to BACKUP mode."

                            Show-Metrics
                        }
                    }
                }
            }

            # ---------------- BACKUP MODE ----------------

            elseif ($script:Mode -eq "Backup") {

                if ($InternetAvailable) {

                    $script:SuccessCount++

                    if ($script:SuccessCount -ge $SuccessThreshold) {

                        Set-EthernetMetric -Metric $PrimaryMetric

                        $script:Mode = "Primary"

                        $script:FailureCount = 0
                        $script:SuccessCount = 0

                        Write-Log "Internet restored. Switching to PRIMARY mode." "SUCCESS"

                        Show-Metrics
                    }
                }
                else {

                    $script:SuccessCount = 0
                }
            }
        }
        catch {

            Write-Log "Monitoring error: $_" "ERROR"

            $script:FailureCount = 0
            $script:SuccessCount = 0
        }

        if ($script:Mode -eq "Primary") {
            Start-Sleep -Seconds $PrimaryCheckInterval
        }
        else {
            Start-Sleep -Seconds $BackupCheckInterval
        }
    }
}
catch {

    Write-Log "Fatal error: $_" "ERROR"
}
finally {

    if ($MutexOwned -and $script:Mutex) {
        try {
            $script:Mutex.ReleaseMutex()
        }
        catch {
            # Ignore release errors.
        }
    }

    if ($script:Mutex) {
        $script:Mutex.Dispose()
    }
}