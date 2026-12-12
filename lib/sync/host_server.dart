import 'dart:async';
import 'dart:io';

import 'host_state.dart';
import 'protocol.dart';

/// Embedded `dart:io` WebSocket server for the LAN sync host.
///
/// Accepts WebSocket connections on `/ws`, aggregates device status updates in
/// [SyncHostState], broadcasts merged [SnapshotMessage]s to all clients on
/// change, and forwards [RequestKeyboardMessage]s to the current holder(s).
class SyncHostServer {
  SyncHostServer({
    DateTime Function()? clock,
    Duration staleTimeout = kSyncStaleTimeout,
    Duration advertFreshnessWindow = kSyncAdvertFreshnessWindow,
    this.stalenessCheckInterval = const Duration(seconds: 1),
  }) : _clock = clock ?? DateTime.now,
       _state = SyncHostState(
         clock: clock,
         staleTimeout: staleTimeout,
         advertFreshnessWindow: advertFreshnessWindow,
       ) {
    _lastSnapshot = _state.buildSnapshot();
  }

  final DateTime Function() _clock;
  final SyncHostState _state;
  final Duration stalenessCheckInterval;

  final _snapshotController = StreamController<SnapshotMessage>.broadcast();
  final Set<_ClientSession> _sessions = {};

  HttpServer? _server;
  Timer? _stalenessTimer;
  late SnapshotMessage _lastSnapshot;
  bool _disposed = false;

  bool get isRunning => _server != null;
  int? get boundPort => _server?.port;
  int get connectedClientCount => _sessions.length;
  SnapshotMessage get currentSnapshot => _lastSnapshot;
  Stream<SnapshotMessage> get snapshots => _snapshotController.stream;

  /// Starts listening for WebSocket connections on [address]:[port].
  Future<int> start({
    int port = kDefaultSyncPort,
    InternetAddress? address,
  }) async {
    if (_disposed) {
      throw StateError('SyncHostServer has been disposed');
    }
    if (_server != null) return _server!.port;

    final server = await HttpServer.bind(
      address ?? InternetAddress.anyIPv4,
      port,
      shared: false,
    );
    _server = server;

    server.listen(
      _handleRequest,
      onError: (_) {},
      cancelOnError: false,
    );

    _stalenessTimer = Timer.periodic(stalenessCheckInterval, (_) {
      _broadcastIfChanged();
    });

    return server.port;
  }

  Future<void> _handleRequest(HttpRequest request) async {
    if (request.uri.path == '/ws' &&
        WebSocketTransformer.isUpgradeRequest(request)) {
      try {
        final socket = await WebSocketTransformer.upgrade(request);
        _attachSocket(socket);
      } catch (_) {
        try {
          request.response.statusCode = HttpStatus.badRequest;
          await request.response.close();
        } catch (_) {}
      }
      return;
    }

    if (request.uri.path == '/health' || request.uri.path == '/') {
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write('{"service":"midibt","v":$kSyncProtocolVersion}');
      await request.response.close();
      return;
    }

    request.response.statusCode = HttpStatus.notFound;
    await request.response.close();
  }

  void _attachSocket(WebSocket socket) {
    final session = _ClientSession(socket);
    _sessions.add(session);

    // Send the latest snapshot immediately on connect.
    _sendSafe(session, _state.buildSnapshot().encode());

    socket.listen(
      (data) => _handleMessage(session, data),
      onDone: () => _sessions.remove(session),
      onError: (_) => _sessions.remove(session),
      cancelOnError: true,
    );
  }

  void _handleMessage(_ClientSession session, Object? raw) {
    if (raw is! String) return;

    final SyncMessage message;
    try {
      message = SyncMessage.decode(raw);
    } on SyncProtocolException catch (e) {
      if (e.isVersionMismatch) {
        unawaited(
          session.socket.close(
            WebSocketStatus.policyViolation,
            e.message,
          ),
        );
      }
      return;
    }

    switch (message) {
      case HelloMessage():
        session.deviceId = message.deviceId;
        _state.onHello(message);
        _broadcastSnapshot();
      case StatusMessage():
        session.deviceId ??= message.deviceId;
        _state.onStatus(message);
        _broadcastSnapshot();
      case PingMessage():
        if (session.deviceId != null) {
          _state.onHeartbeat(session.deviceId!);
        }
        _sendSafe(session, PongMessage(at: _clock().toUtc()).encode());
        _broadcastIfChanged();
      case RequestKeyboardMessage():
        _forwardRequestKeyboard(message);
      case SnapshotMessage():
      case PongMessage():
        // Client should not send host-only messages; ignore.
        break;
    }
  }

  void _forwardRequestKeyboard(RequestKeyboardMessage message) {
    final snapshot = _state.buildSnapshot();
    final targetIds = snapshot.holders.toSet();
    if (targetIds.isEmpty) return;

    // A device never asks itself (it may be a stale holder that just released).
    targetIds.remove(message.fromDeviceId);
    if (targetIds.isEmpty) return;

    final encoded = message.encode();
    for (final session in _sessions) {
      if (session.deviceId != null && targetIds.contains(session.deviceId)) {
        _sendSafe(session, encoded);
      }
    }
  }

  void _broadcastIfChanged() {
    final next = _state.buildSnapshot();
    if (_snapshotsEqual(_lastSnapshot, next)) return;
    _publishSnapshot(next);
  }

  void _broadcastSnapshot() {
    final next = _state.buildSnapshot();
    _publishSnapshot(next);
  }

  void _publishSnapshot(SnapshotMessage snapshot) {
    _lastSnapshot = snapshot;
    if (!_snapshotController.isClosed) {
      _snapshotController.add(snapshot);
    }
    final encoded = snapshot.encode();
    for (final session in _sessions.toList()) {
      _sendSafe(session, encoded);
    }
  }

  void _sendSafe(_ClientSession session, String payload) {
    try {
      if (session.socket.readyState == WebSocket.open) {
        session.socket.add(payload);
      }
    } catch (_) {}
  }

  static bool _snapshotsEqual(SnapshotMessage a, SnapshotMessage b) {
    if (a.derivedState != b.derivedState) return false;
    if (a.holder != b.holder) return false;
    if (a.holders.length != b.holders.length) return false;
    for (var i = 0; i < a.holders.length; i++) {
      if (a.holders[i] != b.holders[i]) return false;
    }
    if (a.devices.length != b.devices.length) return false;
    for (var i = 0; i < a.devices.length; i++) {
      if (a.devices[i] != b.devices[i]) return false;
    }
    return true;
  }

  /// Stops the server and closes all active client WebSockets.
  Future<void> stop() async {
    _stalenessTimer?.cancel();
    _stalenessTimer = null;

    final sessions = _sessions.toList();
    _sessions.clear();
    for (final session in sessions) {
      try {
        await session.socket.close(WebSocketStatus.goingAway, 'Host stopping');
      } catch (_) {}
    }

    final server = _server;
    _server = null;
    if (server != null) {
      await server.close(force: true);
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    await stop();
    await _snapshotController.close();
  }
}

class _ClientSession {
  _ClientSession(this.socket);

  final WebSocket socket;
  String? deviceId;
}
