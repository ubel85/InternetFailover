
# ==================================================
# InternetFailover v1.0.0
# Automatic Ethernet / Mobile Internet Switching
# ==================================================

# ================= CONFIGURATION =================

$Version = "1.0.0"

$InterfaceEthernet = "Ethernet"

# Connectivity test hosts
$TestHosts = @("1.1.1.1", "8.8.8.8")

# Network interface metrics
$PrimaryMetric = 10
$BackupMetric  = 30

# Consecutive check thresholds
$FailThreshold    = 3
$SuccessThreshold = 2

# Check interval (seconds)
$CheckInterval = 10
$AdapterWaitInterval = 5

# Log file located next to the script
$LogFile = Join-Path $PSScriptRoot "InternetFailover.log"


# ================= LOGGING =======================

function Write-Log {
    param(
        [string]$Message,
        [string]$Level = "INFO"
    )

    $time = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $entry = "[$time] [$Level] $Message"

    try {
        Add-Content -Path $LogFile -Value $entry -Encoding UTF8
    }
    catch {
        Write-Warning "Failed to write log: $_"
    }
}


# ================= GET ETHERNET IPv4 ==============

function Get-EthernetIPv4 {
    param(
        [int]$InterfaceIndex
    )

    $Address = Get-NetIPAddress `
        -InterfaceIndex $InterfaceIndex `
        -AddressFamily IPv4 `
        -AddressState Preferred `
        -ErrorAction SilentlyContinue |
        Where-Object {
            $_.IPAddress -notmatch '^(169\.254\.|127\.|0\.0\.0\.0$)'
        } |
        Select-Object -First 1 -ExpandProperty IPAddress

    return $Address
}


# ================= INTERNET TEST =================

function Test-EthernetInternet {
    param(
        [string]$SourceAddress
    )

    foreach ($HostIP in $TestHosts) {

        & "$env:SystemRoot\System32\ping.exe" `
            -4 `
            -S $SourceAddress `
            -n 1 `
            -w 1000 `
            $HostIP *> $null

        if ($LASTEXITCODE -eq 0) {
            return $true
        }
    }

    return $false
}


# ================= INITIALIZATION ================

Write-Log "=========================================="
Write-Log "InternetFailover v$Version started."

$AdapterReady = $false
$LastWaitLog = Get-Date
$WaitMessageWritten = $false

while (-not $AdapterReady) {

    try {

        $adapter = Get-NetAdapter `
            -Name $InterfaceEthernet `
            -ErrorAction Stop

        if ($adapter.Status -eq "Up") {

            $interfaceIndex = $adapter.ifIndex

            $ethIp = Get-EthernetIPv4 `
                -InterfaceIndex $interfaceIndex

            if ($ethIp) {
                $AdapterReady = $true
            }
        }
    }
    catch {
        # Adapter is not ready yet.
    }

    if (-not $AdapterReady) {

        if (-not $WaitMessageWritten) {

            Write-Log "Waiting for Ethernet adapter and IPv4 address..."

            $WaitMessageWritten = $true
            $LastWaitLog = Get-Date
        }
        elseif (((Get-Date) - $LastWaitLog).TotalSeconds -ge 60) {

            Write-Log "Still waiting for Ethernet adapter..."

            $LastWaitLog = Get-Date
        }

        Start-Sleep -Seconds $AdapterWaitInterval
    }
}

Write-Log "Ethernet adapter is ready."
Write-Log "InterfaceIndex: $interfaceIndex"
Write-Log "Ethernet IPv4: $ethIp"

$failCount = 0
$successCount = 0

Write-Log "Network monitoring started."


# ================= MAIN LOOP =====================

while ($true) {

    # Get the current valid Ethernet IPv4 address

    $ethIp = Get-EthernetIPv4 -InterfaceIndex $interfaceIndex


    # Check connectivity specifically through Ethernet

    $internetAvailable = $false

    if ($ethIp) {
        $internetAvailable = Test-EthernetInternet -SourceAddress $ethIp
    }


    # Get the current Ethernet interface metric

    $interface = Get-NetIPInterface `
        -InterfaceIndex $interfaceIndex `
        -AddressFamily IPv4 `
        -ErrorAction SilentlyContinue

    if (-not $interface) {

        Write-Log "Failed to retrieve Ethernet interface settings." "ERROR"

        Start-Sleep -Seconds $CheckInterval
        continue
    }

    $currentMetric = $interface.InterfaceMetric


    # ==============================================
    # ETHERNET CONNECTION LOST
    # ==============================================

    if (-not $internetAvailable) {

        $successCount = 0
        $failCount++

        if ($failCount -ge $FailThreshold -and
            $currentMetric -eq $PrimaryMetric) {

            try {

                Set-NetIPInterface `
                    -InterfaceIndex $interfaceIndex `
                    -AddressFamily IPv4 `
                    -AutomaticMetric Disabled `
                    -InterfaceMetric $BackupMetric `
                    -ErrorAction Stop

                Write-Log "Ethernet connection lost. Switching to backup." "WARNING"

                $failCount = 0
                $successCount = 0
            }
            catch {

                Write-Log "Failover error: $_" "ERROR"
            }
        }
    }


    # ==============================================
    # ETHERNET CONNECTION RESTORED
    # ==============================================

    else {

        $failCount = 0
        $successCount++

        if ($successCount -ge $SuccessThreshold -and
            $currentMetric -eq $BackupMetric) {

            try {

                Set-NetIPInterface `
                    -InterfaceIndex $interfaceIndex `
                    -AddressFamily IPv4 `
                    -AutomaticMetric Disabled `
                    -InterfaceMetric $PrimaryMetric `
                    -ErrorAction Stop

                Write-Log "Ethernet connection restored. Switching to primary." "SUCCESS"

                $failCount = 0
                $successCount = 0
            }
            catch {

                Write-Log "Primary restoration error: $_" "ERROR"
            }
        }
    }


    # ==============================================
    # WAIT BEFORE NEXT CHECK
    # ==============================================

    Start-Sleep -Seconds $CheckInterval
}
