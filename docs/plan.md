# midibt-home — plan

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
| **This device has it (Bud Pro)** | A USB MIDI device matching the Bud Pro name (setting, default "WIDI Bud Pro") is present; shown as "active" if MIDI has arrived recently | green |
| **Free** | This device or another one saw the Uhost advertising in the last N seconds | grey |
| **Taken by \<device\>** | Another device reported that it holds it (from the host) | red |
| **Taken by an unknown device, or off** | Not advertising, and no device reports holding it | red/amber |
| **Unknown** | Bluetooth off, permission missing, or the report is stale | amber |

Each state has a short "how to free it" help text: unplug the Bud Pro, turn off Bluetooth on the
device that holds it, or hold the Uhost button for 3 s (Force Peripheral drops all connections).

**Connection rule: the app touches the Bluetooth link only when the user taps an action on this
device.** Detection stays passive: detectors only scan and ask the OS which devices are already
connected, and never connect. The connection actions (Connect, Release, Pair, Forget; see Managing
the connection) run only from a tap on this device: never on startup, never in the background,
never because of a LAN message. The one exception is opt-in: with "Let other devices take the
keyboard" turned on in this device's settings, a take request from another device runs Release
(never Connect, Pair or Forget) without a tap; see Handing over. Connect runs only while the Uhost
is advertising (free), and every connect attempt is cancelled after a timeout, so the app never
leaves a pending connect that would grab the Uhost later from the device the user meant to give it
to.

Until v0.1.1 the rule was stricter (the app never connected at all); it was relaxed so the app can
do the handover itself instead of only explaining it.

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
  - `status` {deviceId, link: none|ble|budpro, budproActive, uhostAdvertSeenAt, btState, at,
    releaseOnTake?}: client → host, on every change and with each heartbeat;
  - `snapshot` {devices[], holder, derivedState, at}: host → all clients, on every change (each
    device carries `releaseOnTake`);
  - `request_keyboard` {fromDeviceId, take?}: client → host → current holder;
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

The steps shown:

- the holder device shows a prompt or notification: "\<device\> wants the keyboard", with the
  action that fits its link (unplug the Bud Pro / turn off Bluetooth / disconnect in the music app);
- the requesting device shows the same steps, plus the Uhost button fallback (3 s).

### Managing the connection (phase 6)

Buttons on the status card, on the holder's request prompt and on the requester's card, so the
app does the handover instead of only explaining it. Each OS allows only some of them; a button
the OS does not allow is hidden, and the manual steps above stay as the fallback. All of them
follow the connection rule. Platform code goes in `lib/platform/<os>/` and the native runners,
behind one `ConnectionManager` interface in `lib/connect/` (with a fake for `--fake`), kept apart
from `lib/detect/` so detectors stay passive.

Built so far (phase 6, first slice): `lib/core/connection_actions.dart` decides which buttons show
for the status (Connect only while free, Release only while held here over Bluetooth, Forget asks
first); `StatusController.runConnectionAction` runs one action at a time and cancels Connect after
15 s; each native runner answers the `midibt_home/connection` channel and reports what it allows
(`getCapabilities`), so a button the OS does not allow never shows. Implemented, not yet tried on
hardware:

| OS | Connect | Release | Pair | Forget | Settings |
|---|---|---|---|---|---|
| Android | `openBluetoothDevice`, `MidiDevice` kept open by the app | own link only | `createBond` | hidden `removeBond`, else settings | Bluetooth settings |
| iOS | Apple's picker | — (a paired Uhost stays connected; see Release below) | via the picker | — | `App-prefs:Bluetooth` |
| macOS | Audio MIDI Setup Bluetooth window | — (a paired Uhost reconnects; see Release below) | via the window | — | Bluetooth settings, Audio MIDI Setup |
| Windows | WinRT custom pairing if not paired yet, then `midi bluetooth connect`; waits for the link and runs `disconnect` at the timeout | `midi bluetooth disconnect` (only with Windows MIDI Services installed) | inside Connect | `midi bluetooth disconnect`, then `UnpairAsync` | `ms-settings:bluetooth` |

Not built yet: the Android `CompanionDeviceManager` association (Release on 17+, Forget on 16+), a
foreground service if the Android link drops when the app goes away, Windows Connect/Release
on the old WinRT stack (without Windows MIDI Services), and the Apple direct path. The spikes in
`docs/test-matrix.md` decide them.

The handover then reads: the requester taps "Request keyboard"; the holder taps **Release**; the
requester sees the Uhost advertising and taps **Connect** (not automatic: the user may have
changed their mind, and another device may be quicker).

