
# ==========================================================
# InternetFailover.ps1
# Version: 1.2.0
# Description: Automatic Internet Failover
# ==========================================================

$Version = "1.2.0"

# ---------------- CONFIGURATION ----------------

$InterfaceEthernet = "Ethernet"

$TestHosts = @(
    "1.1.1.1",
    "8.8.8.8"
)

$PrimaryMetric = 10
$BackupMetric  = 30

$FailThreshold    = 3
$SuccessThreshold = 2

$CheckIntervalPrimary = 10
$CheckIntervalBackup  = 60

$AdapterWaitInterval = 5

$LogFile = Join-Path $PSScriptRoot "InternetFailover.log"

# ---------------- MUTEX ----------------

$MutexName = "Global\InternetFailoverMutex"

$Mutex = $null
$HasMutex = $false

try {

    $Mutex = [System.Threading.Mutex]::new(
        $false,
        $MutexName
    )

    try {
        $HasMutex = $Mutex.WaitOne(0)
    }
    catch [System.Threading.AbandonedMutexException] {

        # Previous process terminated unexpectedly.
        # Mutex is now owned by this process.

        $HasMutex = $true
    }

    if (-not $HasMutex) {
        exit
    }

}
catch {

    Write-Error "Unable to acquire Mutex: $_"
    exit 1
}

# ---------------- MAIN EXECUTION ----------------

