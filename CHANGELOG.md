# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project
adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.1.1] - 2026-12-13

### Added

- The app tells you when a newer version is out, once a day, with a link to the download for your device. Turn it off or check now in Settings.

## [1.1.0] - 2026-12-13

### Added

- Settings: "Bud Pro name match" picks the USB MIDI dongle linked to the interface, like "Uhost name
  match" does for the interface. It defaults to WIDI Bud Pro, so nothing changes unless you set it.
- Settings: a list button next to "Uhost name match" and "Bud Pro name match" picks the device from
  the Bluetooth MIDI devices this device sees and the USB MIDI devices plugged in, instead of typing
  its name. The list only shows what is visible without connecting: a Uhost held by another device
  is not in it.

## [1.0.0] - 2026-12-13

### Added

- Take keyboard: a device can turn on "Let other devices take the keyboard" in Settings (off by
  default). Another device then shows "Take keyboard from <device>" next to "Request keyboard", and
  tapping it makes the holder release the WIDI Uhost at once, without asking. Works where the app
  can release: Windows with Windows MIDI Services, and Android for a link the app connected.
- Windows with Windows MIDI Services: a Release button drops the PC's link to the WIDI Uhost and
  keeps the pairing, and the PC leaves the Uhost alone until you tap Connect. Connect pairs only the
  first time, then has Windows MIDI Services connect it, and stops it connecting later if the
  Uhost does not answer within 15 s.

## [0.3.0] - 2026-12-13

### Added

- iOS and iPadOS: a Bluetooth settings button opens Settings › Bluetooth. Forget the WIDI Uhost there when it stays connected after Release.

### Changed

- iPad, iPhone and Mac: the help for a free Uhost says Connect pairs it, and that the device then
  takes it back whenever it is free until you forget it in Bluetooth settings.
- Windows: Pair is now Connect. It pairs the WIDI Uhost, Windows MIDI Services then connects it, and
  the attempt is cancelled after 15 s. The help says the PC takes the Uhost back whenever it is free
  until you tap Forget, and a keyboard request on the PC offers Forget.

### Removed

- iOS and iPadOS: the Release button is gone. It could not free the WIDI Uhost, because iPadOS keeps a paired Uhost connected. Use Bluetooth settings to forget it instead.
- macOS: the Release button is gone. It could not free the WIDI Uhost, because macOS reconnects a paired Uhost within seconds. Use Bluetooth settings to forget it instead.

### Fixed

- The "How to free it" help and the request card name the Connect, Release and Forget buttons when this device shows them, instead of only the manual steps.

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
