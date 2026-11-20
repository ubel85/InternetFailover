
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

# -------------------- TOAST NOTIFIER ------------------------

[Windows.UI.Notifications.ToastNotificationManager, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null

[Windows.UI.Notifications.ToastNotification, Windows.UI.Notifications, ContentType = WindowsRuntime] | Out-Null

[Windows.Data.Xml.Dom.XmlDocument, Windows.Data.Xml.Dom.XmlDocument, ContentType = WindowsRuntime] | Out-Null

$Notifier = [Windows.UI.Notifications.ToastNotificationManager]::CreateToastNotifier($AppID)

if ($Notifier.Setting -ne "Enabled") {
    throw "Системні сповіщення для Windows PowerShell вимкнені."
}

# -------------------- SHOW TOAST FUNCTION -------------------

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
            if (-not $Message1) {
                $Message1 = $ToastGreenMessage1
            }

            if (-not $Message2) {
                $Message2 = $ToastGreenMessage2
            }
        }

        "Red" {
            if (-not $Message1) {
                $Message1 = $ToastRedMessage1
            }

            if (-not $Message2) {
                $Message2 = $ToastRedMessage2
            }
        }

        "Yellow" {
            if (-not $Message1) {
                $Message1 = "Інформаційне повідомлення"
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

# -------------------- TESTS ---------------------------------

# Show-Toast -Type Green
# Show-Toast -Type Red
# Show-Toast -Type Yellow
