
# ============================================================
# InternetFailover v1.3.1
# Console and file logging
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

# ---------------- GLOBAL VARIABLES ----------------

$script:EthernetIndex = $null
$script:EthernetIP = $null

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

# ---------------- ADAPTER INITIALIZATION ----------------

function Initialize-Ethernet {

    try {
        $Adapter = Get-NetAdapter `
            -Name $InterfaceEthernet `
            -ErrorAction Stop

        if ($Adapter.Status -ne "Up") {
            $script:EthernetIndex = $Adapter.InterfaceIndex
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
            $script:EthernetIndex = $Adapter.InterfaceIndex
            $script:EthernetIP = $null
            return $false
        }

        $script:EthernetIndex = $Adapter.InterfaceIndex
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

        Write-Log "Ethernet metric changed to $Metric." "SUCCESS"
        return $true
    }
    catch {
        Write-Log "Metric change failed: $($_.Exception.Message)" "ERROR"
        return $false
    }
}

# ---------------- SHOW METRICS ----------------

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

try {

    # Mutex protection

    $script:Mutex = New-Object System.Threading.Mutex(
        $false,
        $MutexName
    )

    try {
        $MutexAcquired = $script:Mutex.WaitOne(0)
    }
    catch [System.Threading.AbandonedMutexException] {
        $MutexAcquired = $true
    }

    if (-not $MutexAcquired) {
        Write-Log "Another InternetFailover instance is already running." "WARNING"
        return
    }

    Initialize-Log

    Write-Log "========================================" "SUCCESS"
    Write-Log "InternetFailover v1.3.1 started."
    Write-Log "Console and file logging enabled."
    Write-Log "========================================" "SUCCESS"

    # Initial adapter initialization

    $WaitingForEthernet = $false

    while (-not (Initialize-Ethernet)) {

        if (-not $WaitingForEthernet) {
            Write-Log "Waiting for Ethernet adapter and IPv4 address..." "WARNING"
            $WaitingForEthernet = $true
        }

        Start-Sleep -Seconds $AdapterRetryInterval
    }

    Write-Log "Ethernet initialized. IP: $script:EthernetIP" "SUCCESS"

    # Initial metric detection

    $CurrentMetric = Get-NetIPInterface `
        -InterfaceIndex $script:EthernetIndex `
        -AddressFamily IPv4 |
        Select-Object -ExpandProperty InterfaceMetric

    if ($CurrentMetric -ge $BackupMetric) {
        $script:Mode = "Backup"
        Write-Log "Initial mode: BACKUP. Ethernet metric: $CurrentMetric" "WARNING"
    }
    else {
        $script:Mode = "Primary"
        Write-Log "Initial mode: PRIMARY. Ethernet metric: $CurrentMetric" "SUCCESS"
    }

    Show-Metrics

    $AdapterWasUnavailable = $false

    # Main monitoring loop

    while ($true) {

        if ($script:Mode -eq "Primary") {
            Start-Sleep -Seconds $PrimaryCheckInterval
        }
        else {
            Start-Sleep -Seconds $BackupCheckInterval
        }

        Write-Log "Checking primary internet..."

        $AdapterAvailable = Initialize-Ethernet

        if (-not $AdapterAvailable) {

            if (-not $AdapterWasUnavailable) {
                Write-Log "Ethernet unavailable." "WARNING"
                $AdapterWasUnavailable = $true
            }

            $InternetAvailable = $false
        }
        else {

            if ($AdapterWasUnavailable) {
                Write-Log "Ethernet adapter restored." "SUCCESS"
                $AdapterWasUnavailable = $false
            }

            # Keep Ethernet at backup priority while in BACKUP mode.
            if ($script:Mode -eq "Backup") {

                $CurrentMetric = Get-NetIPInterface `
                    -InterfaceIndex $script:EthernetIndex `
                    -AddressFamily IPv4 `
                    -ErrorAction Stop |
                    Select-Object -ExpandProperty InterfaceMetric

                if ($CurrentMetric -ne $BackupMetric) {

                    if (Set-EthernetMetric -Metric $BackupMetric) {
                        Show-Metrics
                    }
                }
            }

            $InternetAvailable = Test-PrimaryInternet
        }

        # PRIMARY MODE

        if ($script:Mode -eq "Primary") {

            if ($InternetAvailable) {
                $script:FailureCount = 0
                Write-Log "Primary internet is available." "SUCCESS"
            }
            else {
                $script:FailureCount++

                Write-Log "Primary internet unavailable. Failure $script:FailureCount/$FailureThreshold" "WARNING"

                if ($script:FailureCount -ge $FailureThreshold) {

                    if (-not $AdapterAvailable) {

                        Write-Log "Failure threshold reached. Entering BACKUP mode while Ethernet is unavailable." "WARNING"

                        $script:Mode = "Backup"
                        $script:FailureCount = 0
                        $script:SuccessCount = 0
                    }
                    else {

                        Write-Log "Failure threshold reached. Switching to BACKUP." "WARNING"

                        if (Set-EthernetMetric -Metric $BackupMetric) {
                            $script:Mode = "Backup"
                            $script:FailureCount = 0
                            $script:SuccessCount = 0
                            Show-Metrics
                        }
                    }
                }
            }
        }

        # BACKUP MODE

        elseif ($script:Mode -eq "Backup") {

            if ($InternetAvailable) {
                $script:SuccessCount++

                Write-Log "Primary internet restored. Success $script:SuccessCount/$SuccessThreshold" "SUCCESS"

                if ($script:SuccessCount -ge $SuccessThreshold) {

                    Write-Log "Success threshold reached. Switching to PRIMARY." "SUCCESS"

                    if (Set-EthernetMetric -Metric $PrimaryMetric) {
                        $script:Mode = "Primary"
                        $script:FailureCount = 0
                        $script:SuccessCount = 0
                        Show-Metrics
                    }
                }
            }
            else {
                $script:SuccessCount = 0
                Write-Log "Primary internet still unavailable. Staying on BACKUP." "WARNING"
            }
        }
    }
}
catch {
    Write-Log "Fatal error: $($_.Exception.Message)" "ERROR"
}
finally {

    if ($script:Mutex) {
        try {
            $script:Mutex.ReleaseMutex()
        }
        catch {}

        $script:Mutex.Dispose()
    }

    Write-Log "InternetFailover stopped." "WARNING"
}
