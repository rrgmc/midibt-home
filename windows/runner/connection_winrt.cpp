#include "connection_winrt.h"

#include <cctype>
#include <chrono>
#include <thread>

#include <windows.h>
#include <winrt/Windows.Devices.Bluetooth.h>
#include <winrt/Windows.Devices.Enumeration.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/base.h>

#include "connection_midi_services.h"

namespace {

using winrt::Windows::Devices::Bluetooth::BluetoothConnectionStatus;
using winrt::Windows::Devices::Bluetooth::BluetoothLEDevice;
using winrt::Windows::Foundation::AsyncStatus;
using winrt::Windows::Devices::Enumeration::DevicePairingKinds;
using winrt::Windows::Devices::Enumeration::DevicePairingRequestedEventArgs;
using winrt::Windows::Devices::Enumeration::DevicePairingResultStatus;
using winrt::Windows::Devices::Enumeration::DeviceUnpairingResultStatus;
using winrt::Windows::Devices::Enumeration::DeviceInformationCustomPairing;

constexpr char kConnectsOnItsOwn[] =
    "Already paired: Windows MIDI Services connects it when it is free.";

struct MtaApartmentGuard {
  bool initialized = false;
  MtaApartmentGuard() {
    try {
      winrt::init_apartment(winrt::apartment_type::multi_threaded);
      initialized = true;
    } catch (const winrt::hresult_error& e) {
      if (e.code() != RPC_E_CHANGED_MODE) {
        throw;
      }
    }
  }
  ~MtaApartmentGuard() {
    if (initialized) {
      winrt::uninit_apartment();
    }
  }
};

ConnectionOutcome Ok(std::string message = {}) {
  return ConnectionOutcome{true, std::move(message)};
}

ConnectionOutcome Failed(std::string message) {
  return ConnectionOutcome{false, std::move(message)};
}

ConnectionOutcome FromError(const winrt::hresult_error& e) {
  return Failed("Windows error 0x" +
                std::to_string(static_cast<uint32_t>(e.code())) + ": " +
                winrt::to_string(e.message()));
}

const char* PairingStatusName(DevicePairingResultStatus status) {
  switch (status) {
    case DevicePairingResultStatus::NotReadyToPair:
      return "not ready to pair (is the WIDI Uhost advertising?)";
    case DevicePairingResultStatus::NotPaired:
      return "not paired";
    case DevicePairingResultStatus::ConnectionRejected:
      return "connection rejected";
    case DevicePairingResultStatus::TooManyConnections:
      return "too many connections (another device holds the WIDI Uhost?)";
    case DevicePairingResultStatus::HardwareFailure:
      return "hardware failure";
    case DevicePairingResultStatus::AuthenticationTimeout:
      return "authentication timed out";
    case DevicePairingResultStatus::AuthenticationNotAllowed:
      return "authentication not allowed";
    case DevicePairingResultStatus::AuthenticationFailure:
      return "authentication failed";
    case DevicePairingResultStatus::NoSupportedProfiles:
      return "no supported profiles";
    case DevicePairingResultStatus::ProtectionLevelCouldNotBeMet:
      return "protection level could not be met";
    case DevicePairingResultStatus::AccessDenied:
      return "access denied";
    case DevicePairingResultStatus::InvalidCeremonyData:
      return "invalid ceremony data";
    case DevicePairingResultStatus::PairingCanceled:
      return "pairing cancelled";
    case DevicePairingResultStatus::OperationAlreadyInProgress:
      return "another pairing is in progress";
    case DevicePairingResultStatus::RequiredHandlerNotRegistered:
      return "required handler not registered";
    case DevicePairingResultStatus::RejectedByHandler:
      return "rejected by handler";
    case DevicePairingResultStatus::RemoteDeviceHasAssociation:
      return "the WIDI Uhost is associated with another device";
    case DevicePairingResultStatus::Failed:
      return "failed";
    default:
      return "unknown";
  }
}

enum class LinkWait { kReached, kTimedOut, kCancelled, kNotInRange };

// Waits until this PC's link to the BLE device at |address| is up
// (|connected|) or down. Reading the status does not connect. Call inside an
// MTA apartment.
LinkWait WaitForLink(uint64_t address, bool connected,
                     std::chrono::steady_clock::time_point deadline,
                     const std::atomic<bool>* cancel) {
  BluetoothLEDevice device =
      BluetoothLEDevice::FromBluetoothAddressAsync(address).get();
  if (!device) return LinkWait::kNotInRange;
  const auto wanted = connected ? BluetoothConnectionStatus::Connected
                                : BluetoothConnectionStatus::Disconnected;
  LinkWait result = LinkWait::kTimedOut;
  while (true) {
    if (device.ConnectionStatus() == wanted) {
      result = LinkWait::kReached;
      break;
    }
    if (cancel != nullptr && cancel->load()) {
      result = LinkWait::kCancelled;
      break;
    }
    if (std::chrono::steady_clock::now() >= deadline) break;
    std::this_thread::sleep_for(std::chrono::milliseconds(250));
  }
  device.Close();
  return result;
}

uint32_t RemainingMs(std::chrono::steady_clock::time_point deadline) {
  const auto left = std::chrono::duration_cast<std::chrono::milliseconds>(
      deadline - std::chrono::steady_clock::now());
  return left.count() > 0 ? static_cast<uint32_t>(left.count()) : 0;
}

}  // namespace

