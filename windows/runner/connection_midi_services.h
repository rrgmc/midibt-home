#ifndef RUNNER_CONNECTION_MIDI_SERVICES_H_
#define RUNNER_CONNECTION_MIDI_SERVICES_H_

#include <cstdint>

#include "connection_winrt.h"

// Windows MIDI Services' Bluetooth transport, through its console
// (`midi bluetooth connect|disconnect <id>`). It holds this PC's link to the
// Uhost and reconnects it on its own while the device is enabled in its
// configuration:
//  - `disconnect` drops the link and saves the device as disabled, so the PC
//    stops taking the Uhost back (kept across service restarts), and keeps the
//    Windows pairing;
//  - `connect` enables it again; the link comes up about 1 s later.
// Both work without administrator rights.

// Whether the Windows MIDI Services console is installed.
bool MidiServicesAvailable();

// Runs `midi bluetooth connect <id>`: MIDI Services connects the Uhost at
// |address| (paired) and keeps reconnecting it. Returns once the command is
// done, before the link is up.
ConnectionOutcome MidiServicesConnect(uint64_t address);

// Runs `midi bluetooth disconnect <id>`: drops the link and stops MIDI
// Services reconnecting it, keeping the pairing.
ConnectionOutcome MidiServicesDisconnect(uint64_t address);

#endif  // RUNNER_CONNECTION_MIDI_SERVICES_H_
