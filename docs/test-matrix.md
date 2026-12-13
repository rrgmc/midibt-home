# Phase 1 — Detection Test Matrix

Manual verification results for the Phase 1 detection spike across all four target platforms.
Fill each cell with what the spike screen reports (pass/fail + brief note).

## Scenarios

| Scenario | Windows | Android | iOS / iPadOS | macOS |
|---|---|---|---|---|
| **Uhost connected to THIS device** (held by OS / DAW / music app) — appears in BLE System Devices? | **PASS** via WinRT platform channel (`midibt_home/windows_ble_system_devices`): intersects connected BLE AEPs (`System.Devices.Aep.ContainerId`) with BLE MIDI GATT service interfaces (`System.Devices.ContainerId`). (`flutter_blue_plus_winrt`'s `systemDevices` returned empty.) | **PASS** — appears in `FlutterBluePlus.systemDevices([MIDI UUID])` when held by another Android MIDI app. | **PASS**: a link held by CoreMIDI (connected from a music app) is listed in `FlutterBluePlus.systemDevices([MIDI UUID])`; also in OS MIDI Devices as a BLE port. Tested on iPadOS 17.7. | **PASS**: listed in `FlutterBluePlus.systemDevices([MIDI UUID])` while connected via Audio MIDI Setup; also listed in OS MIDI Devices as a BLE port. |
| **Uhost connected to ANOTHER device** — absent from System Devices & not advertising? | **PASS** — absent from System Devices and not advertising while held by another device. | **PASS** — absent from System Devices and not advertising while held by another device; LAN sync shows `Taken by <device>`. | **PASS**: adverts stop when Windows connects; status card shows the Windows device as holder via LAN sync. | **PASS**: adverts stop as soon as Windows connects; status card shows Windows as holder via LAN sync. Needed the per-advert timestamp fix (see note below). |
| **Uhost free / advertising** — seen by passive scan with MIDI service UUID filter? | **PASS** — `WIDI Uhost` advertises with BLE MIDI UUID (`03b80e5a-...`). Note: `flutter_blue_plus_winrt` does not strictly pre-filter by service UUID, so filter by UUID + name in Dart. | **PASS** — `WIDI Uhost` seen by passive scan with MIDI service UUID filter. | **PASS**: `WIDI Uhost` seen by passive scan with MIDI service UUID filter. | **PASS**: `WIDI Uhost` seen by passive scan with MIDI service UUID filter, several adverts per second. |
| **Uhost powered off** — absent from System Devices & not advertising? | **PASS** — absent from BLE System Devices (clears immediately on disconnect as well) and not advertising. | _TODO_ | **PASS**: not advertising after power-off. | **PASS**: absent from System Devices and not advertising. A short advert burst can appear between release and power-off. |
| **Bud Pro plugged in, linked & sending MIDI** — appears in OS MIDI Devices + incoming events? | **PASS** — appears as `native` (`WIDI Bud Pro`), streams Active Sensing (`SenseMessage`, ~3/s) and key presses, and **stops** advertising on BLE while linked. | _TODO_ | N/A: no USB-C adapter for the iPad. | N/A: Bud Pro not used on macOS. |
| **Bud Pro plugged in, not linked / idle** — appears in OS MIDI Devices, 0 incoming events? | **PASS** — appears as `native` (`WIDI Bud Pro`), 0 incoming events, and **advertises** `WIDI Bud Pro` with the BLE MIDI UUID while unlinked. | _TODO_ | N/A: no USB-C adapter for the iPad. | N/A: Bud Pro not used on macOS. |
| **Bud Pro unplugged** — disappears from OS MIDI Devices? | **PASS** — disappears from OS MIDI Devices and incoming MIDI stops. | _TODO_ | N/A: no USB-C adapter for the iPad. | N/A: Bud Pro not used on macOS. |
| **Hard rule check** — app never steals Uhost from another device while open/scanning? | **PASS** — passive scan did not disturb another host's active Uhost link. | **PASS** — passive scan and system-devices polling did not disturb another host's active Uhost link. | **PASS**: passive scan and system-devices polling did not disturb Windows' active Uhost link. | **PASS**: passive scan and system-devices polling did not disturb Windows' active Uhost link. |

## Advert freshness note

`FlutterBluePlus.scanResults` re-sends every result of the current scan each time a new advert arrives. Each advert must use `ScanResult.timeStamp` as its last-seen time. Stamping all of them with the current time kept a Uhost that had stopped advertising looking fresh (found on macOS, fixed for every platform).

## Apple handover note

On macOS and iPadOS, disconnecting the Uhost (in Audio MIDI Setup or a music app) does not release it: the OS reconnects at once. Releasing it needs **Forget** in Bluetooth settings, or Bluetooth turned off. The status card shows this device as the holder while connected.

## iOS LAN discovery note

The Bonsoir browse can end with `-65569 DefunctConnection` (seen at first launch, around the Local Network prompt). Discovery now restarts after such an error; without that, a host started later was never found.

## Windows Decision (`flutter_blue_plus_winrt` vs. custom WinRT channel)

- **`systemDevices([MIDI UUID])` result on Windows**: Returns empty (`None reported by OS`) even when `WIDI Uhost` is actively connected via Windows MIDI Services.
- **`adapterState` quirk on Windows**: `flutter_blue_plus_winrt` reports `adapterState == off` even while passive BLE scanning works normally. Do not use `adapterState == off` to block scanning or force `Unknown` on Windows.
- **Passive scan with MIDI service UUID filter on Windows**: Works and returns full 128-bit service UUIDs + RSSI, but also includes non-MIDI adverts, so Dart-side filtering by BLE MIDI UUID and device name is required.
- **Does Windows MIDI Services keep Uhost listed when disconnected?**: **Yes** — Windows MIDI Bluetooth Setup defaults to `Keep endpoint when offline: always`, so the MIDI port list alone cannot determine live BLE connection state.
- **Bud Pro bonus signal**: `WIDI Bud Pro` advertises the BLE MIDI UUID while unlinked and stops advertising as soon as it links to the Uhost. Name matching prevents it from looking like a free Uhost and provides a second linked/idle signal alongside Active Sensing.
- **Decision**: Keep `flutter_blue_plus_winrt` for passive BLE scanning, and use the custom Windows C++/WinRT platform channel (`windows/runner/ble_system_devices_winrt.cpp` + `lib/platform/windows/windows_ble_system_devices.dart`) to detect system-connected BLE MIDI devices passively via `DeviceInformation::FindAllAsync` (intersecting `BluetoothConnectionStatus::Connected` AEPs via `System.Devices.Aep.ContainerId` with BLE MIDI GATT service interfaces via `System.Devices.ContainerId`). Verified PASS on Windows.

# Phase 4 — Handover

Manual checks of the request-keyboard flow and the Windows tray. "Fake" means checked with `--fake`
(scripted detectors and loopback LAN peers); real-hardware runs replace those notes.

| Check | Windows | Android | iOS / iPadOS | macOS |
|---|---|---|---|---|
| **Requester**: "Request keyboard from \<holder\>" on the status card; card with steps and Uhost fallback; snackbar when it turns Free | **PASS (fake)** — iPad peer released 2 s after the request; status went Free and the snackbar showed. | **PASS (real)** — with the Windows PC holding the Uhost over Bluetooth, the button read "Request keyboard from \<PC\>"; tapping it showed "Request sent" and the "Asked \<PC\>" card with the steps. After Bluetooth was turned off on the PC, the phone went Free within seconds and the request card cleared (the snackbar had already gone by the time of the screenshot). | **PASS (real)**: with the Windows PC holding the Uhost, the iPad showed "Request keyboard from \<PC\>", then "Request sent" and the steps card; Windows showed the request card. After Bluetooth was turned off on the PC, the iPad went Free, showed the snackbar and cleared the card. | **PASS (real)**: with the Windows PC holding the Uhost, the Mac showed "Request keyboard from \<PC\>", then "Request sent" and the steps card; Windows showed the request card. After Bluetooth was turned off on the PC, the Mac went Free, showed the snackbar and cleared the card. |
| **Holder**: "\<device\> wants the keyboard" card with release steps for its link and platform; clears when released | **PASS (fake)** — Windows Bluetooth steps shown (Quick Settings, close the DAW, Uhost button); card cleared after switching to Free. **PASS (real)** — request from the Android phone showed "\<phone\> wants the keyboard" within ~2 s with the same steps. The card cleared when Bluetooth was turned off on the PC. | _TODO_ | **PASS (real)**: with the iPad holding the Uhost, a request from Windows showed "\<PC\> wants the keyboard" with the iPadOS steps (forget or Bluetooth off). The card cleared after the Uhost was forgotten, and Windows showed Free. | **PASS (real)**: with the Mac holding the Uhost, a request from Windows showed "\<PC\> wants the keyboard" with the macOS steps (Bluetooth off in Control Center, or forget). The card cleared after the Uhost was forgotten, and Windows showed Free. |
| **Holder notification** while the window is hidden or in the background | **PASS** — v0.1.1-rc.1: with the window hidden in the tray and Do Not Disturb off, a request from a LAN peer showed the "\<device\> wants the keyboard" toast, and the card was waiting when the window was opened. With Do Not Disturb on (Windows turns it on by itself on this PC), no toast shows and none is listed in Notification Center. _TODO_: the one-time "still running" hint on the first close was not seen (Do Not Disturb was on). | n/a | n/a |
| **Close to tray**: closing hides the window, host keeps running; tray icon opens it again | **PASS** — v0.1.1-rc.1: closing hid the window and the host stayed up; clicking the tray icon (tooltip "MIDIBT Home — \<status\>") brought it back; Quit in the right-click menu ended the process. | n/a | n/a | n/a |
| **Start at sign-in**: setting writes the HKCU Run key with `--tray`; sign-in starts hidden in the tray | **PASS** — v0.1.1-rc.1: started from a terminal with `--tray`, the app started hidden in the tray; turning the switch on wrote `"…\midibt_home.exe" --tray` to the real HKCU Run key, and the switch reads it back. _TODO_: a real sign-in. Test from an instance started outside the Claude desktop app, whose registry view is private. | n/a | n/a | n/a |
| **Single instance**: a second launch shows the running one instead of starting a second host | **PASS** — v0.1.1-rc.1: with the running instance hidden in the tray, launching the exe again exited at once and the hidden window came back; still one process. | n/a | n/a | n/a |

# Phase 6 — Managing the connection

Buttons come from each runner's `getCapabilities` and the status (`lib/core/connection_actions.dart`).
"Fake" means checked with `--fake`. Run the checks with the Uhost and a second device at hand.

## Buttons each platform shows

| Status | Windows | Android | iOS / iPadOS | macOS |
|---|---|---|---|---|
| **Free** | Connect (pairs if needed, then `midi bluetooth connect`), Forget, Bluetooth settings | Connect, Pair, Forget, Bluetooth settings | Connect (picker), Bluetooth settings | Connect (Bluetooth window), Bluetooth settings, Audio MIDI Setup |
| **Held here (Bluetooth)** | Release (`midi bluetooth disconnect`; only with Windows MIDI Services installed), Forget, Bluetooth settings | Release (only a link this app opened), Forget, Bluetooth settings | Bluetooth settings | Bluetooth settings, Audio MIDI Setup |
| **Taken elsewhere / off** | Forget, Bluetooth settings | Forget, Bluetooth settings | Bluetooth settings | Bluetooth settings, Audio MIDI Setup |

## Checks

| Check | Windows | Android | iOS / iPadOS | macOS |
|---|---|---|---|---|
| **Nothing connects without a tap**: start, resume, a status change and a LAN request leave the link alone | **PASS (fake)**: unit and widget tests; a request card shows Release but runs nothing | _TODO_ | _TODO_ | _TODO_ |
| **Connect** while free takes the Uhost; the status turns "This device has it" | **PASS (app)**: a build of this branch, after its own Release (already paired): Connect ran `midi bluetooth connect`, the link was up within 4 s and the status turned "This device has it". **PASS (real)**: ~13 s after the Android phone released it, Connect had the link within ~1 s with no new pairing: the PC kept its pairing while the phone held the Uhost | **PASS (real)**: v0.2.0, after Forget on the Windows PC freed the Uhost. | **PASS (real)**: v0.2.0, iPadOS 17.7.11. The picker lists the Uhost; tapping it brings up "Bluetooth Pairing Request" (the Uhost asks to pair). Settings › Bluetooth then shows it Connected, and the app "This device has it". | **PASS (real)**: v0.2.0, macOS 27.2.1. Connect in Audio MIDI Setup's Bluetooth window brings up a pairing prompt; after accepting it the status turns "This device has it". |
| **Connect timeout**: with the Uhost off or taken, Connect fails after 15 s and nothing connects later | n/a | _TODO_ | n/a (OS picker) | n/a (OS window) |
| **Release** drops the link and the Uhost advertises again within ~5 s, and stays free | **PASS (console, by hand)**: `midi bluetooth disconnect <id>` returned in 53 ms; the link was down within 2 s (`BTHLE` `IsConnected` false) and stayed down for 30 s and more, the Windows pairing was kept, and MIDI Services saved the Uhost as `"enabled": false`, so it stops reconnecting across service restarts. `midi bluetooth connect <id>` brought the link back in ~1 s with no pairing prompt. Both work without administrator rights. **PASS (app)**: a build of this branch showed Release while holding; the tap dropped the link (MIDI Services `Connected: No`, `IsConnected` false) and the status turned Free with the Uhost advertising, and it stayed free until Connect ~20 s later. _TODO_: another device connecting after Release | **PASS (real)**: v0.2.0, the Windows PC could pair with the Uhost afterwards. Later, from the request card, the phone saw the Uhost advertising ~6 s after Release and it stayed free until the PC's Connect ~13 s later. | **FAIL** (iPadOS 17.7.11): Core MIDI drops its side, but the Uhost asks to pair on every Connect and iPadOS keeps the paired Uhost connected; only Forget in Settings frees it. Release removed on iOS | **FAIL** (macOS 27.2.1): Core MIDI lets go (the Bluetooth window shows Connect again), but the paired Uhost stays connected. Disconnect in System Settings frees it for ~2 s, then macOS reconnects; only Forget frees it. Release removed on macOS |
| **Pair** with the Uhost free | **PASS (real)** on the second try: v0.2.0, right after Release on the phone the first Pair failed (the message showed only a status number, since named), the second paired. **FAIL (real)** later: v0.2.0, 20 s after the Mac let go (Uhost free and advertising), Pair failed with status 19 (generic `Failed`). `midi bluetooth list` then said the Uhost "requires pairing before Windows can use it" and that automatic reconnection is paused until then. **PASS (real)** again: v0.2.0, 3 s after the Mac let go, Pair worked. Windows then listed a paired `BTHLE` device for the Uhost, and MIDI Services connected it by itself (`Connected: Yes`, MIDI arriving): on this PC Pair works as Connect, and the PC takes the Uhost whenever it is free from then on. The timing suggests the Uhost accepts a new pairing only shortly after a link drops. | _TODO_ | n/a | n/a |
| **Forget** asks first, removes the pairing and drops the link | **PASS (real)**: v0.2.0, Forget on the PC freed the Uhost and the phone could connect. The link was held by Windows MIDI Services' Bluetooth transport: the Uhost has no paired `BTHLE` device, only `MIDISRV\MIDIU_BLEMIDI_WIDIUHOST_…` endpoints. | _TODO_ (does Android allow `removeBond`?) | n/a | n/a |
| **Bluetooth settings / Audio MIDI Setup** open the right screen | _TODO_ | _TODO_ | **PASS** (iPadOS 17.7.11): Bluetooth settings opens Settings › Bluetooth | **PASS** (macOS 27.2.1): Bluetooth settings opens System Settings › Bluetooth; Audio MIDI Setup opens the app |
| **Take keyboard**: holder with "Let other devices take the keyboard" on; requester taps Take, the holder releases with no tap and says who took it; with the setting off, Take is not shown and a take request shows the ordinary card | **PASS (real)**, both ways with the Android phone (both on master after v0.3.0). With the setting off on the holder, the other device showed only "Request keyboard"; turning it on added "Take keyboard from \<holder\>" within seconds. Android → Windows: the PC's Take at 11:56:33 made the phone release with no tap and show "\<PC\> took the keyboard. This device released the WIDI Uhost."; the PC saw Free within seconds, and its second Connect had the link at 11:57:01 (the first failed with status 19, the known pairing quirk). Windows → Android: the phone's Take at 11:57:29 made the PC run Release by itself (spinner on its Release button); the phone saw Free by 11:57:35 and its Connect had the link by 11:57:55, and the PC stayed off. The PC's own "took the keyboard" snackbar was not caught in a screenshot | **PASS (real)**: see Windows | n/a (no Release) | n/a (no Release) |
| **Full handover**: request → holder taps Release → requester taps Connect, no system settings | **PASS (real)**, both ways with the Android phone (Windows on master after v0.3.0, Android v0.2.0). Windows → Android: the phone's request showed on the PC with Release first; Release at 10:13:28, the phone saw Free and its Connect had the Uhost by 10:13:48. Android → Windows: the PC's request showed on the phone with Release; the PC saw Free ~9 s after the phone's Release, and its Connect had the link within ~1 s. | **PASS (real)**: see Windows | _TODO_ | _TODO_ |

## Spike questions

- **Android**: does the link stay up while the app is in the background, and after it is closed?
  If not, a foreground service must hold the `MidiDevice` while this device holds the Uhost.
- **Apple** (answered): `MIDIBluetoothDriverDisconnect` takes the `CBPeripheral` identifier from
  `systemDevices`, which equals Core MIDI's "BLE MIDI Device UUID". It drops only Core MIDI's side.
  The Uhost asks to pair on every Connect, and iPadOS and macOS keep or restore a paired Uhost's
  link (macOS within ~2 s, even after Disconnect in System Settings), so only Forget frees it.
  Apps cannot forget it: iOS has no API, and macOS's private `IOBluetoothDevice` unpair does not
  list Bluetooth LE devices. Open: whether the Uhost has a setting that turns off bonding.
- **Windows**: this PC reaches the Uhost through Windows MIDI Services' Bluetooth transport
  (`midi bluetooth list` shows it as device `<12 hex digits>`), not the old WinRT stack. Since
  the Uhost was paired with the Mac and iPad, the transport says it requires pairing first and
  pauses automatic reconnection; once paired, the transport reconnects it on its own, so this PC
  takes it whenever it is free. `PairAsync` worked 3 s after another host let go and failed
  (status 19) after 20 s, so the Uhost seems to accept a new pairing only for a short time.
  Answered: `midi bluetooth disconnect <id>` (no `--forget`) drops the link, keeps the pairing and
  saves the device as disabled, so the PC stops taking it back; `midi bluetooth connect <id>`
  enables it again and the link is up in ~1 s. The app runs them as Release and Connect when the
  console is installed (`%ProgramFiles%\Windows MIDI Services\Tools\midi.exe`).

