
# ==========================================
# CONFIGURATION
# ==========================================

$InterfaceEthernet = "Ethernet"

# Connectivity test hosts
$TestHosts = @("1.1.1.1", "8.8.8.8")

# Interface metrics
$PrimaryMetric = 10
$BackupMetric  = 30

# Consecutive check thresholds
$FailThreshold    = 3
$SuccessThreshold = 2

# Check interval
$CheckInterval = 10

# ==========================================
# INITIALIZATION
# ==========================================

$failCount = 0
$successCount = 0

try {
    $adapter = Get-NetAdapter -Name $InterfaceEthernet -ErrorAction Stop
    $interfaceIndex = $adapter.ifIndex

    $interface = Get-NetIPInterface `
        -InterfaceIndex $interfaceIndex `
        -AddressFamily IPv4 `
        -ErrorAction Stop

    Write-Host "Network monitoring started." -ForegroundColor Cyan
    Write-Host "Ethernet: $InterfaceEthernet" -ForegroundColor Gray
    Write-Host "Current metric: $($interface.InterfaceMetric)" -ForegroundColor Gray
}
catch {
    Write-Host "Initialization error: $_" -ForegroundColor Red
    exit
}

# ==========================================
# MAIN LOOP
# ==========================================

while ($true) {

    # Get the current valid Ethernet IPv4 address

    $ethIp = Get-NetIPAddress `
        -InterfaceIndex $interfaceIndex `
        -AddressFamily IPv4 `
        -AddressState Preferred `
        -ErrorAction SilentlyContinue |
        Where-Object {
            $_.IPAddress -notmatch '^(169\.254\.|127\.|0\.0\.0\.0$)'
        } |
        Select-Object -First 1 -ExpandProperty IPAddress

    # ======================================
    # ETHERNET CONNECTIVITY CHECK
    # ======================================

    $internetAvailable = $false

    if ($ethIp) {

        foreach ($hostIp in $TestHosts) {

            ping.exe -S $ethIp $hostIp -n 1 -w 1000 | Out-Null

            if ($LASTEXITCODE -eq 0) {
                $internetAvailable = $true
                break
            }
        }
    }

    # ======================================
    # CURRENT INTERFACE METRIC
    # ======================================

    $interface = Get-NetIPInterface `
        -InterfaceIndex $interfaceIndex `
        -AddressFamily IPv4 `
        -ErrorAction SilentlyContinue

    if (-not $interface) {
        Write-Host "Failed to retrieve Ethernet interface settings." -ForegroundColor Red
        Start-Sleep -Seconds $CheckInterval
        continue
    }

    $currentMetric = $interface.InterfaceMetric

    # ======================================
    # ETHERNET CONNECTION LOST
    # ======================================

    if (-not $internetAvailable) {

        $successCount = 0
        $failCount++

        if ($failCount -ge $FailThreshold -and
            $currentMetric -ne $BackupMetric) {

            try {
                Set-NetIPInterface `
                    -InterfaceIndex $interfaceIndex `
                    -AddressFamily IPv4 `
                    -AutomaticMetric Disabled `
                    -InterfaceMetric $BackupMetric `
                    -ErrorAction Stop

                $time = Get-Date -Format "HH:mm:ss"

                Write-Host "[$time] Ethernet connection lost. Switching to backup." -ForegroundColor Yellow

                $failCount = 0
                $successCount = 0
            }
            catch {
                Write-Host "Failover error: $_" -ForegroundColor Red
            }
        }
    }

    # ======================================
    # ETHERNET CONNECTION RESTORED
    # ======================================

    else {

        $failCount = 0
        $successCount++

        if ($successCount -ge $SuccessThreshold -and
            $currentMetric -ne $PrimaryMetric) {

            try {
                Set-NetIPInterface `
                    -InterfaceIndex $interfaceIndex `
                    -AddressFamily IPv4 `
                    -AutomaticMetric Disabled `
                    -InterfaceMetric $PrimaryMetric `
                    -ErrorAction Stop

                $time = Get-Date -Format "HH:mm:ss"

                Write-Host "[$time] Ethernet connection restored. Switching to primary." -ForegroundColor Green

                $failCount = 0
                $successCount = 0
            }
            catch {
                Write-Host "Primary restoration error: $_" -ForegroundColor Red
            }
        }
    }

    # ======================================
    # WAIT BEFORE NEXT CHECK
    # ======================================

    Start-Sleep -Seconds $CheckInterval
}
