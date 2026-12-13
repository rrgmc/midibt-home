import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../core/app_settings.dart';
import '../core/status_model.dart';
import '../detect/ble_signals.dart';
import 'discovery.dart';
import 'host_client.dart';
import 'host_server.dart';
import 'protocol.dart';

/// Immutable UI-facing state of the LAN sync subsystem.
class SyncCoordinatorState {
  const SyncCoordinatorState({
    this.syncEnabled = false,
    this.hostMode = false,
    this.hostRunning = false,
    this.hostPort,
    this.hostError,
    this.connectionState = SyncConnectionState.disconnected,
    this.targetUri,
    this.discoveredHosts = const [],
    this.latestSnapshot,
    this.lastError,
  });

  final bool syncEnabled;
  final bool hostMode;
  final bool hostRunning;
  final int? hostPort;
  final String? hostError;
  final SyncConnectionState connectionState;
  final Uri? targetUri;
  final List<DiscoveredSyncHost> discoveredHosts;
  final SnapshotMessage? latestSnapshot;
  final String? lastError;

  bool get isConnected => connectionState == SyncConnectionState.connected;
  bool get isSharedAvailable =>
      syncEnabled && isConnected && latestSnapshot != null;

  SyncCoordinatorState copyWith({
    bool? syncEnabled,
    bool? hostMode,
    bool? hostRunning,
    int? hostPort,
    bool clearHostPort = false,
    String? hostError,
    bool clearHostError = false,
    SyncConnectionState? connectionState,
    Uri? targetUri,
    bool clearTargetUri = false,
    List<DiscoveredSyncHost>? discoveredHosts,
    SnapshotMessage? latestSnapshot,
    bool clearLatestSnapshot = false,
    String? lastError,
    bool clearLastError = false,
  }) {
    return SyncCoordinatorState(
      syncEnabled: syncEnabled ?? this.syncEnabled,
      hostMode: hostMode ?? this.hostMode,
      hostRunning: hostRunning ?? this.hostRunning,
      hostPort: clearHostPort ? null : (hostPort ?? this.hostPort),
      hostError: clearHostError ? null : (hostError ?? this.hostError),
      connectionState: connectionState ?? this.connectionState,
      targetUri: clearTargetUri ? null : (targetUri ?? this.targetUri),
      discoveredHosts: discoveredHosts ?? this.discoveredHosts,
      latestSnapshot: clearLatestSnapshot
          ? null
          : (latestSnapshot ?? this.latestSnapshot),
      lastError: clearLastError ? null : (lastError ?? this.lastError),
    );
  }
}

/// Orchestrates [SyncHostServer], [SyncAnnouncer], [SyncDiscovery], and
/// [SyncHostClient] for the Flutter app.
class SyncCoordinator extends ChangeNotifier {
  SyncCoordinator({
    SyncAnnouncer? announcer,
    SyncDiscovery? discovery,
    SyncHostServer? server,
    SyncHostClient? client,
    DateTime Function()? clock,
    this.hostBindAddress,
    this.forceEphemeralHostPort = false,
  }) : _announcer = announcer ?? BonsoirSyncAnnouncer(),
       _discovery = discovery ?? BonsoirSyncDiscovery(),
       _server = server ?? SyncHostServer(clock: clock),
       _client = client ?? SyncHostClient(clock: clock),
       _clock = clock ?? DateTime.now {
    _clientSub = _client.states.listen(_onClientStateChanged);
    _discoverySub = _discovery.hosts.listen(_onDiscoveredHostsChanged);
  }

  final SyncAnnouncer _announcer;
  final SyncDiscovery _discovery;
  final SyncHostServer _server;
  final SyncHostClient _client;
  final DateTime Function() _clock;
  final InternetAddress? hostBindAddress;
  final bool forceEphemeralHostPort;

  SyncCoordinatorState _state = const SyncCoordinatorState();
  StreamSubscription<SyncClientState>? _clientSub;
  StreamSubscription<List<DiscoveredSyncHost>>? _discoverySub;

  AppSettings? _activeSettings;
  _SentStatusKey? _lastSentStatus;
  bool _disposed = false;

  SyncCoordinatorState get state => _state;
  Stream<RequestKeyboardMessage> get keyboardRequests =>
      _client.keyboardRequests;

