# midibt-poc1

Flutter app (Android, iOS, macOS, Windows) that shows which device currently holds a shared Bluetooth LE MIDI interface (CME WIDI Uhost / WIDI Bud Pro) and helps hand it over.

See `docs/plan.md` for architecture, detection design, and phases.

## Hard rule

- **Never open a Bluetooth connection to the WIDI Uhost from this app.** Only scan passively and query OS system-connected devices or USB MIDI endpoints. Connecting would steal the interface from the user's active device.

## Commands

- Analyze: `flutter analyze`
- Unit tests: `flutter test`
- Android APK: `flutter build apk`
- iOS (no codesign): `flutter build ios --no-codesign`
- iOS device builds: put `DEVELOPMENT_TEAM = <team id>` in `local/Signing.xcconfig` (gitignored)
- macOS: `flutter build macos`
- Windows: `flutter build windows`

## Code layout

- `lib/core/` — pure Dart state model and derivation logic (unit-tested).
- `lib/detect/` — BLE and USB MIDI signal detectors behind interfaces, plus fakes (`--fake`).
- `lib/sync/` — LAN discovery (`_midibt._tcp`), WebSocket host/client, protocol.
- `lib/app/` — Flutter UI.
- `lib/platform/<os>/` — keep OS-only Dart code here so CI path filters can detect platform changes.

## Local facts

Put machine-specific details (device names, LAN addresses, personal hardware) in `CLAUDE.local.md` or `local/` (both gitignored), never in tracked files.
