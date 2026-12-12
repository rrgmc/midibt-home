/// Standard Bluetooth LE MIDI service UUID (128-bit).
const String kBleMidiServiceUuid = '03b80e5a-ede8-4b33-a751-6ce34ec4c700';

/// Default advertised name of the CME WIDI Uhost.
const String kDefaultUhostName = 'WIDI Uhost';

/// A BLE device currently connected to the host OS (held by any app).
class BleSystemDevice {
  const BleSystemDevice({
    required this.remoteId,
    required this.name,
    required this.platformName,
  });

  final String remoteId;
  final String name;
  final String platformName;

  String get displayName {
    if (platformName.isNotEmpty) return platformName;
    if (name.isNotEmpty) return name;
    return '(unnamed)';
  }
}

/// A passive BLE advertisement observed during scanning.
class BleAdvert {
  const BleAdvert({
    required this.remoteId,
    required this.advName,
    required this.platformName,
    required this.rssi,
    required this.serviceUuids,
    required this.lastSeen,
  });

  final String remoteId;
  final String advName;
  final String platformName;
  final int rssi;
  final List<String> serviceUuids;
  final DateTime lastSeen;

  String get displayName {
    if (advName.isNotEmpty) return advName;
    if (platformName.isNotEmpty) return platformName;
    return '(unnamed)';
  }

  bool get advertisesMidiService => serviceUuids.any(
    (uuid) => uuid.toLowerCase() == kBleMidiServiceUuid,
  );
}

/// Snapshot of raw BLE signals for the Phase 1 spike and Phase 2 derivation.
class BleSnapshot {
  const BleSnapshot({
    this.adapterState = 'unknown',
    this.isScanning = false,
    this.systemMidiDevices = const [],
    this.systemDevicesError,
    this.systemDevicesCheckedAt,
    this.adverts = const [],
    this.scanError,
  });

  final String adapterState;
  final bool isScanning;
  final List<BleSystemDevice> systemMidiDevices;
  final String? systemDevicesError;
  final DateTime? systemDevicesCheckedAt;
  final List<BleAdvert> adverts;
  final String? scanError;

  BleSnapshot copyWith({
    String? adapterState,
    bool? isScanning,
    List<BleSystemDevice>? systemMidiDevices,
    String? systemDevicesError,
    bool clearSystemDevicesError = false,
    DateTime? systemDevicesCheckedAt,
    List<BleAdvert>? adverts,
    String? scanError,
    bool clearScanError = false,
  }) {
    return BleSnapshot(
      adapterState: adapterState ?? this.adapterState,
      isScanning: isScanning ?? this.isScanning,
      systemMidiDevices: systemMidiDevices ?? this.systemMidiDevices,
      systemDevicesError: clearSystemDevicesError
          ? null
          : (systemDevicesError ?? this.systemDevicesError),
      systemDevicesCheckedAt:
          systemDevicesCheckedAt ?? this.systemDevicesCheckedAt,
      adverts: adverts ?? this.adverts,
      scanError: clearScanError ? null : (scanError ?? this.scanError),
    );
  }
}

/// Passive-only BLE detector interface.
///
/// Hard rule: implementations must NEVER call `connect()` on any BLE device.
abstract class BleDetector {
  BleSnapshot get current;
  Stream<BleSnapshot> get snapshots;

  Future<void> start();
  Future<void> refreshSystemDevices();
  Future<void> startPassiveScan({
    bool filterByMidiService = true,
    Duration duration = const Duration(seconds: 4),
  });
  Future<void> stopScan();
  void clearAdverts();
  Future<void> dispose();
}