std::optional<uint64_t> ParseBluetoothAddress(const std::string& remote_id) {
  uint64_t value = 0;
  int digits = 0;
  for (const char c : remote_id) {
    if (c == ':' || c == '-') continue;
    if (!std::isxdigit(static_cast<unsigned char>(c))) return std::nullopt;
    const int nibble = std::isdigit(static_cast<unsigned char>(c))
                           ? c - '0'
                           : std::tolower(static_cast<unsigned char>(c)) -
                                 'a' + 10;
    value = (value << 4) | static_cast<uint64_t>(nibble);
    ++digits;
  }
  if (digits != 12) return std::nullopt;
  return value;
}

ConnectionOutcome PairBleDevice(uint64_t address, uint32_t timeout_ms) {
  try {
    MtaApartmentGuard apartment;
    BluetoothLEDevice device =
        BluetoothLEDevice::FromBluetoothAddressAsync(address).get();
    if (!device) {
      return Failed("The WIDI Uhost is not in range.");
    }
    auto pairing = device.DeviceInformation().Pairing();
    if (pairing.IsPaired()) {
      device.Close();
      return Ok(kConnectsOnItsOwn);
    }
    if (!pairing.CanPair()) {
      device.Close();
      return Failed("Windows cannot pair the WIDI Uhost.");
    }
    DeviceInformationCustomPairing custom = pairing.Custom();
    // BLE MIDI devices pair with Just Works: accept the confirm-only request.
    const auto token = custom.PairingRequested(
        [](const DeviceInformationCustomPairing&,
           const DevicePairingRequestedEventArgs& args) { args.Accept(); });
    auto operation = custom.PairAsync(DevicePairingKinds::ConfirmOnly);
    // A pending pairing would take the Uhost later from the device the user
    // meant to give it to: cancel it at the timeout.
    if (operation.wait_for(std::chrono::milliseconds(timeout_ms)) !=
        AsyncStatus::Completed) {
      operation.Cancel();
      custom.PairingRequested(token);
      device.Close();
      return Failed(
          "The WIDI Uhost did not answer in time. Is it still free?");
    }
    const auto result = operation.GetResults();
    custom.PairingRequested(token);
    device.Close();

    switch (result.Status()) {
      case DevicePairingResultStatus::Paired:
        return Ok(
            "Paired. Windows MIDI Services connects it in a few seconds.");
      case DevicePairingResultStatus::AlreadyPaired:
        return Ok(kConnectsOnItsOwn);
      default:
        // Seen: the Uhost accepted a new pairing 3 s after another device
        // let go, and refused it (Failed) after 20 s.
        return Failed(std::string("Windows: ") +
                      PairingStatusName(result.Status()) + " (status " +
                      std::to_string(static_cast<int>(result.Status())) +
                      "). Try again right after the other device lets go.");
    }
  } catch (const winrt::hresult_error& e) {
    return FromError(e);
  } catch (const std::exception& e) {
    return Failed(e.what());
  }
}

