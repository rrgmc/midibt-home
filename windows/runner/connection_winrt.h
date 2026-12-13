#ifndef RUNNER_CONNECTION_WINRT_H_
#define RUNNER_CONNECTION_WINRT_H_

#include <atomic>
#include <cstdint>
#include <optional>
#include <string>

struct ConnectionOutcome {
  bool ok = false;
  // Shown to the user; empty when there is nothing to say.
  std::string message;
};

// Parses "AA:BB:CC:DD:EE:FF" (the remote ID the detectors report) into a
// Bluetooth address.
std::optional<uint64_t> ParseBluetoothAddress(const std::string& remote_id);

// Connect on Windows: pairs this PC with the BLE device at |address| (Just
// Works / confirm only); Windows MIDI Services then connects a paired Uhost on
// its own. Cancels the pairing after |timeout_ms|. Runs only from a user's tap.
// Must be called from a non-STA worker thread.
ConnectionOutcome PairBleDevice(uint64_t address, uint32_t timeout_ms);

// Removes the pairing with the BLE device at |address|, which also drops the
// link. Runs only from a user's tap. Must be called from a non-STA worker
// thread.
ConnectionOutcome UnpairBleDevice(uint64_t address);

// Connect through Windows MIDI Services (see connection_midi_services.h):
// pairs the Uhost if this PC has not yet, runs `midi bluetooth connect`, and
// waits for the link. If the link is not up after |timeout_ms|, or |cancel|
// turns true, runs `midi bluetooth disconnect` so the PC does not take the
// Uhost later. Runs only from a user's tap. Must be called from a non-STA
// worker thread.
ConnectionOutcome ConnectWithMidiServices(uint64_t address,
                                          uint32_t timeout_ms,
                                          const std::atomic<bool>& cancel);

// Release through Windows MIDI Services: runs `midi bluetooth disconnect`,
// which drops the link and stops the PC taking the Uhost back until the next
// Connect, then waits for the link to go down. Runs only from a user's tap.
// Must be called from a non-STA worker thread.
ConnectionOutcome ReleaseWithMidiServices(uint64_t address);

#endif  // RUNNER_CONNECTION_WINRT_H_