try {

    # ---------------- LOGGING ----------------

    function Write-Log {
        param(
            [string]$Message,
            [string]$Level = "INFO"
        )

        $Timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"

        $LogMessage = "[$Timestamp] [$Level] $Message"

        Add-Content -Path $LogFile -Value $LogMessage -Encoding UTF8
    }

    # ---------------- GET ETHERNET IPv4 ----------------

    function Get-EthernetIPv4 {
        param(
            [int]$InterfaceIndex
        )

        $Address = Get-NetIPAddress `
            -InterfaceIndex $InterfaceIndex `
            -AddressFamily IPv4 `
            -AddressState Preferred `
            -ErrorAction Stop |
            Where-Object {
                $_.IPAddress -notmatch '^(169\.254\.|127\.|0\.0\.0\.0$)'
            } |
            Select-Object -First 1 -ExpandProperty IPAddress

        return $Address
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

                    $NewInterfaceIndex = $Adapter.ifIndex

                    $NewEthernetIP = Get-EthernetIPv4 `
                        -InterfaceIndex $NewInterfaceIndex

                    if ($NewEthernetIP) {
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
                elseif (
                    ((Get-Date) - $LastWaitLog).TotalSeconds -ge 60
                ) {

                    Write-Log "Still waiting for Ethernet adapter..." "WARNING"

                    $LastWaitLog = Get-Date
                }

                Start-Sleep -Seconds $AdapterWaitInterval
            }
        }

        return [PSCustomObject]@{
            InterfaceIndex = $NewInterfaceIndex
            EthernetIP     = $NewEthernetIP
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

            if (
                $Adapter.Name -eq $InterfaceEthernet -and
                $Adapter.Status -eq "Up"
            ) {
                return $true
            }

        }
        catch {
            # Adapter or index is unavailable.
        }

        return $false
    }

    # ---------------- SET ETHERNET METRIC ----------------

    function Set-EthernetMetric {
        param(
            [int]$InterfaceIndex,
            [int]$Metric
        )

        Set-NetIPInterface `
            -InterfaceIndex $InterfaceIndex `
            -AddressFamily IPv4 `
            -AutomaticMetric Disabled `
            -InterfaceMetric $Metric `
            -ErrorAction Stop
    }

    # ---------------- INTERNET TEST ----------------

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

    # ---------------- START ----------------

    Write-Log "=========================================="
    Write-Log "InternetFailover started. Version $Version"

    # ---------------- INITIALIZE ETHERNET ----------------

    $EthernetState = Initialize-Ethernet

    $InterfaceIndex = $EthernetState.InterfaceIndex
    $EthernetIP = $EthernetState.EthernetIP

    Write-Log "Ethernet adapter is ready."
    Write-Log "InterfaceIndex: $InterfaceIndex"
    Write-Log "Ethernet IPv4: $EthernetIP"

    # ---------------- INITIALIZE METRIC ----------------

    try {

        Set-NetIPInterface `
            -InterfaceIndex $InterfaceIndex `
            -AddressFamily IPv4 `
            -AutomaticMetric Disabled `
            -ErrorAction Stop

        $CurrentMetric = (
            Get-NetIPInterface `
                -InterfaceIndex $InterfaceIndex `
                -AddressFamily IPv4 `
                -ErrorAction Stop
        ).InterfaceMetric

        if ($CurrentMetric -eq $BackupMetric) {

            $UsingBackup = $true

            Write-Log "Starting in BACKUP mode. Metric: $CurrentMetric"
        }
        else {

            $UsingBackup = $false

            if ($CurrentMetric -ne $PrimaryMetric) {

                Set-EthernetMetric `
                    -InterfaceIndex $InterfaceIndex `
                    -Metric $PrimaryMetric
            }

            Write-Log "Starting in PRIMARY mode. Metric: $PrimaryMetric"
        }

    }
    catch {

        Write-Log "Metric initialization failed: $_" "ERROR"
        throw
    }

    # ---------------- COUNTERS ----------------

    $FailCount = 0
    $SuccessCount = 0

    Write-Log "Monitoring started."

    # ---------------- MAIN LOOP ----------------

    while ($true) {

        try {

            # Get current Ethernet IPv4 address.

            try {

                $EthernetIP = Get-EthernetIPv4 `
                    -InterfaceIndex $InterfaceIndex

            }
            catch {
                $EthernetIP = $null
            }

            # Recover Ethernet if IPv4 is unavailable.

            if (-not $EthernetIP) {

                Write-Log "Ethernet IPv4 unavailable. Reinitializing adapter..." "WARNING"

                $FailCount = 0
                $SuccessCount = 0

                $EthernetState = Initialize-Ethernet

                $InterfaceIndex = $EthernetState.InterfaceIndex
                $EthernetIP = $EthernetState.EthernetIP

                Set-EthernetMetric `
                    -InterfaceIndex $InterfaceIndex `
                    -Metric $(if ($UsingBackup) { $BackupMetric } else { $PrimaryMetric })

                Write-Log "Ethernet recovered."
                Write-Log "New InterfaceIndex: $InterfaceIndex"
                Write-Log "Ethernet IPv4: $EthernetIP"

                continue
            }

            # Test Ethernet connectivity.

            $InternetAvailable = Test-EthernetInternet `
                -SourceAddress $EthernetIP

            # ---------- INTERNET AVAILABLE ----------

            if ($InternetAvailable) {

                $FailCount = 0
                $SuccessCount++

                if (
                    $UsingBackup -and
                    $SuccessCount -ge $SuccessThreshold
                ) {

                    Set-EthernetMetric `
                        -InterfaceIndex $InterfaceIndex `
                        -Metric $PrimaryMetric

                    $UsingBackup = $false

                    Write-Log "Internet restored. Switching to PRIMARY mode. Metric: $PrimaryMetric"

                    $SuccessCount = 0
                    $FailCount = 0
                }
            }

            # ---------- INTERNET UNAVAILABLE ----------

            else {

                $SuccessCount = 0
                $FailCount++

                if (
                    (-not $UsingBackup) -and
                    $FailCount -ge $FailThreshold
                ) {

                    # Verify that the Ethernet adapter is still valid.

                    $AdapterAvailable = Test-EthernetAdapter `
                        -InterfaceIndex $InterfaceIndex

                    if (-not $AdapterAvailable) {

                        Write-Log "Ethernet adapter unavailable. Reinitializing..." "WARNING"

                        $FailCount = 0
                        $SuccessCount = 0

                        $EthernetState = Initialize-Ethernet

                        $InterfaceIndex = $EthernetState.InterfaceIndex
                        $EthernetIP = $EthernetState.EthernetIP

                        Set-EthernetMetric `
                            -InterfaceIndex $InterfaceIndex `
                            -Metric $(if ($UsingBackup) { $BackupMetric } else { $PrimaryMetric })

                        Write-Log "Ethernet recovered."
                        Write-Log "New InterfaceIndex: $InterfaceIndex"
                        Write-Log "Ethernet IPv4: $EthernetIP"

                        continue
                    }

                    # Ethernet is available, but internet is not.

                    Set-EthernetMetric `
                        -InterfaceIndex $InterfaceIndex `
                        -Metric $BackupMetric

                    $UsingBackup = $true

                    Write-Log "Internet unavailable. Switching to BACKUP mode. Metric: $BackupMetric"

                    $FailCount = 0
                    $SuccessCount = 0
                }
            }

        }
        catch {

            Write-Log "Monitoring error: $_" "ERROR"

            $FailCount = 0
            $SuccessCount = 0
        }

        # ---------- DYNAMIC CHECK INTERVAL ----------

        if ($UsingBackup) {
            Start-Sleep -Seconds $CheckIntervalBackup
        }
        else {
            Start-Sleep -Seconds $CheckIntervalPrimary
        }
    }

}
catch {

    Write-Error "Fatal error: $_"

}
finally {

    # ---------------- RELEASE MUTEX ----------------

    if ($HasMutex -and $null -ne $Mutex) {

        try {
            $Mutex.ReleaseMutex()
        }
        catch {
            # Ignore release errors.
        }
    }

    if ($null -ne $Mutex) {
        $Mutex.Dispose()
    }
}