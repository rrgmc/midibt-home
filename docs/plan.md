# midibt-poc1 — plan

A small app for every device that shares one Bluetooth MIDI interface (CME WIDI Uhost). It answers
"who has the keyboard right now?" and helps hand it over to another device.

## Why this is needed

- A Bluetooth LE MIDI interface such as the WIDI Uhost accepts **one host at a time**. While it is
  connected it **stops advertising**, so every other device just stops seeing it.
- Apple OSes (iOS 16+, macOS 13.5+) **reconnect automatically** when the interface or Bluetooth
  starts, so a device in another room can take it without anyone noticing.
- A WIDI Bud Pro dongle paired with the Uhost also holds it: it reconnects every time it gets power.
- Nothing on the interface tells you which host holds it.

## What the app shows

Each device works out its own state. The host (see Sync) combines the states of all devices.

| State | Signal | Colour |
|---|---|---|
| **This device has it (Bluetooth)** | The Uhost is in this device's list of connected system devices (connected by any app) | green |
| **This device has it (Bud Pro)** | A "WIDI Bud Pro" USB MIDI device is present; shown as "active" if MIDI has arrived recently | green |
| **Free** | This device or another one saw the Uhost advertising in the last N seconds | grey |
| **Taken by \<device\>** | Another device reported that it holds it (from the host) | red |
| **Taken by an unknown device, or off** | Not advertising, and no device reports holding it | red/amber |
| **Unknown** | Bluetooth off, permission missing, or the report is stale | amber |

Each state has a short "how to free it" help text: unplug the Bud Pro, turn off Bluetooth on the
device that holds it, or hold the Uhost button for 3 s (Force Peripheral drops all connections).

**Hard rule: the app never opens a Bluetooth connection to the Uhost itself.** It only scans
passively and asks the OS which devices are already connected. Connecting would take the
interface away from the device the user wants to use.

## Architecture

```
          ┌─────────────── LAN (Wi-Fi) ───────────────┐
          │                                          │
  ┌───────┴────────┐   WebSocket   ┌─────────────────┴──┐
  │ Host (Windows) │◄─────────────►│ Client (Android,    │
  │ = also client  │   mDNS/Bonjour│ iOS, macOS, …)      │
  └───────┬────────┘   discovery   └─────────┬──────────┘
          │                                  │
     detectors                          detectors
  (BLE + USB MIDI)                   (BLE + USB MIDI)
          │                                  │
          └──────── WIDI Uhost / Bud Pro ────┘
```

- **One Flutter app** for Android, iOS, macOS and Windows, with two roles:
  - **client** (every device): runs the detectors, shows its own state and the shared state;
  - **host** (turned on in settings, on by default on Windows desktop): also runs a small server
    and announces itself on the LAN. The host is also a client of itself.
- Modules:
  - `detect/`: signal sources behind interfaces, with fake versions for tests and demos;
  - `core/`: the state model and the logic that derives a state from signals (pure Dart, fully
    unit-tested);
  - `sync/`: discovery, protocol, host server, client;
  - `app/`: the UI.

### Detection, per platform

| Signal | How | Android | iOS | macOS | Windows |
|---|---|---|---|---|---|
| Uhost connected to **this** device | `FlutterBluePlus.systemDevices` filtered by the BLE MIDI service `03B80E5A-EDE8-4B33-A751-6CE34EC4C700` (lists devices connected to the system by any app) | ✓ | ✓ (CoreMIDI holds the link; verify in the spike) | ✓ (verify) | ⚠ spike: `flutter_blue_plus_winrt`, else a small platform channel to WinRT `BluetoothLEDevice.ConnectionStatus` |
| Uhost **advertising** (free) | Passive scan with a service-UUID filter; match by advertised name (default `WIDI Uhost`, configurable because the WIDI app can rename it) or remembered remote ID | ✓ | ✓ foreground only | ✓ | ✓ |
| **Bud Pro** plugged in | `flutter_midi_command` device list, USB/native type, name contains `WIDI Bud Pro` | ✓ (OTG) | ✓ (camera adapter) | ✓ | ✓ |
| Bud Pro **linked/active** (optional) | Open the Bud Pro input port and listen passively; any message (including Active Sensing, if the keyboard sends it) in the last N seconds counts as "active". Windows MIDI Services is multi-client, so this does not block DAWs | ✓ | ✓ | ✓ | ✓ |

