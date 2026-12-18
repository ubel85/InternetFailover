# Changelog

All notable changes to InternetFailover will be documented in this file.

## [Unreleased]

### Added

- Added a monitoring status option to the launcher to display the monitoring state, installed version, process ID, current mode, primary adapter details, and session runtime.
- Added a restart monitoring option to the launcher to start or restart monitoring without reinstalling the utility.
- Added optional `config.psd1` settings for connectivity checks and failover timing, with validation and a `[C] Config` launcher option.

### Changed

- Switched internet connectivity checks from ICMP to TCP on port `443`.
- Removed the dependency on `ping.exe`.
- Replaced `PingRequests` with `TcpRequests` in session statistics.
- Changed the default BACKUP check interval from 60 to 20 seconds.

## [1.0.1] - 2026-12-12

### Changed

- Refactored the codebase to improve structure, readability, and maintainability.
- Reorganized functions and configuration variables by responsibility.
- Reduced code duplication and simplified monitoring logic.
- Standardized error handling, exception messages, and code comments.

### Fixed

- Prevented toast resource initialization failures from interrupting installation.
- Prevented initial interface metric read failures from interrupting monitoring startup.
- Improved error handling during loading animation startup and shutdown.
- Improved resource cleanup reliability during monitoring shutdown.
- Ensured a non-zero exit code on fatal monitoring errors.

## [1.0.0] - 2026-12-09

Initial public release.

### Added

- Automatic internet connection failover and failback through connectivity monitoring and IPv4 interface metric management.
- Ethernet and Wi-Fi support with guided primary adapter selection.
- Automatic detection of primary adapter availability and IPv4 address changes.
- Background monitoring with automatic startup at Windows sign-in.
- Native Windows toast notifications.
- Event logging and session statistics.
- Single-file BAT distribution with interactive installation and uninstallation.