  /// Applies [settings] (starting/stopping host server, mDNS, and client).
  Future<void> configure({
    required AppSettings settings,
    required String platform,
    required String appVersion,
  }) async {
    if (_disposed) return;

    final prev = _activeSettings;
    _activeSettings = settings;

    if (settings.deviceId.isNotEmpty) {
      _client.updateIdentity(
        HelloMessage(
          deviceId: settings.deviceId,
          name: settings.deviceName,
          platform: platform,
          appVersion: appVersion,
        ),
      );
    }

    if (!settings.syncEnabled) {
      await _stopHost();
      await _discovery.stop();
      await _client.setTarget(null);
      _updateState(
        const SyncCoordinatorState(
          syncEnabled: false,
          hostMode: false,
        ),
      );
      return;
    }

    if (settings.hostMode) {
      await _discovery.stop();

      final needsRestart =
          !_server.isRunning ||
          prev == null ||
          !prev.hostMode ||
          (!forceEphemeralHostPort && prev.syncPort != settings.syncPort) ||
          prev.deviceName != settings.deviceName;

      if (needsRestart) {
        await _stopHost();
        final requestedPort = forceEphemeralHostPort ? 0 : settings.syncPort;
        try {
          final boundPort = await _server.start(
            port: requestedPort,
            address: hostBindAddress,
          );
          if (_disposed) return;
          try {
            await _announcer.start(
              hostName: settings.deviceName,
              port: boundPort,
            );
          } catch (_) {
            // mDNS announcement is best-effort; host still works via direct IP.
          }
          _updateState(
            _state.copyWith(
              syncEnabled: true,
              hostMode: true,
              hostRunning: true,
              hostPort: boundPort,
              clearHostError: true,
            ),
          );
          final localUri = Uri(
            scheme: 'ws',
            host: '127.0.0.1',
            port: boundPort,
            path: '/ws',
          );
          await _client.setTarget(localUri);
        } catch (e) {
          _updateState(
            _state.copyWith(
              syncEnabled: true,
              hostMode: true,
              hostRunning: false,
              clearHostPort: true,
              hostError: 'Could not start host server: $e',
            ),
          );
          await _client.setTarget(null);
        }
      } else {
        _updateState(
          _state.copyWith(
            syncEnabled: true,
            hostMode: true,
          ),
        );
      }
      return;
    }

    // Client-only mode.
    await _stopHost();
    _updateState(
      _state.copyWith(
        syncEnabled: true,
        hostMode: false,
        hostRunning: false,
        clearHostPort: true,
        clearHostError: true,
      ),
    );

    final manualUri = parseManualHostUri(
      settings.manualHostAddress,
      defaultPort: settings.syncPort,
    );
    if (manualUri != null) {
      await _discovery.stop();
      await _client.setTarget(manualUri);
      return;
    }

    await _discovery.start();
    _selectDiscoveredHost(_discovery.current);
  }

  /// Publishes the device's latest derived status to the host when changed.
  void publishLocalStatus({
    required String deviceId,
    required DerivedStatus local,
    required BleSnapshot ble,
    bool releaseOnTake = false,
  }) {
    if (_disposed || deviceId.isEmpty) return;

    final DeviceLinkKind link;
    switch (local.kind) {
      case LocalStatusKind.heldByThisDeviceBle:
        link = DeviceLinkKind.ble;
      case LocalStatusKind.heldByThisDeviceBudPro:
        link = DeviceLinkKind.budpro;
      case LocalStatusKind.free:
      case LocalStatusKind.takenByKnownDevice:
      case LocalStatusKind.multipleHolders:
      case LocalStatusKind.takenByOtherOrOff:
      case LocalStatusKind.unknown:
        link = DeviceLinkKind.none;
    }

    final budproActive = local.budProStatus == BudProLinkStatus.active;
    final advertSeenAt = local.uhostAdvertSeenAt?.toUtc();
    final btState = ble.adapterState;

    final key = _SentStatusKey(
      deviceId: deviceId,
      link: link,
      budproActive: budproActive,
      uhostAdvertSeenAt: advertSeenAt,
      btState: btState,
      releaseOnTake: releaseOnTake,
    );
    if (key == _lastSentStatus) return;
    _lastSentStatus = key;

    _client.updateLocalStatus(
      StatusMessage(
        deviceId: deviceId,
        link: link,
        budproActive: budproActive,
        uhostAdvertSeenAt: advertSeenAt,
        btState: btState,
        at: _clock().toUtc(),
        releaseOnTake: releaseOnTake,
      ),
    );
  }