Scanning: a short scan (about 4 s) when the app opens or resumes, then about every 10 s while it
is in the foreground. Nothing runs in the background in the POC.

### Sync (LAN, host on the Windows PC)

- **Discovery**: the host announces `_midibt._tcp` with `bonsoir` (Android, iOS, macOS, Windows).
  The TXT record holds the protocol version and the host name.
- **Transport**: a WebSocket on a fixed, configurable port (default `47821`), using `dart:io`
  `HttpServer` on the host and `web_socket_channel` on clients.
- **Messages** (JSON, `v: 1`):
  - `hello` {deviceId, name, platform, appVersion}: client → host, on connect;
  - `status` {deviceId, link: none|ble|budpro, budproActive, uhostAdvertSeenAt, btState, at}:
    client → host, on every change and with each heartbeat;
  - `snapshot` {devices[], holder, derivedState, at}: host → all clients, on every change;
  - `request_keyboard` {fromDeviceId}: client → host → current holder;
  - `ping`/`pong`: heartbeat every 5 s. After 15 s without one the device is shown as stale
    ("last seen hh:mm").
- **Merging on the host**: holder = the device reporting `ble` or `budpro`. If none: "free" if any
  device saw adverts recently, else "unknown holder or off". Two holders at once (should not happen)
  are shown both, with a warning.
- **Security**: LAN only, no login in the POC. Later: a short pairing code. Never expose the port
  beyond the LAN.
- **Host offline**: clients fall back to their local state and say "shared status unavailable".

### Handing over ("request keyboard")

Built in phase 4 (`lib/core/handover.dart` for the steps, `StatusController` for the request
state, `windows/runner/tray_shell.cpp` for the tray). The host forwards a request only to holders
other than the sender. A request clears when the holder releases, or after 5 minutes; the
requester can ask again after 10 s. Only Windows shows a system notification (the tray balloon);
other platforms show the in-app card, since nothing runs in the background in the POC.

This is best effort, because no app can drop a Bluetooth link that the OS or another app holds:

- the holder device shows a prompt or notification: "\<device\> wants the keyboard", with the
  action that fits its link (unplug the Bud Pro / turn off Bluetooth / disconnect in the music app);
- the requesting device shows the same steps, plus the Uhost button fallback (3 s);
- a later spike: whether Windows MIDI Services or Android `MidiManager` can close a link the app
  itself did not open (probably not).

## Platform notes

- **Android**: `BLUETOOTH_SCAN` (`neverForLocation`), `BLUETOOTH_CONNECT` (needed for system
  devices), location permission only for API ≤ 30; `android.software.midi` as `required="false"`.
  NSD needs no extra permission. Distributed as an APK.
- **iOS**: `NSBluetoothAlwaysUsageDescription`, `NSLocalNetworkUsageDescription`, `NSBonjourServices`
  = `_midibt._tcp` (without it, discovery fails silently). Status is only fresh while the app is
  open. Keep the minimum iOS version low enough for older iPads (iPadOS 17). Distributed with
  TestFlight.
- **macOS**: sandbox entitlements `com.apple.security.device.bluetooth`, `network.client`,
  `network.server` (host mode), plus the Bluetooth usage string. Local Network permission prompt on
  macOS 15+.
- **Windows**: BLE through `flutter_blue_plus_winrt`. The PC only scans; a radio that cannot
  advertise does not matter. Firewall prompt the first time the host opens its port. Later: tray
  icon and start at login for host mode.

## Repository setup (personal-rules)

- The repository already has GitHub's initial commit, so `/personal-rules:new-project` defers to
  `/personal-rules:check`. Use it to write `.github/personal-rules.yml`:
  - `language: none` (there is no Flutter skill), `stage: early`;
  - `features: [release, changelog]`, `release-environment: release`;
  - no `components`: Flutter keeps each platform in its own folder (`android/`, `ios/`, `macos/`,
    `windows/`).
- `CLAUDE.md` holds the Flutter specifics, since there is no skill for them: `flutter analyze`,
  `flutter test`, `flutter build apk`, `flutter build ios --no-codesign`, `flutter build macos`,
  `flutter build windows`, and the "never connect to the Uhost" rule.
