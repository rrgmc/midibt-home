# MIDIBT Home

**Who has the keyboard right now?** MIDIBT Home runs on every device that shares one Bluetooth LE
MIDI interface (a CME **WIDI Uhost**, optionally with a **WIDI Bud Pro** dongle), shows which device
holds it, and helps hand it over to another one.

Android · iOS / iPadOS · macOS · Windows. Built with Flutter.

Website: <https://rrgmc.github.io/midibt-home/>

| Free | Held here | Held by another device | Someone wants it |
|:---:|:---:|:---:|:---:|
| ![Free](docs/screenshots/free.png) | ![This device has it](docs/screenshots/held-here.png) | ![Taken by Phone](docs/screenshots/taken.png) | ![Phone wants the keyboard](docs/screenshots/request.png) |

## Why

A Bluetooth LE MIDI interface accepts **one host at a time**, and once connected it **stops
advertising**, so every other device simply stops seeing it. Apple devices reconnect to it on their
own, and a paired Bud Pro takes it back whenever it gets power. Nothing on the interface says who
holds it, so "why can't I connect?" usually means a walk around the house.

## What it does

- **Status at a glance**: *This device has it* (over Bluetooth or through a Bud Pro), *Free*,
  *Taken by &lt;device&gt;*, *Taken by an unknown device, or off*, or *Unknown*, each with a short
  "how to free it" help text.
- **LAN sync**: the devices find each other on the local network (mDNS service `_midibt._tcp`) and
  share their state over a WebSocket, so every device knows who the holder is. One device hosts
  (Windows by default); the others join it.
- **Request keyboard**: ask the holder for the interface. The holder gets a card (and a notification
  on Windows) with the steps for its own platform.
- **Take keyboard** (opt-in): a holder with *Let other devices take the keyboard* turned on releases
  the interface by itself when another device asks for it.
- **Connect, Release, Pair, Forget** and shortcuts to Bluetooth settings (and Audio MIDI Setup on
  macOS), where the OS allows them:

  | | Connect | Release | Pair / Forget |
  |---|---|---|---|
  | Windows | yes | yes, with Windows MIDI Services | Forget |
  | Android | yes | a link the app opened | yes |
  | iOS / iPadOS | through the system picker | no: forget it in Settings | no |
  | macOS | through Audio MIDI Setup | no: forget it in System Settings | no |

- **Which devices it watches**: matched by name (default *WIDI Uhost* and *WIDI Bud Pro*), set in
  Settings or picked from the Bluetooth MIDI devices and USB MIDI devices this device sees.
- **Windows**: tray icon, close to tray, notifications and start at sign-in.
- **Update notice**: once a day the app asks GitHub whether a newer release is out and offers its
  download; it installs nothing itself. Turn it off, or check now, in Settings.

### It never steals the interface

Detection is passive: the app only listens for Bluetooth adverts and asks the OS which devices are
already connected. It connects, releases, pairs or forgets **only when you tap the button on that
device**, never on startup, in the background or because of a LAN message, and every connect attempt
is cancelled after a timeout. The single exception is *Take keyboard*, which is off by default and
only ever runs Release.

## Install

Download the latest build from [Releases](https://github.com/rrgmc/midibt-home/releases):

| File | Platform |
|---|---|
| `midibt-home-vX.Y.Z-android.apk` | Android |
| `midibt-home-vX.Y.Z-windows-x64-setup.exe` | Windows (per-user installer, no administrator prompt) |
| `midibt-home-vX.Y.Z-macos-universal.dmg` | macOS (signed and notarized) |
| `midibt-home-vX.Y.Z-ios.ipa` | iOS / iPadOS: unsigned, install with a sideloading tool such as AltStore or Sideloadly |

Install it on every device that uses the interface, on the same network. For Release on Windows,
install [Windows MIDI Services](https://github.com/microsoft/MIDI).

## Build from source

Requires the Flutter SDK (version pinned in
[`.github/actions/setup-flutter/action.yml`](.github/actions/setup-flutter/action.yml)).

```sh
flutter pub get
flutter analyze
flutter test
flutter run                       # on a connected device or this desktop
flutter run --dart-define=FAKE=true   # scripted fake hardware and LAN peers, no interface needed
```

Release builds: `flutter build apk`, `flutter build windows`, `flutter build macos`,
`flutter build ios --no-codesign`. For an iOS device build, put `DEVELOPMENT_TEAM = <team id>` in
`local/Signing.xcconfig` (gitignored).

The screenshots above are rendered from fake hardware by
`flutter test --update-goldens tool/screenshots` (run on Windows; the help text follows the OS).

## Documentation

- [docs/plan.md](docs/plan.md): architecture, detection design, the LAN protocol and handover.
- [docs/test-matrix.md](docs/test-matrix.md): what was checked on real hardware, per platform.
- [docs/release.md](docs/release.md): release files, signing and one-time setup.
- [CHANGELOG.md](CHANGELOG.md)

## License

[MIT](LICENSE).

WIDI, WIDI Uhost and WIDI Bud Pro are products of CME. This project is not affiliated with CME.

## Author

Rangel Reale <realerangel@gmail.com>
