
# ============================================================
# InternetFailover - Toast Application Registration
# Windows PowerShell 5.1+
# ============================================================

# -------------------- CONFIGURATION -------------------------

$AppID = "InternetFailover"

$ShortcutDirectory = Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs"
$ShortcutPath = Join-Path $ShortcutDirectory "InternetFailover.lnk"

# -------------------- COM PROPERTY STORE --------------------

if (-not ("ToastShortcutPropertyStore" -as [type])) {

    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

[ComImport]
[Guid("0000010b-0000-0000-C000-000000000046")]
[InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IPersistFile
{
    void GetClassID(out Guid pClassID);
    [PreserveSig] int IsDirty();
    void Load([MarshalAs(UnmanagedType.LPWStr)] string pszFileName, uint dwMode);
    void Save([MarshalAs(UnmanagedType.LPWStr)] string pszFileName, bool fRemember);
    void SaveCompleted([MarshalAs(UnmanagedType.LPWStr)] string pszFileName);
    void GetCurFile([MarshalAs(UnmanagedType.LPWStr)] out string ppszFileName);
}

[ComImport]
[Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99")]
[InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IPropertyStore
{
    void GetCount(out uint cProps);
    void GetAt(uint iProp, out PROPERTYKEY pkey);
    void GetValue(ref PROPERTYKEY key, out PROPVARIANT pv);
    void SetValue(ref PROPERTYKEY key, ref PROPVARIANT pv);
    void Commit();
}

[StructLayout(LayoutKind.Sequential, Pack = 4)]
struct PROPERTYKEY
{
    public Guid fmtid;
    public uint pid;
}

[StructLayout(LayoutKind.Explicit)]
struct PROPVARIANT
{
    [FieldOffset(0)] public ushort vt;
    [FieldOffset(8)] public IntPtr pointerValue;
}

public static class ToastShortcutPropertyStore
{
    private static readonly Guid AppIdFormat =
        new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3");

    private const uint AppIdPropertyId = 5;

    public static void SetAppId(string shortcutPath, string appId)
    {
        Type shellLinkType = Type.GetTypeFromCLSID(
            new Guid("00021401-0000-0000-C000-000000000046")
        );

        object shellLink = Activator.CreateInstance(shellLinkType);

        try
        {
            IPersistFile persistFile = (IPersistFile)shellLink;
            persistFile.Load(shortcutPath, 0);

            IPropertyStore propertyStore = (IPropertyStore)shellLink;

            PROPERTYKEY key = new PROPERTYKEY();
            key.fmtid = AppIdFormat;
            key.pid = AppIdPropertyId;

            PROPVARIANT value = new PROPVARIANT();
            value.vt = 31;
            value.pointerValue = Marshal.StringToCoTaskMemUni(appId);

            try
            {
                propertyStore.SetValue(ref key, ref value);
                propertyStore.Commit();
                persistFile.Save(shortcutPath, true);
            }
            finally
            {
                Marshal.FreeCoTaskMem(value.pointerValue);
            }
        }
        finally
        {
            Marshal.ReleaseComObject(shellLink);
        }
    }

    public static string GetAppId(string shortcutPath)
    {
        Type shellLinkType = Type.GetTypeFromCLSID(
            new Guid("00021401-0000-0000-C000-000000000046")
        );

        object shellLink = Activator.CreateInstance(shellLinkType);

        try
        {
            IPersistFile persistFile = (IPersistFile)shellLink;
            persistFile.Load(shortcutPath, 0);

            IPropertyStore propertyStore = (IPropertyStore)shellLink;

            PROPERTYKEY key = new PROPERTYKEY();
            key.fmtid = AppIdFormat;
            key.pid = AppIdPropertyId;

            PROPVARIANT value;
            propertyStore.GetValue(ref key, out value);

            try
            {
                if (value.vt != 31 || value.pointerValue == IntPtr.Zero)
                {
                    return null;
                }

                return Marshal.PtrToStringUni(value.pointerValue);
            }
            finally
            {
                PropVariantClear(ref value);
            }
        }
        finally
        {
            Marshal.ReleaseComObject(shellLink);
        }
    }

    [DllImport("ole32.dll")]
    private static extern int PropVariantClear(ref PROPVARIANT pvar);
}
'@
}

# -------------------- REGISTRATION --------------------------

function Register-ToastApplication {

    if (Test-Path -LiteralPath $ShortcutPath) {

        try {
            $RegisteredAppID = [ToastShortcutPropertyStore]::GetAppId(
                $ShortcutPath
            )

            if ($RegisteredAppID -eq $AppID) {
                return $false
            }
        }
        catch {
            # Invalid shortcut: registration will be repaired.
        }
    }

    if (-not (Test-Path -LiteralPath $ShortcutDirectory)) {
        New-Item -ItemType Directory `
            -Path $ShortcutDirectory `
            -Force | Out-Null
    }

    $PowerShellPath = Join-Path $PSHOME "powershell.exe"

    $Shell = New-Object -ComObject WScript.Shell
    $Shortcut = $null

    try {
        $Shortcut = $Shell.CreateShortcut($ShortcutPath)

        $Shortcut.TargetPath = $PowerShellPath
        $Shortcut.WorkingDirectory = $PSHOME
        $Shortcut.Description = "InternetFailover notifications"
        $Shortcut.IconLocation = "$PowerShellPath,0"

        $Shortcut.Save()
    }
    finally {
        if ($null -ne $Shortcut) {
            [void][Runtime.InteropServices.Marshal]::ReleaseComObject(
                $Shortcut
            )
        }

        if ($null -ne $Shell) {
            [void][Runtime.InteropServices.Marshal]::ReleaseComObject(
                $Shell
            )
        }
    }

    [ToastShortcutPropertyStore]::SetAppId(
        $ShortcutPath,
        $AppID
    )

    $RegisteredAppID = [ToastShortcutPropertyStore]::GetAppId(
        $ShortcutPath
    )

    if ($RegisteredAppID -ne $AppID) {
        throw "Toast application registration verification failed."
    }

    return $true
}

# -------------------- EXECUTION -----------------------------

$RegistrationPerformed = Register-ToastApplication

if ($RegistrationPerformed) {

    Write-Host "Toast application registered successfully."

    # Allow Windows to recognize the newly registered AppID.
    Start-Sleep -Seconds 5

    $ToastScript = Join-Path $PSScriptRoot "ToastNotifications.ps1"

    try {
        . $ToastScript

        Show-Toast `
            -Type Yellow `
            -Title "InternetFailover" `
            -Message1 "Status: Application Registered" `
            -Message2 "Toast notifications are now enabled"
    }
    catch {
        Write-Warning "Registration toast failed: $($_.Exception.Message)"
    }
}
else {
    Write-Host "Toast application is already registered."
}
