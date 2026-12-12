#ifndef RUNNER_CONNECTION_WINRT_H_
#define RUNNER_CONNECTION_WINRT_H_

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

#endif  // RUNNER_CONNECTION_WINRT_H_
