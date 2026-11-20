
# ============================================================
# InternetFailover - Windows Toast Notifications
# Windows PowerShell 5.1+
# ============================================================

# -------------------- CONFIGURATION -------------------------

$AppID = "{1AC14E77-02E7-4E5D-B744-2EB1AE5198B7}\WindowsPowerShell\v1.0\powershell.exe"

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

    $Path = Join-Path $env:TEMP $FileName

    [IO.File]::WriteAllBytes($Path, $Bytes)

    return ([System.Uri]::new($Path)).AbsoluteUri
}

# -------------------- ICON INITIALIZATION -------------------

$IconGreenUri = Save-ToastIcon `
    -Base64 $IconGreenBase64 `
    -FileName "InternetFailover-Green.png"

$IconRedUri = Save-ToastIcon `
    -Base64 $IconRedBase64 `
    -FileName "InternetFailover-Red.png"

$IconYellowUri = Save-ToastIcon `
    -Base64 $IconYellowBase64 `
    -FileName "InternetFailover-Yellow.png"

# -------------------- WINDOWS TOAST API ---------------------

[Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null
[Windows.UI.Notifications.ToastNotification, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null
[Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] | Out-Null

$Notifier = [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($AppID)

if ($Notifier.Setting -ne "Enabled") {
    throw "Windows PowerShell toast notifications are disabled."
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

    switch ($Type) {
        "Green" {
            $IconUri = $IconGreenUri

            if (-not $Message1) {
                $Message1 = $ToastGreenMessage1
            }

            if (-not $Message2) {
                $Message2 = $ToastGreenMessage2
            }
        }

        "Red" {
            $IconUri = $IconRedUri

            if (-not $Message1) {
                $Message1 = $ToastRedMessage1
            }

            if (-not $Message2) {
                $Message2 = $ToastRedMessage2
            }
        }

        "Yellow" {
            $IconUri = $IconYellowUri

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

    $Notifier.Show($Toast)
}

# -------------------- TEST EXAMPLES -------------------------

# Show-Toast -Type Green
# Show-Toast -Type Red
# Show-Toast -Type Yellow