  /// Sends a `request_keyboard` message to the current holder via the host.
  /// With [take], a holder that allows it releases the Uhost by itself.
  void sendRequestKeyboard({bool take = false}) {
    if (_disposed) return;
    _client.sendRequestKeyboard(take: take);
  }

  void _onClientStateChanged(SyncClientState clientState) {
    if (_disposed) return;
    _updateState(
      _state.copyWith(
        connectionState: clientState.connectionState,
        targetUri: clientState.targetUri,
        clearTargetUri: clientState.targetUri == null,
        latestSnapshot: clientState.latestSnapshot,
        clearLatestSnapshot: clientState.latestSnapshot == null,
        lastError: clientState.lastError,
        clearLastError: clientState.lastError == null,
      ),
    );
  }

  void _onDiscoveredHostsChanged(List<DiscoveredSyncHost> hosts) {
    if (_disposed) return;
    _updateState(_state.copyWith(discoveredHosts: hosts));

    final settings = _activeSettings;
    if (settings == null ||
        !settings.syncEnabled ||
        settings.hostMode ||
        parseManualHostUri(
              settings.manualHostAddress,
              defaultPort: settings.syncPort,
            ) !=
            null) {
      return;
    }
    _selectDiscoveredHost(hosts);
  }

  void _selectDiscoveredHost(List<DiscoveredSyncHost> hosts) {
    DiscoveredSyncHost? match;
    for (final host in hosts) {
      if (host.protocolVersion == kSyncProtocolVersion) {
        match = host;
        break;
      }
    }
    if (match != null) {
      unawaited(_client.setTarget(match.wsUri));
    } else if (!_client.current.isConnected) {
      unawaited(_client.setTarget(null));
    }
  }

  Future<void> _stopHost() async {
    await _announcer.stop();
    await _server.stop();
  }

  void _updateState(SyncCoordinatorState next) {
    _state = next;
    notifyListeners();
  }

  /// Parses an optional manual host string (`host` or `host:port`) into a ws URI.
  static Uri? parseManualHostUri(String? raw, {int defaultPort = kDefaultSyncPort}) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    if (trimmed.startsWith('ws://') || trimmed.startsWith('wss://')) {
      final parsed = Uri.tryParse(trimmed);
      if (parsed == null || parsed.host.isEmpty) return null;
      return parsed.replace(
        port: parsed.hasPort ? parsed.port : defaultPort,
        path: parsed.path.isEmpty || parsed.path == '/' ? '/ws' : parsed.path,
      );
    }

    // Handle `host:port` (non-IPv6) or bare `host`.
    var host = trimmed;
    var port = defaultPort;
    final lastColon = trimmed.lastIndexOf(':');
    if (lastColon > 0 && trimmed.indexOf(':') == lastColon) {
      final parsedPort = int.tryParse(trimmed.substring(lastColon + 1));
      if (parsedPort != null && parsedPort > 0 && parsedPort <= 65535) {
        host = trimmed.substring(0, lastColon);
        port = parsedPort;
      }
    }

    if (host.isEmpty) return null;
    return Uri(scheme: 'ws', host: host, port: port, path: '/ws');
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_clientSub?.cancel());
    unawaited(_discoverySub?.cancel());
    unawaited(_announcer.stop());
    unawaited(_discovery.dispose());
    unawaited(_client.dispose());
    unawaited(_server.dispose());
    super.dispose();
  }
}

class _SentStatusKey {
  const _SentStatusKey({
    required this.deviceId,
    required this.link,
    required this.budproActive,
    required this.uhostAdvertSeenAt,
    required this.btState,
    required this.releaseOnTake,
  });

  final String deviceId;
  final DeviceLinkKind link;
  final bool budproActive;
  final DateTime? uhostAdvertSeenAt;
  final String btState;
  final bool releaseOnTake;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is _SentStatusKey &&
        other.deviceId == deviceId &&
        other.link == link &&
        other.budproActive == budproActive &&
        other.uhostAdvertSeenAt == uhostAdvertSeenAt &&
        other.btState == btState &&
        other.releaseOnTake == releaseOnTake;
  }

  @override
  int get hashCode => Object.hash(
    deviceId,
    link,
    budproActive,
    uhostAdvertSeenAt,
    btState,
    releaseOnTake,
  );
}

