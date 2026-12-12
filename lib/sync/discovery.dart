import 'dart:async';

import 'package:bonsoir/bonsoir.dart';

import 'protocol.dart';

/// A LAN sync host discovered via mDNS/Bonjour (`_midibt._tcp`).
class DiscoveredSyncHost {
  const DiscoveredSyncHost({
    required this.name,
    required this.host,
    required this.port,
    this.protocolVersion = kSyncProtocolVersion,
  });

  final String name;
  final String host;
  final int port;
  final int protocolVersion;

  Uri get wsUri => Uri(scheme: 'ws', host: host, port: port, path: '/ws');

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DiscoveredSyncHost &&
        other.name == name &&
        other.host == host &&
        other.port == port &&
        other.protocolVersion == protocolVersion;
  }

  @override
  int get hashCode => Object.hash(name, host, port, protocolVersion);

  @override
  String toString() => 'DiscoveredSyncHost($name @ $host:$port v$protocolVersion)';
}

/// Announces this device as a LAN sync host via mDNS/Bonjour.
abstract class SyncAnnouncer {
  Future<void> start({
    required String hostName,
    required int port,
    int protocolVersion = kSyncProtocolVersion,
  });
  Future<void> stop();
}

/// Discovers LAN sync hosts announcing `_midibt._tcp`.
abstract class SyncDiscovery {
  Stream<List<DiscoveredSyncHost>> get hosts;
  List<DiscoveredSyncHost> get current;
  Future<void> start();
  Future<void> stop();
  Future<void> dispose();
}

/// No-op announcer for tests and `--fake` runs.
class NoopSyncAnnouncer implements SyncAnnouncer {
  @override
  Future<void> start({
    required String hostName,
    required int port,
    int protocolVersion = kSyncProtocolVersion,
  }) async {}

  @override
  Future<void> stop() async {}
}

/// No-op discovery for tests and `--fake` runs.
class NoopSyncDiscovery implements SyncDiscovery {
  final _controller = StreamController<List<DiscoveredSyncHost>>.broadcast();

  @override
  Stream<List<DiscoveredSyncHost>> get hosts => _controller.stream;

  @override
  List<DiscoveredSyncHost> get current => const [];

  @override
  Future<void> start() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

/// Bonsoir-backed mDNS announcer for `_midibt._tcp`.
class BonsoirSyncAnnouncer implements SyncAnnouncer {
  BonsoirBroadcast? _broadcast;

  @override
  Future<void> start({
    required String hostName,
    required int port,
    int protocolVersion = kSyncProtocolVersion,
  }) async {
    await stop();
    final safeName = hostName.trim().isEmpty ? 'MIDIBT Home Host' : hostName.trim();
    final service = BonsoirService(
      name: safeName,
      type: kSyncServiceType,
      port: port,
      attributes: {
        'v': '$protocolVersion',
        'host': safeName,
      },
    );
    final broadcast = BonsoirBroadcast(service: service, printLogs: false);
    _broadcast = broadcast;
    await broadcast.initialize();
    await broadcast.start();
  }

  @override
  Future<void> stop() async {
    final active = _broadcast;
    _broadcast = null;
    if (active != null && !active.isStopped) {
      try {
        await active.stop();
      } catch (_) {}
    }
  }
}

/// Wait before a new mDNS browse after the platform ends one with an error.
const Duration kDiscoveryRetryDelay = Duration(seconds: 3);

/// Bonsoir-backed mDNS discovery for `_midibt._tcp`.
class BonsoirSyncDiscovery implements SyncDiscovery {
  final _controller = StreamController<List<DiscoveredSyncHost>>.broadcast();
  final Map<String, DiscoveredSyncHost> _found = {};

  BonsoirDiscovery? _discovery;
  StreamSubscription<BonsoirDiscoveryEvent>? _sub;
  Timer? _retryTimer;
  List<DiscoveredSyncHost> _current = const [];
  bool _active = false;
  bool _disposed = false;

  @override
  Stream<List<DiscoveredSyncHost>> get hosts => _controller.stream;

