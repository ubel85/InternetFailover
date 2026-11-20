$Provider = "Ethernet"
$USB = "Ethernet 2"

function Test-InternetViaInterface($Alias) {
    try {
        $IP = Get-NetIPAddress -InterfaceAlias $Alias -AddressFamily IPv4 |
            Where-Object {
                $_.IPAddress -notlike "169.254.*" -and
                $_.IPAddress -ne "127.0.0.1"
            } |
            Select-Object -First 1 -ExpandProperty IPAddress

        if (-not $IP) { return $false }

        $client = New-Object System.Net.Sockets.TcpClient
        $localIP = [System.Net.IPAddress]::Parse($IP)
        $client.Client.Bind(
            [System.Net.IPEndPoint]::new($localIP, 0)
        )

        $async = $client.BeginConnect("1.1.1.1", 443, $null, $null)
        $success = $async.AsyncWaitHandle.WaitOne(5000, $false)

        if ($success -and $client.Connected) {
            $client.EndConnect($async)
            $client.Close()
            return $true
        }

        $client.Close()
        return $false
    }
    catch {
        return $false
    }
}

while ($true) {
    $ProviderOK = Test-InternetViaInterface $Provider
    $USBOK = Test-InternetViaInterface $USB

    if ($ProviderOK) {
        Set-NetIPInterface -InterfaceAlias $Provider -AddressFamily IPv4 -InterfaceMetric 10
        Set-NetIPInterface -InterfaceAlias $USB -AddressFamily IPv4 -InterfaceMetric 50
        Write-Host "Provider: PRIMARY"
    }
    elseif ($USBOK) {
        Set-NetIPInterface -InterfaceAlias $Provider -AddressFamily IPv4 -InterfaceMetric 50
        Set-NetIPInterface -InterfaceAlias $USB -AddressFamily IPv4 -InterfaceMetric 10
        Write-Host "USB: BACKUP"
    }
    else {
        Write-Host "Both connections unavailable"
    }

    Start-Sleep -Seconds 300
}