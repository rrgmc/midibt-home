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
| **Holder notification** while the window is hidden or in the background | _TODO_ — v0.1.1-rc.1: a `request_keyboard` sent while the window was hidden reached the app (the card was there when the window was opened), but no balloon showed. Focus Assist (Do Not Disturb) was on, and the balloon was not listed in Notification Center either. Retry with Do Not Disturb off. | n/a (in-app card only) | n/a | n/a |
| **Close to tray**: closing hides the window, host keeps running; tray icon opens it again | **PASS** — v0.1.1-rc.1: closing hid the window and the host stayed up; clicking the tray icon (tooltip "MIDIBT Home — \<status\>") brought it back. _TODO_: right-click menu (Open, Quit) not yet clicked by hand. | n/a | n/a | n/a |
| **Start at sign-in**: setting writes the HKCU Run key with `--tray`; sign-in starts hidden in the tray | _TODO_ — `--tray` start hidden **PASS**; in v0.1.1-rc.1 the switch reads back after saving and writes `"…\midibt_home.exe" --tray`. Not yet checked: the write in the real registry, and a real sign-in. That instance was started from inside the Claude desktop app, whose registry view is private, so only that view had the value. | n/a | n/a | n/a |
| **Single instance**: a second launch shows the running one instead of starting a second host | **PASS** — v0.1.1-rc.1: with the running instance hidden in the tray, launching the exe again exited at once and the hidden window came back; still one process. | n/a | n/a | n/a |