  @override
  List<DiscoveredSyncHost> get current => _current;

  @override
  Future<void> start() async {
    if (_disposed) return;
    await stop();
    _active = true;
    await _browse();
  }

  /// Starts a new mDNS browse. Keeps hosts already found, so a restart after
  /// an error does not drop the current host.
  Future<void> _browse() async {
    await _stopBrowse();
    if (!_active || _disposed) return;

    final discovery = BonsoirDiscovery(
      type: kSyncServiceType,
      printLogs: false,
    );
    _discovery = discovery;
    try {
      await discovery.initialize();
      if (!_active || _disposed || !identical(_discovery, discovery)) {
        await discovery.stop();
        return;
      }

      _sub = discovery.eventStream?.listen(
        (event) => _onEvent(discovery, event),
        // iOS ends the browse with an error (for example -65569
        // DefunctConnection) when the app is suspended or while the Local
        // Network prompt is open. Start a new browse.
        onError: (Object _) => _scheduleRestart(),
      );

      await discovery.start();
    } catch (_) {
      _scheduleRestart();
    }
  }

  void _onEvent(BonsoirDiscovery discovery, BonsoirDiscoveryEvent event) {
    if (_disposed) return;
    switch (event) {
      case BonsoirDiscoveryServiceFoundEvent(:final service):
        discovery.serviceResolver.resolveService(service);
      case BonsoirDiscoveryServiceResolvedEvent(:final service):
      case BonsoirDiscoveryServiceUpdatedEvent(:final service):
        _recordResolved(service);
      case BonsoirDiscoveryServiceLostEvent(:final service):
        if (_found.remove(service.name) != null) {
          _emit();
        }
      case BonsoirDiscoveryStartedEvent():
      case BonsoirDiscoveryServiceResolveFailedEvent():
      case BonsoirDiscoveryStoppedEvent():
      case BonsoirDiscoveryUnknownEvent():
        break;
    }
  }

  void _scheduleRestart() {
    if (!_active || _disposed) return;
    _retryTimer?.cancel();
    _retryTimer = Timer(kDiscoveryRetryDelay, () => unawaited(_browse()));
  }

  void _recordResolved(BonsoirService service) {
    final host = _pickBestHost(service);
    if (host == null || service.port <= 0) return;

    final version =
        int.tryParse(service.attributes['v'] ?? '') ?? kSyncProtocolVersion;
    final displayName = service.attributes['host']?.trim().isNotEmpty == true
        ? service.attributes['host']!.trim()
        : service.name;

    _found[service.name] = DiscoveredSyncHost(
      name: displayName,
      host: host,
      port: service.port,
      protocolVersion: version,
    );
    _emit();
  }

  static String? _pickBestHost(BonsoirService service) {
    // Prefer a non-loopback IPv4 address when available.
    for (final addr in service.hostAddresses) {
      final trimmed = addr.trim();
      if (trimmed.isNotEmpty && !trimmed.contains(':')) {
        return trimmed;
      }
    }
    final hostname = service.hostname?.trim();
    if (hostname != null && hostname.isNotEmpty) {
      return hostname;
    }
    for (final addr in service.hostAddresses) {
      final trimmed = addr.trim();
      if (trimmed.isNotEmpty) {
        return trimmed;
      }
    }
    return null;
  }

  void _emit() {
    if (_disposed) return;
    final list = _found.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _current = List.unmodifiable(list);
    _controller.add(_current);
  }

  @override
  Future<void> stop() async {
    _active = false;
    await _stopBrowse();
    if (_found.isNotEmpty) {
      _found.clear();
      _emit();
    }
  }

  Future<void> _stopBrowse() async {
    _retryTimer?.cancel();
    _retryTimer = null;
    await _sub?.cancel();
    _sub = null;
    final active = _discovery;
    _discovery = null;
    if (active != null && !active.isStopped) {
      try {
        await active.stop();
      } catch (_) {}
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    await stop();
    await _controller.close();
  }
}
