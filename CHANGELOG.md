# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.1.0] - 2026-12-12

### Added

- Shows which device holds the shared WIDI Uhost: this device over Bluetooth, this device through a
  WIDI Bud Pro, another device on the LAN, free, or unknown, with how to free it.
- LAN sync: one device (Windows by default) hosts the shared status and every other device finds it
  on the network.
- Request the keyboard from the device that holds it; the holder gets a prompt with the steps.
- Windows: tray icon, close to tray, notifications and start at sign-in.
- Downloads for Android (APK), Windows (zip) and macOS (notarized disk image) on each GitHub release.
- A new app icon on every platform: two arrows passing a MIDI socket between devices. On Android 13 and later it follows the themed-icon setting.
