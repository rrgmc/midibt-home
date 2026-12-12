import 'package:flutter/services.dart';

import '../../detect/ble_signals.dart';

/// Windows-only platform channel for querying system-connected BLE devices
/// passively via WinRT `DeviceInformation::FindAllAsync` (AEP + GATT metadata).
///
/// Hard rule: never opens a BLE connection.
class WindowsBleSystemDevices {
  const WindowsBleSystemDevices._();

  static const MethodChannel channel = MethodChannel(
    'midibt_home/windows_ble_system_devices',
  );

  static Future<List<BleSystemDevice>> getConnectedDevices({
    required List<String> serviceUuids,
    MethodChannel? methodChannel,
  }) async {
    final target = methodChannel ?? channel;
    final raw = await target.invokeMethod<List<Object?>>(
      'getConnectedDevices',
      <String, Object>{'serviceUuids': serviceUuids},
    );
    if (raw == null) return const [];

    final devices = <BleSystemDevice>[];
    for (final entry in raw) {
      if (entry is! Map) continue;
      final remoteId = entry['remoteId']?.toString() ?? '';
      final name = entry['name']?.toString() ?? '';
      final platformName = entry['platformName']?.toString() ?? '';
      if (remoteId.isEmpty && name.isEmpty && platformName.isEmpty) continue;
      devices.add(
        BleSystemDevice(
          remoteId: remoteId,
          name: name,
          platformName: platformName,
        ),
      );
    }
    return List<BleSystemDevice>.unmodifiable(devices);
  }
}
