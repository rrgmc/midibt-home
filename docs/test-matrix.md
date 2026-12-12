# Phase 1 — Detection Test Matrix

Manual verification results for the Phase 1 detection spike across all four target platforms.
Fill each cell with what the spike screen reports (pass/fail + brief note).

## Scenarios

| Scenario | Windows | Android | iOS / iPadOS | macOS |
|---|---|---|---|---|
| **Uhost connected to THIS device** (held by OS / DAW / music app) — appears in BLE System Devices? | **PASS** via WinRT platform channel (`midibt_poc1/windows_ble_system_devices`): intersects connected BLE AEPs (`System.Devices.Aep.ContainerId`) with BLE MIDI GATT service interfaces (`System.Devices.ContainerId`). (`flutter_blue_plus_winrt`'s `systemDevices` returned empty.) | **PASS** — appears in `FlutterBluePlus.systemDevices([MIDI UUID])` when held by another Android MIDI app. | _TODO_ (verify CoreMIDI link) | _TODO_ |
| **Uhost connected to ANOTHER device** — absent from System Devices & not advertising? | **PASS** — absent from System Devices and not advertising while held by another device. | **PASS** — absent from System Devices and not advertising while held by another device; LAN sync shows `Taken by <device>`. | _TODO_ | _TODO_ |
| **Uhost free / advertising** — seen by passive scan with MIDI service UUID filter? | **PASS** — `WIDI Uhost` advertises with BLE MIDI UUID (`03b80e5a-...`). Note: `flutter_blue_plus_winrt` does not strictly pre-filter by service UUID, so filter by UUID + name in Dart. | **PASS** — `WIDI Uhost` seen by passive scan with MIDI service UUID filter. | _TODO_ | _TODO_ |
| **Uhost powered off** — absent from System Devices & not advertising? | **PASS** — absent from BLE System Devices (clears immediately on disconnect as well) and not advertising. | _TODO_ | _TODO_ | _TODO_ |
| **Bud Pro plugged in, linked & sending MIDI** — appears in OS MIDI Devices + incoming events? | **PASS** — appears as `native` (`WIDI Bud Pro`), streams Active Sensing (`SenseMessage`, ~3/s) and key presses, and **stops** advertising on BLE while linked. | _TODO_ | _TODO_ | _TODO_ |
| **Bud Pro plugged in, not linked / idle** — appears in OS MIDI Devices, 0 incoming events? | **PASS** — appears as `native` (`WIDI Bud Pro`), 0 incoming events, and **advertises** `WIDI Bud Pro` with the BLE MIDI UUID while unlinked. | _TODO_ | _TODO_ | _TODO_ |
| **Bud Pro unplugged** — disappears from OS MIDI Devices? | **PASS** — disappears from OS MIDI Devices and incoming MIDI stops. | _TODO_ | _TODO_ | _TODO_ |
| **Hard rule check** — app never steals Uhost from another device while open/scanning? | **PASS** — passive scan did not disturb another host's active Uhost link. | **PASS** — passive scan and system-devices polling did not disturb another host's active Uhost link. | _TODO_ | _TODO_ |

## Windows Decision (`flutter_blue_plus_winrt` vs. custom WinRT channel)

- **`systemDevices([MIDI UUID])` result on Windows**: Returns empty (`None reported by OS`) even when `WIDI Uhost` is actively connected via Windows MIDI Services.
- **`adapterState` quirk on Windows**: `flutter_blue_plus_winrt` reports `adapterState == off` even while passive BLE scanning works normally. Do not use `adapterState == off` to block scanning or force `Unknown` on Windows.
- **Passive scan with MIDI service UUID filter on Windows**: Works and returns full 128-bit service UUIDs + RSSI, but also includes non-MIDI adverts, so Dart-side filtering by BLE MIDI UUID and device name is required.
- **Does Windows MIDI Services keep Uhost listed when disconnected?**: **Yes** — Windows MIDI Bluetooth Setup defaults to `Keep endpoint when offline: always`, so the MIDI port list alone cannot determine live BLE connection state.
- **Bud Pro bonus signal**: `WIDI Bud Pro` advertises the BLE MIDI UUID while unlinked and stops advertising as soon as it links to the Uhost. Name matching prevents it from looking like a free Uhost and provides a second linked/idle signal alongside Active Sensing.
- **Decision**: Keep `flutter_blue_plus_winrt` for passive BLE scanning, and use the custom Windows C++/WinRT platform channel (`windows/runner/ble_system_devices_winrt.cpp` + `lib/platform/windows/windows_ble_system_devices.dart`) to detect system-connected BLE MIDI devices passively via `DeviceInformation::FindAllAsync` (intersecting `BluetoothConnectionStatus::Connected` AEPs via `System.Devices.Aep.ContainerId` with BLE MIDI GATT service interfaces via `System.Devices.ContainerId`). Verified PASS on Windows.
