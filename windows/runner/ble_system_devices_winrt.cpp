#include "ble_system_devices_winrt.h"

#include <algorithm>
#include <cctype>
#include <set>
#include <string>
#include <vector>

#include <windows.h>
#include <winrt/Windows.Devices.Bluetooth.h>
#include <winrt/Windows.Devices.Enumeration.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/base.h>

namespace {

using winrt::Windows::Devices::Bluetooth::BluetoothConnectionStatus;
using winrt::Windows::Devices::Bluetooth::BluetoothLEDevice;
using winrt::Windows::Devices::Enumeration::DeviceInformation;
using winrt::Windows::Devices::Enumeration::DeviceInformationKind;
using winrt::Windows::Foundation::IInspectable;
using winrt::Windows::Foundation::IPropertyValue;

constexpr wchar_t kPropContainerId[] = L"System.Devices.ContainerId";
constexpr wchar_t kPropAepContainerId[] = L"System.Devices.Aep.ContainerId";
constexpr wchar_t kPropDeviceAddress[] = L"System.Devices.Aep.DeviceAddress";
constexpr wchar_t kGattServiceInterfaceClassGuid[] =
    L"{6E3BB679-4372-40C8-9EAA-4509DF260CD8}";

std::string ToLowerAscii(std::string s) {
  std::transform(s.begin(), s.end(), s.begin(), [](unsigned char c) {
    return static_cast<char>(std::tolower(c));
  });
  return s;
}

std::string ToUpperAscii(std::string s) {
  std::transform(s.begin(), s.end(), s.begin(), [](unsigned char c) {
    return static_cast<char>(std::toupper(c));
  });
  return s;
}

// Strips separators and lowercases a BLE MAC address for comparison.
std::string NormalizeAddressKey(const std::string& raw) {
  std::string out;
  out.reserve(raw.size());
  for (unsigned char c : raw) {
    if (std::isxdigit(c)) {
      out.push_back(static_cast<char>(std::tolower(c)));
    }
  }
  return out;
}

// Formats a 12-hex-digit BLE address as AA:BB:CC:DD:EE:FF if possible.
std::string FormatRemoteId(const std::string& raw_address,
                           const std::string& fallback_id) {
  const std::string hex = NormalizeAddressKey(raw_address);
  if (hex.size() == 12) {
    std::string formatted;
    formatted.reserve(17);
    for (size_t i = 0; i < 12; i += 2) {
      if (i > 0) formatted.push_back(':');
      formatted.push_back(static_cast<char>(std::toupper(
          static_cast<unsigned char>(hex[i]))));
      formatted.push_back(static_cast<char>(std::toupper(
          static_cast<unsigned char>(hex[i + 1]))));
    }
    return formatted;
  }
  if (!raw_address.empty()) {
    return ToUpperAscii(raw_address);
  }
  return fallback_id;
}

bool IsValidUuidString(const std::string& s) {
  if (s.size() != 36) return false;
  for (size_t i = 0; i < s.size(); ++i) {
    const bool expect_hyphen = (i == 8 || i == 13 || i == 18 || i == 23);
    if (expect_hyphen) {
      if (s[i] != '-') return false;
    } else if (!std::isxdigit(static_cast<unsigned char>(s[i]))) {
      return false;
    }
  }
  return true;
}

std::string ExtractGuidProperty(const DeviceInformation& info,
                                const wchar_t* prop_name) {
  auto props = info.Properties();
  IInspectable val = props.TryLookup(prop_name);
  if (!val) return {};
  if (auto pv = val.try_as<IPropertyValue>()) {
    try {
      const winrt::guid g = pv.GetGuid();
      return ToLowerAscii(winrt::to_string(winrt::to_hstring(g)));
    } catch (...) {
    }
  }
  return {};
}

std::string ExtractContainerId(const DeviceInformation& info) {
  // DeviceInterface entries populate System.Devices.ContainerId, whereas
  // AssociationEndpoint (AEP) entries populate System.Devices.Aep.ContainerId.
  std::string cid = ExtractGuidProperty(info, kPropContainerId);
  if (!cid.empty()) return cid;
  return ExtractGuidProperty(info, kPropAepContainerId);
}

std::string ExtractDeviceAddress(const DeviceInformation& info) {
  auto props = info.Properties();
  IInspectable val = props.TryLookup(kPropDeviceAddress);
  if (!val) return {};
  if (auto pv = val.try_as<IPropertyValue>()) {
    try {
      return winrt::to_string(pv.GetString());
    } catch (...) {
    }
  }
  return {};
}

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

}  // namespace

