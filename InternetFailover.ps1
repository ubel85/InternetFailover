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

        return Test-NetConnection `
            -ComputerName "1.1.1.1" `
            -Port 443 `
            -ConstrainSourceAddress $IP `
            -InformationLevel Quiet `
            -WarningAction SilentlyContinue
    }
    catch {
        return $false
    }
}

while ($true) {
    $ProviderOK = Test-InternetViaInterface $Provider
    $USBOK = Test-InternetViaInterface $USB

    if ($ProviderOK) {
        Set-NetIPInterface -InterfaceAlias $Provider `
            -AddressFamily IPv4 -InterfaceMetric 10

        Set-NetIPInterface -InterfaceAlias $USB `
            -AddressFamily IPv4 -InterfaceMetric 50

        Write-Host "$(Get-Date -Format T) Провайдер — основний"
    }
    elseif ($USBOK) {
        Set-NetIPInterface -InterfaceAlias $Provider `
            -AddressFamily IPv4 -InterfaceMetric 50

        Set-NetIPInterface -InterfaceAlias $USB `
            -AddressFamily IPv4 -InterfaceMetric 10

        Write-Host "$(Get-Date -Format T) USB — резервний канал"
    }
    else {
        Write-Host "$(Get-Date -Format T) Обидва канали недоступні"
    }

    Start-Sleep -Seconds 10
}