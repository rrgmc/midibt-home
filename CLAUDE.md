# midibt-home

Flutter app (Android, iOS, macOS, Windows) that shows which device currently holds a shared Bluetooth LE MIDI interface (CME WIDI Uhost / WIDI Bud Pro) and helps hand it over.

See `docs/plan.md` for architecture, detection design, and phases.

## Connection rule

- **Detectors (`lib/detect/`) never open a Bluetooth connection.** They only scan passively and query OS system-connected devices or USB MIDI endpoints; connecting would steal the interface from the user's active device.
- **Connect, Release, Pair and Forget run only from a user's tap on this device**: never on startup, in the background, or from a LAN message. Connect only while the Uhost advertises, and cancel every attempt after a timeout (Apple's `connect` never times out). See `docs/plan.md`, "Managing the connection".
- **One opt-in exception**: with `AppSettings.releaseOnTake` on, a take request from the LAN runs Release (only Release) on the holder. Never widen it to another action or make it the default.

## Commands

- Analyze: `flutter analyze`
- Unit tests: `flutter test`
- Android APK: `flutter build apk`
- iOS (no codesign): `flutter build ios --no-codesign`
- iOS device builds: put `DEVELOPMENT_TEAM = <team id>` in `local/Signing.xcconfig` (gitignored)
- macOS: `flutter build macos`
- Windows: `flutter build windows`

## CI and releases

- CI and release workflows are custom (`custom: [ci, release]` in `.github/personal-rules.yml`); the Flutter SDK is pinned once, in `.github/actions/setup-flutter/action.yml`.
- A new folder or platform-only path needs a line in `changes`'s `platforms`/`full-paths` in `ci.yml`.
- Release version: set `pubspec.yaml` `version: X.Y.Z+N` to the tag's version, with `N` one more than the last release (it is Android's `versionCode`). The release fails if they differ.
- Release files, one-time setup, secrets and installing the iOS `.ipa`: `docs/release.md`.

## Website

- `site/` is the GitHub Pages site (plain HTML, no build step). `.github/workflows/pages.yml` deploys it from master together with `docs/screenshots/`, served as `screenshots/`.
- Keep its feature and platform claims in step with `README.md`.
- Preview: `node tool/site/serve.mjs`, then open `http://localhost:4173/midibt-home/`.

## App icon

- Every platform's icon is generated from `tool/icon/generate.mjs`: change the design there and rerun `node tool/icon/generate.mjs` (add `--preview <png>` for a sheet); never edit the PNG/ICO files by hand.

## Code layout

- `lib/core/` — pure Dart state model and derivation logic (unit-tested).
- `lib/detect/` — BLE and USB MIDI signal detectors behind interfaces, plus fakes (`--fake`).
- `lib/sync/` — LAN discovery (`_midibt._tcp`), WebSocket host/client, protocol.
- `lib/app/` — Flutter UI.
- `lib/platform/<os>/` — keep OS-only Dart code here so CI path filters can detect platform changes.

## Local facts

Put machine-specific details (device names, LAN addresses, personal hardware) in `CLAUDE.local.md` or `local/` (both gitignored), never in tracked files.
