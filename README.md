<h1>
  <img src="docs/images/logo.png" width="22" height="22" align="bottom" alt="">
  InternetFailover
</h1>

![Windows](https://img.shields.io/badge/Windows-11-64748b)
![PowerShell](https://img.shields.io/badge/PowerShell-5.1-64748b)
[![License](https://img.shields.io/badge/License-MIT-64748b)](LICENSE)

InternetFailover is a lightweight Windows utility that monitors your primary internet connection and automatically manages failover to an available backup connection and failback when primary connectivity is restored.

Windows may continue prioritizing your primary network adapter even when it loses internet access, forcing you to manually switch to a backup connection. InternetFailover automates this process.

## Features

- Automatic internet connection failover and failback.
- Ethernet and Wi-Fi support with guided primary adapter selection.
- Automatic detection of primary adapter availability and IPv4 address changes.
- Background monitoring with automatic startup at Windows sign-in.
- Native Windows toast notifications.
- Event logging and session statistics.
- Monitoring status and manual restart through the interactive launcher.
- Single-file distribution with interactive installation and uninstallation.

## Requirements

- Windows 11.
- Windows PowerShell 5.1.
- Administrator privileges for the Windows account that will use InternetFailover.
- At least one physical network adapter.

> [!NOTE]
> Administrator privileges are required to modify the primary adapter's IPv4 interface metric and configure automatic startup at Windows sign-in.

## Quick Start

1. Download `InternetFailover.bat` from the [latest release](https://github.com/ubel85/InternetFailover/releases/latest).
2. Run the downloaded file and approve the administrator privileges request.
3. Select `[1] Install`.
4. Select your primary network adapter from the list.
5. Wait for the installation to complete.

InternetFailover starts monitoring immediately after installation and automatically starts at Windows sign-in.

> [!NOTE]
> For automatic failover to work, a backup connection must already be available to Windows. For example, connect a USB modem or enable USB tethering on your smartphone.

## Usage

Run the `InternetFailover.bat` launcher to open the interactive menu:

```text
==============================
      InternetFailover
==============================

[1] Install
[2] Uninstall
[3] Monitoring status
[4] Open logs
[0] Exit

[R] Restart monitoring
```

- `[1] Install` — installs or reinstalls the utility and prompts you to select the primary network adapter.
- `[2] Uninstall` — stops background monitoring and removes the utility from your system.
- `[3] Monitoring status` — displays the monitoring state, installed version, process ID, current mode, primary adapter details, and session runtime.
- `[4] Open logs` — opens the directory containing event logs and session statistics.
- `[0] Exit` — closes the launcher.
- `[R] Restart monitoring` — starts or restarts monitoring without reinstalling the utility.

> [!NOTE]
> Immediately after installation or restart, the monitoring mode may temporarily appear as `Unknown` while initialization is in progress. Wait a few seconds and check the status again.

Once installed, InternetFailover runs automatically in the background, so you do not need to keep the launcher open.

To change the primary network adapter later, run the launcher again and select `[1] Install`. Automatic metric assignment is restored for the previous adapter.

## How It Works

InternetFailover monitors the selected primary network adapter and manages its IPv4 interface metric to control network connection priority in Windows.

### Connectivity Monitoring

InternetFailover checks internet connectivity by attempting to establish a TCP connection to `1.1.1.1` and, if that fails, `8.8.8.8` on port `443` through the primary network adapter. A check is considered successful if a connection to either host is established.

The primary adapter is identified by its GUID, and its IPv4 address and interface index are automatically refreshed during monitoring.

### Operating Modes

| Parameter | PRIMARY | BACKUP |
|---|---:|---:|
| Primary adapter metric | 1 | 9999 |
| Check interval | 10 seconds | 60 seconds |
| Consecutive checks required to switch | 3 failed | 2 successful |

### Failover and Failback

- **Failover** — after three consecutive failed checks, InternetFailover increases the primary adapter's metric, allowing Windows to prioritize an available backup connection.
- **Failback** — after two consecutive successful checks in BACKUP mode, InternetFailover lowers the primary adapter's metric, restoring its priority.

InternetFailover modifies only the primary adapter's IPv4 interface metric. Backup connections are managed by Windows and are not independently monitored by the utility.

## Notifications and Logging

### Notifications

InternetFailover uses native Windows toast notifications to inform you about connectivity changes and operating mode transitions.

<p>
  <img src="docs/images/toast-backup.png" alt="BACKUP mode notification" width="364">
  <img src="docs/images/toast-primary.png" alt="PRIMARY mode notification" width="364">
</p>

### Logs

InternetFailover logs monitoring activity, primary network adapter changes, connectivity events, operating mode transitions, warnings, and errors.

### Statistics

InternetFailover maintains statistics for the current monitoring session.

| Field | Description |
|---|---|
| `SessionStart` | Monitoring session start date and time. |
| `PrimaryTime` / `BackupTime` | Time and percentage spent in PRIMARY and BACKUP modes, respectively. |
| `Switches` | Number of operating mode transitions. |
| `Errors` | Number of operational errors encountered during monitoring. |
| `TcpRequests` | Number of TCP connection attempts. |

Time statistics reflect operating modes, not actual internet availability.

### File Location

Both logs and statistics are stored in:

```text
%LOCALAPPDATA%\InternetFailover\logs
```

Logs and statistics from the current and previous monitoring sessions are retained.

This directory can be accessed directly by selecting `[4] Open logs` from the launcher menu.

## Uninstallation

To uninstall InternetFailover:

1. Run the `InternetFailover.bat` launcher.
2. Select `[2] Uninstall`.
3. Wait for the uninstallation to complete.

The uninstaller:

- Stops background monitoring.
- Restores automatic metric assignment for the primary network adapter.
- Removes the scheduled task.
- Removes installed files, logs, statistics, and notification resources.

No manual cleanup is required.

## Limitations

- Only IPv4 is supported.
- Connectivity checks require outbound TCP connections on port `443` to at least one of the test hosts (`1.1.1.1` or `8.8.8.8`). Blocking both endpoints may cause unnecessary failover even when internet access is available.
- Only physical network adapters can be selected as the primary adapter.
- InternetFailover manages only the primary network adapter and does not monitor or configure backup connections.
- Failover and failback are not instantaneous and depend on monitoring intervals and connectivity check thresholds.

## Troubleshooting

| Issue | Recommended action |
|---|---|
| Windows security warning | Verify that the file was downloaded from the official GitHub repository. |
| Installation fails | Check administrator privileges and console error messages. |
| Primary adapter is not listed | Ensure the adapter is physical and recognized by Windows. |
| Failover does not occur | Check `[3] Monitoring status` and allow sufficient time for connectivity checks. |
| Backup connection does not work | Verify backup connectivity independently. |
| Unexpected failover | Check primary connectivity and ensure outbound TCP connections on port `443` to the test hosts are allowed. |
| Failback does not occur | Check primary adapter availability, IPv4 address, and TCP connectivity to the test hosts on port `443`. Allow sufficient time for connectivity checks. |
| Toast notifications are not displayed | Check Windows notification settings for InternetFailover. |
| Monitoring has stopped | Select `[R] Restart monitoring` to resume monitoring. |
| Monitoring does not start automatically | Check that the InternetFailover scheduled task exists and is enabled. |

For further diagnostics, check `[3] Monitoring status` and review the logs and session statistics by selecting `[4] Open logs` from the launcher menu.

## Build from Source

Clone the repository:

```powershell
git clone https://github.com/ubel85/InternetFailover.git
cd InternetFailover
```

Run the build script:

```powershell
.\Build.ps1
```

The build script embeds the icon resources from the `assets` directory into the PowerShell script and combines it with the BAT launcher into a single standalone file:

```text
dist\InternetFailover.bat
```

The generated file is ready for installation and distribution.

## License

InternetFailover is licensed under the [MIT License](LICENSE).