ConnectionOutcome UnpairBleDevice(uint64_t address) {
  try {
    MtaApartmentGuard apartment;
    BluetoothLEDevice device =
        BluetoothLEDevice::FromBluetoothAddressAsync(address).get();
    if (!device) {
      return Ok("Not paired on this PC.");
    }
    auto pairing = device.DeviceInformation().Pairing();
    if (!pairing.IsPaired()) {
      device.Close();
      return Ok("Not paired on this PC.");
    }
    const auto result = pairing.UnpairAsync().get();
    device.Close();
    switch (result.Status()) {
      case DeviceUnpairingResultStatus::Unpaired:
        return Ok("Forgotten. Pair again before the next Connect.");
      case DeviceUnpairingResultStatus::AlreadyUnpaired:
        return Ok("Not paired on this PC.");
      default:
        return Failed("Windows did not forget it (status " +
                      std::to_string(static_cast<int>(result.Status())) +
                      ").");
    }
  } catch (const winrt::hresult_error& e) {
    return FromError(e);
  } catch (const std::exception& e) {
    return Failed(e.what());
  }
}

ConnectionOutcome ConnectWithMidiServices(uint64_t address,
                                          uint32_t timeout_ms,
                                          const std::atomic<bool>& cancel) {
  const auto deadline = std::chrono::steady_clock::now() +
                        std::chrono::milliseconds(timeout_ms);
  try {
    // The Uhost asks to pair, and MIDI Services waits for a pairing before it
    // connects a device that is paired elsewhere.
    ConnectionOutcome paired = PairBleDevice(address, timeout_ms);
    if (!paired.ok) return paired;
    if (cancel.load() || RemainingMs(deadline) == 0) {
      return Failed("Connect was cancelled.");
    }

    ConnectionOutcome started = MidiServicesConnect(address);
    if (!started.ok) return started;

    MtaApartmentGuard apartment;
    const LinkWait wait = WaitForLink(address, true, deadline, &cancel);
    if (wait == LinkWait::kReached) {
      return Ok("Connected. Windows MIDI Services keeps it until you tap "
                "Release.");
    }
    // A connect left enabled would take the Uhost later from the device the
    // user meant to give it to.
    MidiServicesDisconnect(address);
    switch (wait) {
      case LinkWait::kCancelled:
        return Failed("Connect was cancelled.");
      case LinkWait::kNotInRange:
        return Failed("The WIDI Uhost is not in range.");
      default:
        return Failed(
            "The WIDI Uhost did not answer in time. Is it still free?");
    }
  } catch (const winrt::hresult_error& e) {
    MidiServicesDisconnect(address);
    return FromError(e);
  } catch (const std::exception& e) {
    MidiServicesDisconnect(address);
    return Failed(e.what());
  }
}

ConnectionOutcome ReleaseWithMidiServices(uint64_t address) {
  ConnectionOutcome stopped = MidiServicesDisconnect(address);
  if (!stopped.ok) return stopped;
  try {
    MtaApartmentGuard apartment;
    const LinkWait wait = WaitForLink(
        address, false,
        std::chrono::steady_clock::now() + std::chrono::seconds(5), nullptr);
    if (wait == LinkWait::kTimedOut) {
      return Failed("Windows MIDI Services let go, but the link is still up. "
                    "Another app may hold it: turn off Bluetooth.");
    }
    return Ok("Released. This PC leaves the WIDI Uhost alone until you tap "
              "Connect.");
  } catch (const winrt::hresult_error& e) {
    return FromError(e);
  } catch (const std::exception& e) {
    return Failed(e.what());
  }
}
