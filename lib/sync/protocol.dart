import 'dart:convert';

/// Wire protocol version for LAN sync messages.
const int kSyncProtocolVersion = 1;

/// Default WebSocket port for the LAN sync host.
const int kDefaultSyncPort = 47821;

/// mDNS/Bonjour service type announced by the LAN sync host.
const String kSyncServiceType = '_midibt._tcp';

/// Interval between client-to-host heartbeat pings.
const Duration kSyncHeartbeatInterval = Duration(seconds: 5);

/// Age after which a device without a heartbeat or status update is marked stale.
const Duration kSyncStaleTimeout = Duration(seconds: 15);

/// Window during which a reported Uhost BLE advert counts as "free".
const Duration kSyncAdvertFreshnessWindow = Duration(seconds: 15);

/// Whether and how a device currently holds the WIDI interface.
enum DeviceLinkKind {
  none('none'),
  ble('ble'),
  budpro('budpro');

  const DeviceLinkKind(this.wireName);

  final String wireName;

  static DeviceLinkKind fromWire(String? value) {
    switch (value) {
      case 'ble':
        return DeviceLinkKind.ble;
      case 'budpro':
        return DeviceLinkKind.budpro;
      case 'none':
        return DeviceLinkKind.none;
      default:
        throw SyncProtocolException('Invalid link kind: $value');
    }
  }
}

/// Host-merged shared state across all reporting devices on the LAN.
enum SharedDerivedState {
  held('held'),
  free('free'),
  unknownHolderOrOff('unknown_holder_or_off'),
  multipleHolders('multiple_holders');

  const SharedDerivedState(this.wireName);

  final String wireName;

  static SharedDerivedState fromWire(String? value) {
    switch (value) {
      case 'held':
        return SharedDerivedState.held;
      case 'free':
        return SharedDerivedState.free;
      case 'unknown_holder_or_off':
        return SharedDerivedState.unknownHolderOrOff;
      case 'multiple_holders':
        return SharedDerivedState.multipleHolders;
      default:
        throw SyncProtocolException('Invalid derivedState: $value');
    }
  }
}

/// Thrown when a LAN sync JSON payload cannot be parsed or has an unsupported version.
class SyncProtocolException implements Exception {
  const SyncProtocolException(this.message, {this.isVersionMismatch = false});

  final String message;
  final bool isVersionMismatch;

  @override
  String toString() => 'SyncProtocolException($message)';
}

/// Snapshot of a single device's latest reported state inside a [SnapshotMessage].
class DeviceSyncSnapshot {
  const DeviceSyncSnapshot({
    required this.deviceId,
    required this.name,
    required this.platform,
    required this.appVersion,
    required this.link,
    required this.budproActive,
    required this.btState,
    required this.lastSeenAt,
    required this.stale,
    this.uhostAdvertSeenAt,
    this.releaseOnTake = false,
  });

  final String deviceId;
  final String name;
  final String platform;
  final String appVersion;
  final DeviceLinkKind link;
  final bool budproActive;
  final DateTime? uhostAdvertSeenAt;
  final String btState;
  final DateTime lastSeenAt;
  final bool stale;

  /// This device releases the Uhost by itself when another device sends a
  /// take request (its user allowed it, and it can release now).
  final bool releaseOnTake;

  bool get isHolding =>
      !stale && (link == DeviceLinkKind.ble || link == DeviceLinkKind.budpro);

  Map<String, Object?> toJson() => {
    'deviceId': deviceId,
    'name': name,
    'platform': platform,
    'appVersion': appVersion,
    'link': link.wireName,
    'budproActive': budproActive,
    'uhostAdvertSeenAt': uhostAdvertSeenAt?.toUtc().toIso8601String(),
    'btState': btState,
    'lastSeenAt': lastSeenAt.toUtc().toIso8601String(),
    'stale': stale,
    if (releaseOnTake) 'releaseOnTake': true,
  };

  static DeviceSyncSnapshot fromJson(Map<String, Object?> json) {
    return DeviceSyncSnapshot(
      deviceId: _requireString(json, 'deviceId'),
      name: _requireString(json, 'name'),
      platform: _optionalString(json, 'platform') ?? 'unknown',
      appVersion: _optionalString(json, 'appVersion') ?? '0.0.0',
      link: DeviceLinkKind.fromWire(_requireString(json, 'link')),
      budproActive: _optionalBool(json, 'budproActive') ?? false,
      uhostAdvertSeenAt: _optionalDateTime(json, 'uhostAdvertSeenAt'),
      btState: _optionalString(json, 'btState') ?? 'unknown',
      lastSeenAt: _requireDateTime(json, 'lastSeenAt'),
      stale: _optionalBool(json, 'stale') ?? false,
      releaseOnTake: _optionalBool(json, 'releaseOnTake') ?? false,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DeviceSyncSnapshot &&
        other.deviceId == deviceId &&
        other.name == name &&
        other.platform == platform &&
        other.appVersion == appVersion &&
        other.link == link &&
        other.budproActive == budproActive &&
        other.uhostAdvertSeenAt == uhostAdvertSeenAt &&
        other.btState == btState &&
        other.lastSeenAt == lastSeenAt &&
        other.stale == stale &&
        other.releaseOnTake == releaseOnTake;
  }

  @override
  int get hashCode => Object.hash(
    deviceId,
    name,
    platform,
    appVersion,
    link,
    budproActive,
    uhostAdvertSeenAt,
    btState,
    lastSeenAt,
    stale,
    releaseOnTake,
  );
}

/// Base class for all versioned JSON LAN sync messages.
sealed class SyncMessage {
  const SyncMessage({required this.version});

