
# Configuration
$InterfaceEthernet = "Ethernet" # Exact name of the wired network interface
$TestHost = "1.1.1.1"           # External host for connectivity checks

Write-Host "Network monitoring started..." -ForegroundColor Cyan

while ($true) {
    # Get the Ethernet IP address to test connectivity through this interface
    $ethIp = (Get-NetIPAddress -InterfaceAlias $InterfaceEthernet -AddressFamily IPv4 -ErrorAction SilentlyContinue).IPAddress

    $ping = $false
    if ($ethIp) {
        # Ping using the Ethernet source IP, even when the phone connection is active
        ping.exe -S $ethIp $TestHost -n 1 -w 1000 | Out-Null
        if ($LASTEXITCODE -eq 0) { $ping = $true }
    }

    # Get the current Ethernet interface metric
    $currentMetric = (Get-NetIPInterface -InterfaceAlias $InterfaceEthernet -AddressFamily IPv4).InterfaceMetric

    if (-not $ping) {
        # If Ethernet connectivity is lost and the metric is still 10
        if ($currentMetric -eq 10) {
            Set-NetIPInterface -InterfaceAlias $InterfaceEthernet -InterfaceMetric 30
            $time = Get-Date -Format "HH:mm:ss"
            Write-Host "[$time] Ethernet connection lost. Switching to backup..." -ForegroundColor Yellow
        }
    } else {
        # If Ethernet connectivity is restored and its metric was changed
        if ($currentMetric -ne 10) {
            Set-NetIPInterface -InterfaceAlias $InterfaceEthernet -InterfaceMetric 10
            $time = Get-Date -Format "HH:mm:ss"
            Write-Host "[$time] Ethernet connection restored. Switching to primary..." -ForegroundColor Green
        }
    }

    # Wait 10 seconds before the next check
    Start-Sleep -Seconds 10
}
