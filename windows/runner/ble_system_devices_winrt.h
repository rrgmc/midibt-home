#ifndef RUNNER_BLE_SYSTEM_DEVICES_WINRT_H_
#define RUNNER_BLE_SYSTEM_DEVICES_WINRT_H_

#include <string>
#include <vector>

struct BleSystemDeviceInfo {
  std::string remote_id;
  std::string name;
};

struct BleSystemDevicesQueryResult {
  bool ok = false;
  std::string error;
  std::vector<BleSystemDeviceInfo> devices;
};

// Passively queries Windows PnP/AEP metadata for currently-connected BLE
// devices that expose at least one of |service_uuids|.
//
// Hard rule: never opens a BLE connection (no BluetoothLEDevice::FromIdAsync
// or GattDeviceService::FromIdAsync calls).
//
// Must be called from a non-STA worker thread.
BleSystemDevicesQueryResult QueryConnectedBleDevicesByServiceUuids(
    const std::vector<std::string>& service_uuids);

#endif  // RUNNER_BLE_SYSTEM_DEVICES_WINRT_H_