  final int version;
  String get type;

  Map<String, Object?> toJson();

  String encode() => jsonEncode(toJson());

  static SyncMessage decode(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException catch (e) {
      throw SyncProtocolException('Malformed JSON: ${e.message}');
    }
    if (decoded is! Map<String, Object?>) {
      throw const SyncProtocolException('Message root must be a JSON object');
    }
    return fromJson(decoded);
  }

  static SyncMessage fromJson(Map<String, Object?> json) {
    final version = json['v'];
    if (version is! int) {
      throw const SyncProtocolException('Missing or invalid protocol version "v"');
    }
    if (version != kSyncProtocolVersion) {
      throw SyncProtocolException(
        'Unsupported protocol version: $version (expected $kSyncProtocolVersion)',
        isVersionMismatch: true,
      );
    }

    final type = _requireString(json, 'type');
    switch (type) {
      case 'hello':
        return HelloMessage(
          version: version,
          deviceId: _requireString(json, 'deviceId'),
          name: _requireString(json, 'name'),
          platform: _requireString(json, 'platform'),
          appVersion: _requireString(json, 'appVersion'),
        );
      case 'status':
        return StatusMessage(
          version: version,
          deviceId: _requireString(json, 'deviceId'),
          link: DeviceLinkKind.fromWire(_requireString(json, 'link')),
          budproActive: _optionalBool(json, 'budproActive') ?? false,
          uhostAdvertSeenAt: _optionalDateTime(json, 'uhostAdvertSeenAt'),
          btState: _requireString(json, 'btState'),
          at: _requireDateTime(json, 'at'),
          releaseOnTake: _optionalBool(json, 'releaseOnTake') ?? false,
        );
      case 'snapshot':
        final rawDevices = json['devices'];
        if (rawDevices is! List) {
          throw const SyncProtocolException('snapshot.devices must be a list');
        }
        final devices = <DeviceSyncSnapshot>[];
        for (final item in rawDevices) {
          if (item is! Map<String, Object?>) {
            throw const SyncProtocolException(
              'Each item in snapshot.devices must be an object',
            );
          }
          devices.add(DeviceSyncSnapshot.fromJson(item));
        }
        final rawHolders = json['holders'];
        final holders = <String>[];
        if (rawHolders is List) {
          for (final item in rawHolders) {
            if (item is String && item.isNotEmpty) {
              holders.add(item);
            }
          }
        }
        final holder = _optionalString(json, 'holder');
        if (holders.isEmpty && holder != null && holder.isNotEmpty) {
          holders.add(holder);
        }
        return SnapshotMessage(
          version: version,
          devices: List.unmodifiable(devices),
          holder: holder,
          holders: List.unmodifiable(holders),
          derivedState: SharedDerivedState.fromWire(
            _requireString(json, 'derivedState'),
          ),
          at: _requireDateTime(json, 'at'),
        );
      case 'request_keyboard':
        return RequestKeyboardMessage(
          version: version,
          fromDeviceId: _requireString(json, 'fromDeviceId'),
          fromDeviceName: _optionalString(json, 'fromDeviceName'),
          at: _optionalDateTime(json, 'at'),
          take: _optionalBool(json, 'take') ?? false,
        );
      case 'ping':
        return PingMessage(
          version: version,
          at: _requireDateTime(json, 'at'),
        );
      case 'pong':
        return PongMessage(
          version: version,
          at: _requireDateTime(json, 'at'),
        );
      default:
        throw SyncProtocolException('Unknown message type: $type');
    }
  }
}

/// Client -> host handshake sent right after connecting.
class HelloMessage extends SyncMessage {
  const HelloMessage({
    required this.deviceId,
    required this.name,
    required this.platform,
    required this.appVersion,
    super.version = kSyncProtocolVersion,
  });

  final String deviceId;
  final String name;
  final String platform;
  final String appVersion;

  @override
  String get type => 'hello';

  @override
  Map<String, Object?> toJson() => {
    'v': version,
    'type': type,
    'deviceId': deviceId,
    'name': name,
    'platform': platform,
    'appVersion': appVersion,
  };
}

/// Client -> host local status update sent on change and with heartbeats.
class StatusMessage extends SyncMessage {
  const StatusMessage({
    required this.deviceId,
    required this.link,
    required this.budproActive,
    required this.btState,
    required this.at,
    this.uhostAdvertSeenAt,
    this.releaseOnTake = false,
    super.version = kSyncProtocolVersion,
  });

