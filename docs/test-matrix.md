# Phase 1 — Detection Test Matrix

Manual verification results for the Phase 1 detection spike across all four target platforms.
Fill each cell with what the spike screen reports (pass/fail + brief note).

## Scenarios

| Scenario | Windows | Android | iOS / iPadOS | macOS |
|---|---|---|---|---|
| **Uhost connected to THIS device** (held by OS / DAW / music app) — appears in BLE System Devices? | _TODO_ | _TODO_ | _TODO_ (verify CoreMIDI link) | _TODO_ |
| **Uhost connected to ANOTHER device** — absent from System Devices & not advertising? | _TODO_ | _TODO_ | _TODO_ | _TODO_ |
| **Uhost free / advertising** — seen by passive scan with MIDI service UUID filter? | _TODO_ | _TODO_ | _TODO_ | _TODO_ |
| **Uhost powered off** — absent from System Devices & not advertising? | _TODO_ | _TODO_ | _TODO_ | _TODO_ |
| **Bud Pro plugged in, linked & sending MIDI** — appears in OS MIDI Devices + incoming events? | _TODO_ | _TODO_ | _TODO_ | _TODO_ |
| **Bud Pro plugged in, not linked / idle** — appears in OS MIDI Devices, 0 incoming events? | _TODO_ | _TODO_ | _TODO_ | _TODO_ |
| **Bud Pro unplugged** — disappears from OS MIDI Devices? | _TODO_ | _TODO_ | _TODO_ | _TODO_ |
| **Hard rule check** — app never steals Uhost from another device while open/scanning? | _TODO_ | _TODO_ | _TODO_ | _TODO_ |

## Windows Decision (`flutter_blue_plus_winrt` vs. custom WinRT channel)

- **`systemDevices([MIDI UUID])` result on Windows**: _TODO_
- **Passive scan with MIDI service UUID filter on Windows**: _TODO_
- **Does Windows MIDI Services keep Uhost listed when disconnected?**: _TODO_
- **Decision**: _TODO (keep `flutter_blue_plus_winrt` / add `lib/platform/windows/` WinRT channel)_
