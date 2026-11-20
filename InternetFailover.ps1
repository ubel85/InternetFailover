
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

$LogFile = Join-Path $PSScriptRoot "InternetFailover.log"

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

    try {
        $Time = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
        $LogMessage = "[$Time] [$Level] $Message"

        Add-Content `
            -Path $LogFile `
            -Value $LogMessage `
            -Encoding UTF8 `
            -ErrorAction Stop
    }
    catch {
        # Logging failure must not stop monitoring.
    }
}

# ---------------- GET ETHERNET IPv4 ----------------

function Get-EthernetIPv4 {
    param(
        [int]$InterfaceIndex
    )

    Get-NetIPAddress `
        -InterfaceIndex $InterfaceIndex `
        -AddressFamily IPv4 `
        -AddressState Preferred `
        -ErrorAction Stop |
        Where-Object {
            $_.IPAddress -notmatch '^(169\.254\.|127\.|0\.0\.0\.0$)'
        } |
        Select-Object -First 1 -ExpandProperty IPAddress
}

# ---------------- INITIALIZE ETHERNET ----------------

function Initialize-Ethernet {

    $AdapterReady = $false
    $LastWaitLog = Get-Date
    $WaitMessageWritten = $false

    while (-not $AdapterReady) {

        try {
            $Adapter = Get-NetAdapter `
                -Name $InterfaceEthernet `
                -ErrorAction Stop

            if ($Adapter.Status -eq "Up") {

                $script:EthernetIndex = $Adapter.ifIndex

                $script:EthernetIP = Get-EthernetIPv4 `
                    -InterfaceIndex $script:EthernetIndex

                if ($script:EthernetIP) {
                    $AdapterReady = $true
                }
            }
        }
        catch {
            # Adapter is unavailable.
        }

        if (-not $AdapterReady) {

            if (-not $WaitMessageWritten) {
                Write-Log "Waiting for Ethernet adapter and IPv4 address..." "WARNING"
                $WaitMessageWritten = $true
                $LastWaitLog = Get-Date
            }
            elseif (((Get-Date) - $LastWaitLog).TotalSeconds -ge 60) {
                Write-Log "Still waiting for Ethernet adapter..." "WARNING"
                $LastWaitLog = Get-Date
            }

            Start-Sleep -Seconds $AdapterRetryInterval
        }
    }

    return [PSCustomObject]@{
        InterfaceIndex = $script:EthernetIndex
        EthernetIP = $script:EthernetIP
    }
}

# ---------------- TEST ETHERNET ADAPTER ----------------

function Test-EthernetAdapter {
    param(
        [int]$InterfaceIndex
    )

    try {
        $Adapter = Get-NetAdapter `
            -InterfaceIndex $InterfaceIndex `
            -ErrorAction Stop

        return (
            $Adapter.Name -eq $InterfaceEthernet -and
            $Adapter.Status -eq "Up"
        )
    }
    catch {
        return $false
    }
}

# ---------------- INTERNET TEST ----------------

function Test-EthernetInternet {
    param(
        [string]$SourceAddress
    )

    foreach ($HostAddress in $TestHosts) {

        & "$env:SystemRoot\System32\ping.exe" `
            -4 `
            -S $SourceAddress `
            -n 1 `
            -w $PingTimeout `
            $HostAddress *> $null

        if ($LASTEXITCODE -eq 0) {
            return $true
        }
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

# ---------------- START ----------------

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
        return
    }

    # Initialize log.

    try {
        Set-Content `
            -Path $LogFile `
            -Value "" `
            -Encoding UTF8 `
            -ErrorAction Stop
    }
    catch {
        Write-Warning "Unable to initialize log file: $_"
    }

    Write-Log "=========================================="
    Write-Log "InternetFailover started."

    # Initialize Ethernet.

    $EthernetState = Initialize-Ethernet

    Write-Log "Ethernet adapter is ready."
    Write-Log "InterfaceIndex: $script:EthernetIndex"
    Write-Log "Ethernet IPv4: $script:EthernetIP"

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
        Write-Log "Starting in BACKUP mode. Metric: $CurrentMetric"
    }
    else {
        $script:Mode = "Primary"

        if ($CurrentMetric -ne $PrimaryMetric) {
            Set-EthernetMetric -Metric $PrimaryMetric
        }

        Write-Log "Starting in PRIMARY mode. Metric: $PrimaryMetric"
    }

    Write-Log "Monitoring started."

    # ---------------- MAIN LOOP ----------------

    while ($true) {

        try {

            try {
                $script:EthernetIP = Get-EthernetIPv4 `
                    -InterfaceIndex $script:EthernetIndex
            }
            catch {
                $script:EthernetIP = $null
            }

            if (-not $script:EthernetIP) {

                Write-Log "Ethernet IPv4 unavailable. Reinitializing adapter..." "WARNING"

                $script:FailureCount = 0
                $script:SuccessCount = 0

                $EthernetState = Initialize-Ethernet

                if ($script:Mode -eq "Backup") {
                    Set-EthernetMetric -Metric $BackupMetric
                }
                else {
                    Set-EthernetMetric -Metric $PrimaryMetric
                }

                Write-Log "Ethernet recovered."
                continue
            }

            $InternetAvailable = Test-EthernetInternet `
                -SourceAddress $script:EthernetIP

            if ($InternetAvailable) {

                $script:FailureCount = 0
                $script:SuccessCount++

                if (
                    $script:Mode -eq "Backup" -and
                    $script:SuccessCount -ge $SuccessThreshold
                ) {

                    Set-EthernetMetric -Metric $PrimaryMetric

                    $script:Mode = "Primary"
                    $script:FailureCount = 0
                    $script:SuccessCount = 0

                    Write-Log "Internet restored. Switching to PRIMARY mode."
                }
            }
            else {

                $script:SuccessCount = 0
                $script:FailureCount++

                if (
                    $script:Mode -eq "Primary" -and
                    $script:FailureCount -ge $FailureThreshold
                ) {

                    if (-not (Test-EthernetAdapter -InterfaceIndex $script:EthernetIndex)) {

                        Write-Log "Ethernet adapter unavailable. Reinitializing..." "WARNING"

                        $script:FailureCount = 0
                        $script:SuccessCount = 0

                        $EthernetState = Initialize-Ethernet

                        if ($script:Mode -eq "Backup") {
                            Set-EthernetMetric -Metric $BackupMetric
                        }
                        else {
                            Set-EthernetMetric -Metric $PrimaryMetric
                        }

                        Write-Log "Ethernet recovered."
                        continue
                    }

                    Set-EthernetMetric -Metric $BackupMetric

                    $script:Mode = "Backup"
                    $script:FailureCount = 0
                    $script:SuccessCount = 0

                    Write-Log "Internet unavailable. Switching to BACKUP mode."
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