/// Simulated remote LAN peer preset for `--fake` mode.
enum FakeLanPeerPreset {
  ipadHoldingBle('iPad (holding BLE)', 'fake-ipad', 'iPad', 'ios'),
  macbookFree('MacBook (sees Free)', 'fake-mac', 'MacBook', 'macos'),
  phoneHoldingBudPro(
    'Phone (Bud Pro active)',
    'fake-phone',
    'Pixel Phone',
    'android',
  );

  const FakeLanPeerPreset(this.label, this.deviceId, this.name, this.platform);

  final String label;
  final String deviceId;
  final String name;
  final String platform;
}

/// Spawns real loopback [SyncHostClient] instances in `--fake` mode so
/// multi-device LAN sync and staleness can be tested on one machine.
class FakeLanPeersRig {
  FakeLanPeersRig(this._coordinator);

  final SyncCoordinator _coordinator;
  final Map<FakeLanPeerPreset, SyncHostClient> _active = {};
  final Map<FakeLanPeerPreset, StreamSubscription<RequestKeyboardMessage>>
  _requestSubs = {};

  bool isActive(FakeLanPeerPreset preset) => _active.containsKey(preset);

  /// Makes [preset] send a `request_keyboard` to the current holder; with
  /// [take], a take request.
  void requestFrom(FakeLanPeerPreset preset, {bool take = false}) {
    _active[preset]?.sendRequestKeyboard(take: take);
  }

  Future<void> toggle(FakeLanPeerPreset preset) async {
    final existing = _active.remove(preset);
    if (existing != null) {
      await _requestSubs.remove(preset)?.cancel();
      await existing.dispose();
      return;
    }

    final port = _coordinator.state.hostPort;
    if (port == null) return;

    final client = SyncHostClient(
      initialReconnectDelay: const Duration(milliseconds: 200),
    );
    _active[preset] = client;

    // A holding peer releases (and sees the Uhost advertising) 2 s after a
    // request, so the requester's flow can be watched end to end.
    _requestSubs[preset] = client.keyboardRequests.listen((_) {
      Timer(const Duration(seconds: 2), () {
        if (_active[preset] != client) return;
        final now = DateTime.now().toUtc();
        client.updateLocalStatus(
          StatusMessage(
            deviceId: preset.deviceId,
            link: DeviceLinkKind.none,
            budproActive: false,
            uhostAdvertSeenAt: now,
            btState: 'on',
            at: now,
          ),
        );
      });
    });

    client.updateIdentity(
      HelloMessage(
        deviceId: preset.deviceId,
        name: preset.name,
        platform: preset.platform,
        appVersion: '1.0.0-fake',
      ),
    );

    final now = DateTime.now().toUtc();
    switch (preset) {
      case FakeLanPeerPreset.ipadHoldingBle:
        client.updateLocalStatus(
          StatusMessage(
            deviceId: preset.deviceId,
            link: DeviceLinkKind.ble,
            budproActive: false,
            btState: 'on',
            at: now,
          ),
        );
      case FakeLanPeerPreset.macbookFree:
        client.updateLocalStatus(
          StatusMessage(
            deviceId: preset.deviceId,
            link: DeviceLinkKind.none,
            budproActive: false,
            uhostAdvertSeenAt: now,
            btState: 'on',
            at: now,
          ),
        );
      case FakeLanPeerPreset.phoneHoldingBudPro:
        client.updateLocalStatus(
          StatusMessage(
            deviceId: preset.deviceId,
            link: DeviceLinkKind.budpro,
            budproActive: true,
            btState: 'on',
            at: now,
          ),
        );
    }

    await client.setTarget(
      Uri(scheme: 'ws', host: '127.0.0.1', port: port, path: '/ws'),
    );
  }

  Future<void> dispose() async {
    for (final sub in _requestSubs.values) {
      await sub.cancel();
    }
    _requestSubs.clear();
    final clients = _active.values.toList();
    _active.clear();
    for (final client in clients) {
      await client.dispose();
    }
  }
}
