
# Configuration
$InterfaceEthernet = "Ethernet"
$TestHosts = @("1.1.1.1", "8.8.8.8") # Multiple independent connectivity targets
$FailThreshold = 3                   # Consecutive failures before switching
$SuccessThreshold = 2                # Consecutive successes before restoring Ethernet

$failCount = 0
$successCount = 0

Write-Host "Network monitoring started..." -ForegroundColor Cyan

while ($true) {
    # Get a valid Ethernet IPv4 address, excluding APIPA and loopback
    $ethIp = Get-NetIPAddress `
        -InterfaceAlias $InterfaceEthernet `
        -AddressFamily IPv4 `
        -AddressState Preferred `
        -ErrorAction SilentlyContinue |
        Where-Object {
            $_.IPAddress -notlike "169.254.*" -and
            $_.IPAddress -ne "127.0.0.1"
        } |
        Select-Object -First 1 -ExpandProperty IPAddress

    $pingSuccess = $false
    if ($ethIp) {
        # Check each target; one successful response is sufficient
        foreach ($hostIp in $TestHosts) {
            ping.exe -S $ethIp $hostIp -n 1 -w 1000 | Out-Null
            if ($LASTEXITCODE -eq 0) {
                $pingSuccess = $true
                break
            }
        }
    }

    $currentMetric = (Get-NetIPInterface -InterfaceAlias $InterfaceEthernet -AddressFamily IPv4).InterfaceMetric

    if (-not $pingSuccess) {
        $successCount = 0
        $failCount++

        # Switch to backup only after consecutive failures
        if ($failCount -ge $FailThreshold -and $currentMetric -eq 10) {
            Set-NetIPInterface -InterfaceAlias $InterfaceEthernet -InterfaceMetric 30
            $time = Get-Date -Format "HH:mm:ss"
            Write-Host "[$time] Ethernet connection lost. Switching to backup..." -ForegroundColor Yellow

            # Reset failure counter after switching
            $failCount = 0
        }
    } else {
        $failCount = 0
        $successCount++

        # Restore Ethernet only after consecutive successes
        if ($successCount -ge $SuccessThreshold -and $currentMetric -ne 10) {
            Set-NetIPInterface -InterfaceAlias $InterfaceEthernet -InterfaceMetric 10
            $time = Get-Date -Format "HH:mm:ss"
            Write-Host "[$time] Ethernet connection restored. Switching to primary..." -ForegroundColor Green

            # Reset success counter after restoring
            $successCount = 0
        }
    }

    # Wait 10 seconds before the next check
    Start-Sleep -Seconds 10
}
