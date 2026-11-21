
# ============================================================
# InternetFailover - Windows Toast Notifications
# Windows PowerShell 5.1+
# ============================================================

# -------------------- CONFIGURATION -------------------------

$AppID = "InternetFailover"

$ToastTitle = "InternetFailover"

$ToastGreenMessage1 = "Status: Ethernet Online"
$ToastGreenMessage2 = "Primary channel restored"

$ToastRedMessage1 = "Status: Ethernet Offline"
$ToastRedMessage2 = "Backup channel activated"

# -------------------- ICON BASE64 ---------------------------

$IconGreenBase64 = @"

"@

$IconRedBase64 = @"

"@

$IconYellowBase64 = @"

"@

# -------------------- STATE ---------------------------------

$script:ToastAvailable = $false
$script:Notifier = $null

$script:IconGreenUri = $null
$script:IconRedUri = $null
$script:IconYellowUri = $null

# -------------------- ICON FUNCTION -------------------------

function Save-ToastIcon {
    param(
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Base64,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$FileName
    )

    $Base64 = $Base64 -replace '\s', ''

    try {
        $Bytes = [Convert]::FromBase64String($Base64)
    }
    catch {
        throw "Invalid Base64 for ${FileName}: $($_.Exception.Message)"
    }

    if ($Bytes.Length -lt 8) {
        throw "File $FileName is too small to be a PNG."
    }

    $Signature = [BitConverter]::ToString($Bytes[0..7])

    if ($Signature -ne "89-50-4E-47-0D-0A-1A-0A") {
        throw "File $FileName does not have a valid PNG signature."
    }

    $IconDirectory = Join-Path $env:LOCALAPPDATA "InternetFailover"

    if (-not (Test-Path -LiteralPath $IconDirectory)) {
        New-Item -ItemType Directory `
            -Path $IconDirectory `
            -Force `
            -ErrorAction Stop | Out-Null
    }

    $Path = Join-Path $IconDirectory $FileName

    $WriteRequired = $true

    if (Test-Path -LiteralPath $Path -PathType Leaf) {

        $ExistingBytes = [IO.File]::ReadAllBytes($Path)

        if ($ExistingBytes.Length -eq $Bytes.Length) {

            $WriteRequired = $false

            for ($i = 0; $i -lt $Bytes.Length; $i++) {
                if ($ExistingBytes[$i] -ne $Bytes[$i]) {
                    $WriteRequired = $true
                    break
                }
            }
        }
    }

    if ($WriteRequired) {
        [IO.File]::WriteAllBytes($Path, $Bytes)
    }

    return ([System.Uri]::new($Path)).AbsoluteUri
}

# -------------------- INITIALIZATION ------------------------

function Initialize-ToastNotifications {

    $script:ToastAvailable = $false
    $script:Notifier = $null

    try {
        $script:IconGreenUri = Save-ToastIcon `
            -Base64 $IconGreenBase64 `
            -FileName "InternetFailover-Green.png"

        $script:IconRedUri = Save-ToastIcon `
            -Base64 $IconRedBase64 `
            -FileName "InternetFailover-Red.png"

        $script:IconYellowUri = Save-ToastIcon `
            -Base64 $IconYellowBase64 `
            -FileName "InternetFailover-Yellow.png"

        [Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null
        [Windows.UI.Notifications.ToastNotification, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null
        [Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] | Out-Null

        $script:Notifier = [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($AppID)

        if ($null -eq $script:Notifier) {
            throw "Failed to create toast notifier."
        }

        if ($script:Notifier.Setting -ne "Enabled") {
            throw "InternetFailover toast notifications are disabled."
        }

        $script:ToastAvailable = $true
    }
    catch {
        $script:ToastAvailable = $false
        $script:Notifier = $null

        Write-Warning "Toast initialization failed: $($_.Exception.Message)"
    }
}

# -------------------- TOAST FUNCTION ------------------------

function Show-Toast {
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet("Green", "Red", "Yellow")]
        [string]$Type,

        [string]$Title = $ToastTitle,

        [string]$Message1,

        [string]$Message2
    )

    if (-not $script:ToastAvailable -or $null -eq $script:Notifier) {
        return
    }

    try {
        switch ($Type) {
            "Green" {
                $IconUri = $script:IconGreenUri

                if (-not $Message1) {
                    $Message1 = $ToastGreenMessage1
                }

                if (-not $Message2) {
                    $Message2 = $ToastGreenMessage2
                }
            }

            "Red" {
                $IconUri = $script:IconRedUri

                if (-not $Message1) {
                    $Message1 = $ToastRedMessage1
                }

                if (-not $Message2) {
                    $Message2 = $ToastRedMessage2
                }
            }

            "Yellow" {
                $IconUri = $script:IconYellowUri

                if (-not $Message1) {
                    $Message1 = "Information notification"
                }
            }
        }

        $SafeTitle = [System.Security.SecurityElement]::Escape($Title)
        $SafeMessage1 = [System.Security.SecurityElement]::Escape($Message1)
        $SafeMessage2 = [System.Security.SecurityElement]::Escape($Message2)

        $Xml = @"
<toast duration="long">
    <visual>
        <binding template="ToastGeneric">
            <image placement="appLogoOverride" hint-crop="circle" src="$IconUri"/>
            <text>$SafeTitle</text>
            <text>$SafeMessage1</text>
            <text>$SafeMessage2</text>
        </binding>
    </visual>
</toast>
"@

        $ToastXml = New-Object Windows.Data.Xml.Dom.XmlDocument
        $ToastXml.LoadXml($Xml)

        $Toast = [Windows.UI.Notifications.ToastNotification]::new($ToastXml)

        $script:Notifier.Show($Toast)
    }
    catch {
        Write-Warning "Toast notification failed: $($_.Exception.Message)"
    }
}

# -------------------- STARTUP -------------------------------

Initialize-ToastNotifications

# -------------------- TEST EXAMPLES -------------------------

# Show-Toast -Type Green
# Show-Toast -Type Red
# Show-Toast -Type Yellow
