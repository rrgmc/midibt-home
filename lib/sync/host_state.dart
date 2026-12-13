import 'protocol.dart';

/// Pure-Dart state aggregator maintained by the LAN sync host.
///
/// Tracks all reporting devices, marks devices stale after [staleTimeout]
/// without a heartbeat or status update, and merges their states into a
/// [SnapshotMessage].
class SyncHostState {
  SyncHostState({
    DateTime Function()? clock,
    this.staleTimeout = kSyncStaleTimeout,
    this.advertFreshnessWindow = kSyncAdvertFreshnessWindow,
  }) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final Duration staleTimeout;
  final Duration advertFreshnessWindow;

  final Map<String, _DeviceEntry> _devices = {};

  /// Registers or updates a device's metadata from a [HelloMessage].
  void onHello(HelloMessage message) {
    final now = _clock().toUtc();
    final existing = _devices[message.deviceId];
    if (existing == null) {
      _devices[message.deviceId] = _DeviceEntry(
        deviceId: message.deviceId,
        name: message.name,
        platform: message.platform,
        appVersion: message.appVersion,
        link: DeviceLinkKind.none,
        budproActive: false,
        btState: 'unknown',
        lastSeenAt: now,
      );
    } else {
      existing
        ..name = message.name
        ..platform = message.platform
        ..appVersion = message.appVersion
        ..lastSeenAt = now;
    }
  }

  /// Updates a device's reported signal state from a [StatusMessage].
  void onStatus(StatusMessage message) {
    final now = _clock().toUtc();
    final existing = _devices[message.deviceId];
    if (existing == null) {
      _devices[message.deviceId] = _DeviceEntry(
        deviceId: message.deviceId,
        name: message.deviceId,
        platform: 'unknown',
        appVersion: '0.0.0',
        link: message.link,
        budproActive: message.budproActive,
        uhostAdvertSeenAt: message.uhostAdvertSeenAt?.toUtc(),
        btState: message.btState,
        lastSeenAt: now,
        releaseOnTake: message.releaseOnTake,
      );
    } else {
      existing
        ..releaseOnTake = message.releaseOnTake
        ..link = message.link
        ..budproActive = message.budproActive
        ..uhostAdvertSeenAt = message.uhostAdvertSeenAt?.toUtc()
        ..btState = message.btState
        ..lastSeenAt = now;
    }
  }

  /// Refreshes [lastSeenAt] for a device that sent a heartbeat ping.
  void onHeartbeat(String deviceId) {
    final existing = _devices[deviceId];
    if (existing != null) {
      existing.lastSeenAt = _clock().toUtc();
    }
  }

  /// Removes a device completely (e.g., manual cleanup in tests).
  void removeDevice(String deviceId) {
    _devices.remove(deviceId);
  }

  /// Builds the current merged [SnapshotMessage].
  SnapshotMessage buildSnapshot() {
    final now = _clock().toUtc();
    final snapshots = <DeviceSyncSnapshot>[];

    for (final entry in _devices.values) {
      final age = now.difference(entry.lastSeenAt);
      final stale = age > staleTimeout;
      snapshots.add(
        DeviceSyncSnapshot(
          deviceId: entry.deviceId,
          name: entry.name,
          platform: entry.platform,
          appVersion: entry.appVersion,
          link: entry.link,
          budproActive: entry.budproActive,
          uhostAdvertSeenAt: entry.uhostAdvertSeenAt,
          btState: entry.btState,
          lastSeenAt: entry.lastSeenAt,
          stale: stale,
          releaseOnTake: entry.releaseOnTake,
        ),
      );
    }

    // Deterministic order: non-stale first, then case-insensitive name, then ID.
    snapshots.sort((a, b) {
      if (a.stale != b.stale) return a.stale ? 1 : -1;
      final nameCmp = a.name.toLowerCase().compareTo(b.name.toLowerCase());
      if (nameCmp != 0) return nameCmp;
      return a.deviceId.compareTo(b.deviceId);
    });

    final holders = <String>[];
    var anyRecentAdvert = false;

    for (final device in snapshots) {
      if (device.stale) continue;
      if (device.link == DeviceLinkKind.ble ||
          device.link == DeviceLinkKind.budpro) {
        holders.add(device.deviceId);
      }
      final seenAt = device.uhostAdvertSeenAt;
      if (seenAt != null) {
        final advertAge = now.difference(seenAt);
        // Allow small clock skew (up to 5s ahead) between LAN devices.
        if (advertAge >= const Duration(seconds: -5) &&
            advertAge <= advertFreshnessWindow) {
          anyRecentAdvert = true;
        }
      }
    }

    final SharedDerivedState derivedState;
    final String? holder;
    if (holders.length == 1) {
      derivedState = SharedDerivedState.held;
      holder = holders.first;
    } else if (holders.length > 1) {
      derivedState = SharedDerivedState.multipleHolders;
      holder = null;
    } else if (anyRecentAdvert) {
      derivedState = SharedDerivedState.free;
      holder = null;
    } else {
      derivedState = SharedDerivedState.unknownHolderOrOff;
      holder = null;
    }

    return SnapshotMessage(
      devices: List.unmodifiable(snapshots),
      holder: holder,
      holders: List.unmodifiable(holders),
      derivedState: derivedState,
      at: now,
    );
  }
}

class _DeviceEntry {
  _DeviceEntry({
    required this.deviceId,
    required this.name,
    required this.platform,
    required this.appVersion,
    required this.link,
    required this.budproActive,
    required this.btState,
    required this.lastSeenAt,
    this.uhostAdvertSeenAt,
    this.releaseOnTake = false,
  });

  final String deviceId;
  String name;
  String platform;
  String appVersion;
  DeviceLinkKind link;
  bool budproActive;
  DateTime? uhostAdvertSeenAt;
  String btState;
  DateTime lastSeenAt;
  bool releaseOnTake;
}