**Take keyboard** skips the holder's tap. A holder whose user turned on "Let other devices take the
keyboard" (off by default) reports `releaseOnTake: true` in its status while it can release now
(held here over Bluetooth and Release available: Windows with Windows MIDI Services, Android for a
link this app opened). The requester then shows "Take keyboard from \<holder\>" next to "Request
keyboard"; it sends `request_keyboard` with `take: true`, and the holder runs Release at once and
says "\<device\> took the keyboard". A holder that does not allow it, cannot release, or runs an
older app treats it as an ordinary request; if Release fails, it shows the request card with the
error. The requester still taps Connect itself.

**Connect** opens this device's link to a free Uhost and hands it to the OS MIDI stack, so every
music app sees it.

| OS | How | Limits |
|---|---|---|
| iOS | `CABTMIDICentralViewController` (Apple's picker: the user taps the Uhost; it pairs and connects), or CoreBluetooth connect + Core MIDI `MIDIBluetoothDriverActivateAllConnections()`, then drop the CoreBluetooth link so Core MIDI owns it | The picker is the safer first step: Apple's own UI, no connect code of ours. The direct path needs a connect timeout (`connect` never times out on Apple) |
| macOS | `CABTLEMIDIWindowController` (the Audio MIDI Setup Bluetooth window), or the same direct path as iOS | Same as iOS |
| Android | `MidiManager.openBluetoothDevice()`: the MIDI service opens the link and every MIDI app sees the device | Spike: does the link stay up after our app closes its `MidiDevice`? If not, the app must hold it open (a foreground service) for as long as this device holds the Uhost |
| Windows, old WinRT stack | Pair if needed; the link comes up when an app opens the WinRT MIDI port | Spike: whether pairing alone brings the link up, and how to bring it up without holding a port open |
| Windows, Windows MIDI Services Bluetooth transport | `midi bluetooth connect <id>` or the matching SDK call | Only when that transport is installed. It then reconnects on its own; see Risks |

**Release** drops this device's Bluetooth link to the Uhost.

| OS | How | Limits |
|---|---|---|
| iOS, macOS | Core MIDI `MIDIBluetoothDriverDisconnect(uuid)` (iOS 16+, macOS 13+): drops the link if Core MIDI holds it, whichever app opened it | iPadOS 17.7: the `CBPeripheral` identifier is the right UUID and Core MIDI lets go, but the Uhost asks to pair on every Connect and iPadOS keeps a paired Uhost connected, so the link stays up. macOS 27.2 behaves the same and reconnects within ~2 s, even after Disconnect in System Settings. Neither has Release; the help says to forget the Uhost in Bluetooth settings |
| Android 17+ (API 37) | `BluetoothDevice.disconnect()` | Needs a `CompanionDeviceManager` association with the Uhost, made once with the user's approval; `android.software.companion_device_setup` declared with `required="false"` |
| Android ≤ 16 | Only a link this app opened with Connect: close its `MidiDevice` | A link another app or settings opened stays; manual steps only |
| Windows, old WinRT stack | none short of Forget (unpairing) | Spike: whether closing every MIDI port drops the link |
| Windows, Windows MIDI Services Bluetooth transport | `midi bluetooth disconnect <id>` (its console) or the matching SDK call | Only when that transport is installed; see Risks |

**Pair** and **Forget** add or remove the Uhost from this device's paired devices. Forget also
drops the link, and on Apple stops the automatic reconnect that would take the Uhost back.

| OS | Pair | Forget |
|---|---|---|
| iOS, macOS | Only through Apple's picker or window (selecting the Uhost pairs it) | none: Settings › Bluetooth › Forget (use Open Bluetooth settings) |
| Android | `BluetoothDevice.createBond()` | Android 16+ (API 36): `CompanionDeviceManager.removeBond()`, with the association above. Older: `flutter_blue_plus` `removeBond()` calls a hidden method through reflection, which Android may block; try it, and fall back to settings if it fails |
| Windows | `DeviceInformationPairing.PairAsync()` | `DeviceInformationPairing.UnpairAsync()`. The user must pair again before the next Connect, so ask first |

**Open Bluetooth settings** opens the screen where the user can disconnect or forget the Uhost:

| OS | Target |
|---|---|
| Android | `Settings.ACTION_BLUETOOTH_SETTINGS` (there is no Bluetooth quick panel) |
| iOS | `App-prefs:Bluetooth` (undocumented; opens Settings › Bluetooth on iPadOS 17.7), falling back to the app's own settings page, the only public link. Needed because a paired Uhost stays connected after Release, and Forget is only there |
| macOS | `x-apple.systempreferences:com.apple.BluetoothSettings` (undocumented, works through Sequoia; fall back to opening System Settings), plus "Open Audio MIDI Setup" for its Bluetooth window |
| Windows | `ms-settings:bluetooth` |
## Platform notes

- **Android**: `BLUETOOTH_SCAN` (`neverForLocation`), `BLUETOOTH_CONNECT` (needed for system
  devices), location permission only for API ≤ 30; `android.software.midi` as `required="false"`.
  Phase 6: `android.software.companion_device_setup` as `required="false"`, for the one-time
  `CompanionDeviceManager` association that Release (API 37+) and Forget (API 36+) need.
  NSD needs no extra permission. Distributed as an APK.
- **iOS**: `NSBluetoothAlwaysUsageDescription`, `NSLocalNetworkUsageDescription`, `NSBonjourServices`
  = `_midibt._tcp` (without it, discovery fails silently). Status is only fresh while the app is
  open. Keep the minimum iOS version low enough for older iPads (iPadOS 17). Released as an
  unsigned `.ipa` that a sideloading tool signs when it installs it.
- **macOS**: sandbox entitlements `com.apple.security.device.bluetooth`, `network.client`,
  `network.server` (host mode), plus the Bluetooth usage string. Local Network permission prompt on
  macOS 15+.
- **Windows**: BLE through `flutter_blue_plus_winrt`. For detection the PC only scans; a radio that cannot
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
  `flutter build windows`, and the connection rule.
- Local facts (which devices, the keyboard, LAN details) go in `CLAUDE.local.md` (gitignored), never
  in tracked files.
- Keep platform-only Dart code in `lib/platform/<os>/` files, so CI path rules can tell which
  platform a change touches.
- If more Flutter projects follow, add a `flutter` skill and CI/release templates to
  personal-ai-rules rather than repeating them here.

### CI and releases (at `/personal-rules:establish`)

- Built in phase 5 as `custom: [ci, release]` (`.github/workflows/ci.yml`, `release.yml`); the
  generic templates do not build Flutter for four platforms. Setup, secrets and installing the
  `.ipa`: `docs/release.md`.
- Tiered CI: pull requests run one Linux job (`flutter analyze`, `flutter test`, Android APK build).
  macOS runner for `ios/**`, `macos/**`, `lib/platform/{ios,macos}/**`; Windows runner for
  `windows/**`, `lib/platform/windows/**`. Everything runs on master, before releases and on
  `pubspec.lock` / workflow changes. Runs are named `PR #<n>: <title>`, with one `CI result` check.
- Release on `vX.Y.Z`: CI fails unless the `pubspec.yaml` version matches the tag. Outputs: signed
  Android APK (keystore in the `release` environment), Windows installer (Inno Setup), macOS disk
  image (signed and notarized), unsigned iOS `.ipa`.

## Folder layout

```
lib/
  main.dart
  app/                 UI: status card, device list, help, settings
  core/                state model + derivation (pure Dart)
  detect/              interfaces, ble_detector, budpro_detector, fake detectors
  connect/             ConnectionManager interface + fake (phase 6); platform code in platform/<os>/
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
| 5 | **Ship**: `/personal-rules:establish`, tiered CI, release workflow | Tag `v0.1.0` publishes APK + Windows + macOS + iOS files |
| 6 | **Managing the connection**: spike the open questions in that section per platform, then Connect, Release, Pair, Forget and Open Bluetooth settings where the OS allows | A full handover (request → Release → Connect) works between two platforms with no trip to system settings; `docs/test-matrix.md` records which buttons each platform shows and that nothing connects without a tap |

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
- **App name**: MIDIBT Home (repository `midibt-home`).
- **Windows MIDI Services Bluetooth transport** (preview in 2026, installed separately from
  Windows): once the Uhost is added there, Windows keeps the link open with no app using it and
  reconnects on its own after power cycles and restarts, so that PC takes the Uhost whenever it is
  free, unless it is disabled there. Release runs `midi bluetooth disconnect`, which disables it
  (kept across restarts) and keeps the pairing; Connect runs `midi bluetooth connect`, which
  enables it again. A Uhost paired with an Apple device needs a Windows pairing first.
- **Release on Apple** may not stick: the OS reconnects paired BLE MIDI devices on its own. If the
  phase 6 spike shows that, Forget (in settings) or turning off Bluetooth stays the only way.
- **Connect races**: two devices tapping Connect at once; the first wins and the other's attempt
  times out. The host shows the new holder either way.
