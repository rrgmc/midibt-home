#include "connection_winrt.h"

#include <cctype>

#include <windows.h>
#include <winrt/Windows.Devices.Bluetooth.h>
#include <winrt/Windows.Devices.Enumeration.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/base.h>

namespace {

using winrt::Windows::Devices::Bluetooth::BluetoothLEDevice;
using winrt::Windows::Devices::Enumeration::DevicePairingKinds;
using winrt::Windows::Devices::Enumeration::DevicePairingRequestedEventArgs;
using winrt::Windows::Devices::Enumeration::DevicePairingResultStatus;
using winrt::Windows::Devices::Enumeration::DeviceUnpairingResultStatus;
using winrt::Windows::Devices::Enumeration::DeviceInformationCustomPairing;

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

ConnectionOutcome PairBleDevice(uint64_t address) {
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
      return Ok("Already paired.");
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
    const auto result = custom.PairAsync(DevicePairingKinds::ConfirmOnly).get();
    custom.PairingRequested(token);
    device.Close();

    switch (result.Status()) {
      case DevicePairingResultStatus::Paired:
        return Ok("Paired.");
      case DevicePairingResultStatus::AlreadyPaired:
        return Ok("Already paired.");
      default:
        return Failed("Pairing failed (status " +
                      std::to_string(static_cast<int>(result.Status())) +
                      ").");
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