  final String deviceId;
  final DeviceLinkKind link;
  final bool budproActive;
  final DateTime? uhostAdvertSeenAt;
  final String btState;
  final DateTime at;

  /// See [DeviceSyncSnapshot.releaseOnTake]. Optional on the wire, so older
  /// apps read it as false.
  final bool releaseOnTake;

  @override
  String get type => 'status';

  @override
  Map<String, Object?> toJson() => {
    'v': version,
    'type': type,
    'deviceId': deviceId,
    'link': link.wireName,
    'budproActive': budproActive,
    'uhostAdvertSeenAt': uhostAdvertSeenAt?.toUtc().toIso8601String(),
    'btState': btState,
    'at': at.toUtc().toIso8601String(),
    if (releaseOnTake) 'releaseOnTake': true,
  };
}

/// Host -> all clients merged state broadcast.
class SnapshotMessage extends SyncMessage {
  const SnapshotMessage({
    required this.devices,
    required this.derivedState,
    required this.at,
    this.holder,
    this.holders = const [],
    super.version = kSyncProtocolVersion,
  });

  final List<DeviceSyncSnapshot> devices;
  final String? holder;
  final List<String> holders;
  final SharedDerivedState derivedState;
  final DateTime at;

  @override
  String get type => 'snapshot';

  DeviceSyncSnapshot? deviceById(String deviceId) {
    for (final d in devices) {
      if (d.deviceId == deviceId) return d;
    }
    return null;
  }

  @override
  Map<String, Object?> toJson() => {
    'v': version,
    'type': type,
    'devices': devices.map((d) => d.toJson()).toList(),
    'holder': holder,
    'holders': holders,
    'derivedState': derivedState.wireName,
    'at': at.toUtc().toIso8601String(),
  };
}

/// Client -> host -> holder handover request.
///
/// With [take], the holder releases the Uhost by itself if its user allowed
/// it ([DeviceSyncSnapshot.releaseOnTake]); otherwise, and in apps that do not
/// know the field, it is an ordinary request that the holder answers by hand.
class RequestKeyboardMessage extends SyncMessage {
  const RequestKeyboardMessage({
    required this.fromDeviceId,
    this.fromDeviceName,
    this.at,
    this.take = false,
    super.version = kSyncProtocolVersion,
  });

  final String fromDeviceId;
  final String? fromDeviceName;
  final DateTime? at;
  final bool take;

  @override
  String get type => 'request_keyboard';

  @override
  Map<String, Object?> toJson() => {
    'v': version,
    'type': type,
    'fromDeviceId': fromDeviceId,
    if (fromDeviceName != null) 'fromDeviceName': fromDeviceName,
    if (at != null) 'at': at!.toUtc().toIso8601String(),
    if (take) 'take': true,
  };
}

/// Client -> host heartbeat ping.
class PingMessage extends SyncMessage {
  const PingMessage({
    required this.at,
    super.version = kSyncProtocolVersion,
  });

  final DateTime at;

  @override
  String get type => 'ping';

  @override
  Map<String, Object?> toJson() => {
    'v': version,
    'type': type,
    'at': at.toUtc().toIso8601String(),
  };
}

/// Host -> client heartbeat pong.
class PongMessage extends SyncMessage {
  const PongMessage({
    required this.at,
    super.version = kSyncProtocolVersion,
  });

  final DateTime at;

  @override
  String get type => 'pong';

  @override
  Map<String, Object?> toJson() => {
    'v': version,
    'type': type,
    'at': at.toUtc().toIso8601String(),
  };
}

String _requireString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! String || value.isEmpty) {
    throw SyncProtocolException('Missing or empty string field "$key"');
  }
  return value;
}

String? _optionalString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! String) {
    throw SyncProtocolException('Field "$key" must be a string or null');
  }
  return value;
}

bool? _optionalBool(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value == null) return null;
  if (value is! bool) {
    throw SyncProtocolException('Field "$key" must be a bool or null');
  }
  return value;
}

DateTime _requireDateTime(Map<String, Object?> json, String key) {
  final raw = _requireString(json, key);
  final parsed = DateTime.tryParse(raw);
  if (parsed == null) {
    throw SyncProtocolException('Invalid ISO-8601 timestamp in "$key": $raw');
  }
  return parsed.toUtc();
}

DateTime? _optionalDateTime(Map<String, Object?> json, String key) {
  final raw = _optionalString(json, key);
  if (raw == null || raw.isEmpty) return null;
  final parsed = DateTime.tryParse(raw);
  if (parsed == null) {
    throw SyncProtocolException('Invalid ISO-8601 timestamp in "$key": $raw');
  }
  return parsed.toUtc();
}