BleSystemDevicesQueryResult QueryConnectedBleDevicesByServiceUuids(
    const std::vector<std::string>& service_uuids) {
  BleSystemDevicesQueryResult result;
  try {
    MtaApartmentGuard apartment;

    const auto additional_props =
        winrt::single_threaded_vector<winrt::hstring>({
            kPropContainerId,
            kPropAepContainerId,
            kPropDeviceAddress,
        });

    // 1. Query all currently-connected BLE Association Endpoints (passive PnP
    //    metadata lookup; never opens a Bluetooth connection).
    const winrt::hstring connected_selector =
        BluetoothLEDevice::GetDeviceSelectorFromConnectionStatus(
            BluetoothConnectionStatus::Connected);

    const auto connected_devices =
        DeviceInformation::FindAllAsync(connected_selector, additional_props,
                                        DeviceInformationKind::AssociationEndpoint)
            .get();

    if (connected_devices.Size() == 0) {
      result.ok = true;
      return result;
    }

    // 2. If service UUIDs were provided, find all BLE GATT service interfaces
    //    matching those UUIDs and record their ContainerId and BLE address.
    const bool filter_by_service = !service_uuids.empty();
    std::set<std::string> matching_container_ids;
    std::set<std::string> matching_addresses;

    if (filter_by_service) {
      for (const std::string& uuid : service_uuids) {
        if (!IsValidUuidString(uuid)) {
          continue;
        }
        const std::wstring wuuid(uuid.begin(), uuid.end());
        const std::wstring gatt_selector =
            std::wstring(L"System.Devices.InterfaceClassGuid:=\"") +
            kGattServiceInterfaceClassGuid +
            L"\" AND System.DeviceInterface.Bluetooth.ServiceGuid:=\"{" +
            wuuid + L"}\"";

        const auto gatt_services =
            DeviceInformation::FindAllAsync(
                gatt_selector, additional_props,
                DeviceInformationKind::DeviceInterface)
                .get();

        for (const auto& svc : gatt_services) {
          const std::string container_id = ExtractContainerId(svc);
          if (!container_id.empty()) {
            matching_container_ids.insert(container_id);
          }
          const std::string addr_key =
              NormalizeAddressKey(ExtractDeviceAddress(svc));
          if (!addr_key.empty()) {
            matching_addresses.insert(addr_key);
          }
        }
      }
    }

    // 3. Intersect connected BLE devices with matching GATT service devices.
    std::set<std::string> seen_remote_ids;
    for (const auto& dev : connected_devices) {
      const std::string container_id = ExtractContainerId(dev);
      const std::string raw_addr = ExtractDeviceAddress(dev);
      const std::string addr_key = NormalizeAddressKey(raw_addr);

      if (filter_by_service) {
        const bool container_match =
            !container_id.empty() &&
            matching_container_ids.count(container_id) > 0;
        const bool addr_match =
            !addr_key.empty() && matching_addresses.count(addr_key) > 0;
        if (!container_match && !addr_match) {
          continue;
        }
      }

      const std::string remote_id =
          FormatRemoteId(raw_addr, winrt::to_string(dev.Id()));
      if (!seen_remote_ids.insert(remote_id).second) {
        continue;
      }

      BleSystemDeviceInfo info;
      info.remote_id = remote_id;
      info.name = winrt::to_string(dev.Name());
      result.devices.push_back(std::move(info));
    }

    result.ok = true;
  } catch (const winrt::hresult_error& e) {
    result.ok = false;
    result.error = "WinRT error 0x" +
                   std::to_string(static_cast<uint32_t>(e.code())) + ": " +
                   winrt::to_string(e.message());
  } catch (const std::exception& e) {
    result.ok = false;
    result.error = e.what();
  } catch (...) {
    result.ok = false;
    result.error = "Unknown native WinRT error";
  }
  return result;
}