- Local facts (which devices, the keyboard, LAN details) go in `CLAUDE.local.md` (gitignored), never
  in tracked files.
- Keep platform-only Dart code in `lib/platform/<os>/` files, so CI path rules can tell which
  platform a change touches.
- If more Flutter projects follow, add a `flutter` skill and CI/release templates to
  personal-ai-rules rather than repeating them here.

### CI and releases (at `/personal-rules:establish`)

- Built in phase 5 as `custom: [ci, release]` (`.github/workflows/ci.yml`, `release.yml`); the
  generic templates do not build Flutter for four platforms. Setup, secrets and the TestFlight
  steps: `docs/release.md`.
- Tiered CI: pull requests run one Linux job (`flutter analyze`, `flutter test`, Android APK build).
  macOS runner for `ios/**`, `macos/**`, `lib/platform/{ios,macos}/**`; Windows runner for
  `windows/**`, `lib/platform/windows/**`. Everything runs on master, before releases and on
  `pubspec.lock` / workflow changes. Runs are named `PR #<n>: <title>`, with one `CI result` check.
- Release on `vX.Y.Z`: CI fails unless the `pubspec.yaml` version matches the tag. Outputs: signed
  Android APK (keystore in the `release` environment), Windows zip (MSIX later), macOS disk image
  (signed and notarized). iOS goes to TestFlight by hand at first; App Store Connect API key secrets
  come later.

## Folder layout

```
lib/
  main.dart
  app/                 UI: status card, device list, help, settings
  core/                state model + derivation (pure Dart)
  detect/              interfaces, ble_detector, budpro_detector, fake detectors
  sync/                protocol, discovery, host_server, host_client
  platform/<os>/       code only one platform needs
test/                  unit tests (core, sync)
docs/
  plan.md
  test-matrix.md       manual test results per device type and scenario
```

## Phases

| # | Phase | Done when |
|---|---|---|
| 0 | **Setup**: personal-rules record, `CLAUDE.md`, `flutter create --platforms=android,ios,macos,windows` | The empty app builds and runs on all four platforms |
| 1 | **Detection spike**: a debug screen showing raw signals (system devices with the MIDI service, adverts with name/RSSI/last seen, MIDI device list, incoming Bud Pro messages) | `docs/test-matrix.md` filled for each platform × scenario: Uhost connected here / elsewhere / off; Bud Pro linked / plugged in but not linked / absent. Decision recorded for Windows (plugin or native channel) |
| 2 | **Local status MVP**: derivation + table-driven tests, status card, help text, settings (device name, Uhost name match) | The right state on every platform in every scenario from phase 1, with no network |
| 3 | **LAN sync**: host mode (Windows by default), discovery, protocol, heartbeat, all-devices view, reconnect | A change of holder shows on every open app within ~5 s; a killed client turns stale within 15 s; clients survive a host restart |
| 4 | **Handover helpers**: request keyboard, prompts/notifications, Windows tray + start at login | A request from one device shows on the holder with the right instructions |
| 5 | **Ship**: `/personal-rules:establish`, tiered CI, release workflow, TestFlight build | Tag `v0.1.0` publishes APK + Windows + macOS files; the iPad installs from TestFlight |

## Tests

- **Unit**: derivation is table-driven over every combination of signals; protocol encode/decode
  and version mismatch; staleness timing (with a fake clock).
- **Fakes**: `--fake` runs the app and the host with scripted detectors, so UI and sync can be
  developed without hardware.
- **Manual**: the phase 1 matrix, run again before each release.

## Risks and open questions

- **Windows system-device detection** is the biggest unknown (phase 1 decides). Windows MIDI
  Services may also keep the Uhost endpoint listed while disconnected, so rely on BLE link state,
  not the MIDI port list.
- **iOS**: confirm that a link held by CoreMIDI shows up in `systemDevices` when filtered by the MIDI
  service UUID.
- **Bud Pro "active"** depends on MIDI traffic. If the keyboard sends no Active Sensing, idle shows
  as "plugged in" rather than "active". That is acceptable.
- **Renamed interfaces**: matching by name must be configurable; remember the remote ID once seen.
- **Fresh state only while open** on iOS (no background work). The host shows the time of each
  device's last report.
- **App name**: `midibt-poc1` is the repository name; pick a display name in phase 2.
