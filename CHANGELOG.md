# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.2.0] - 2026-12-12

### Added

- Connect, Release, Pair and Forget buttons on the status card and the request card, where the
  device's OS allows them, so the app can hand the WIDI Uhost over itself. They run only when you
  tap them; Forget asks first.
- Shortcuts to Bluetooth settings (Android, macOS, Windows) and Audio MIDI Setup (macOS).

### Changed

- Windows is now released as an installer (`…-windows-x64-setup.exe`, per user, no administrator
  prompt) instead of a zip; its uninstaller also removes the start-at-sign-in entry.
- The release now carries the iOS app as an unsigned `.ipa`, to install with a sideloading tool.
- The app is now called MIDIBT Home, with new app IDs: it installs as a new app, so uninstall the
  v0.1.0 app and set its settings again. On Windows the old start-at-sign-in entry is removed the
  next time that setting changes.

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
