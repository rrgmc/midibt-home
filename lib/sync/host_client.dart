import 'dart:async';

import 'package:web_socket_channel/web_socket_channel.dart';

import 'protocol.dart';

/// Connection lifecycle state for [SyncHostClient].
enum SyncConnectionState {
  disconnected,
  connecting,
  connected,
}

/// Immutable snapshot of [SyncHostClient]'s connection and latest host state.
class SyncClientState {
  const SyncClientState({
    this.connectionState = SyncConnectionState.disconnected,
    this.targetUri,
    this.latestSnapshot,
    this.lastError,
  });

  final SyncConnectionState connectionState;
  final Uri? targetUri;
  final SnapshotMessage? latestSnapshot;
  final String? lastError;

  bool get isConnected => connectionState == SyncConnectionState.connected;

  SyncClientState copyWith({
    SyncConnectionState? connectionState,
    Uri? targetUri,
    bool clearTargetUri = false,
    SnapshotMessage? latestSnapshot,
    bool clearLatestSnapshot = false,
    String? lastError,
    bool clearLastError = false,
  }) {
    return SyncClientState(
      connectionState: connectionState ?? this.connectionState,
      targetUri: clearTargetUri ? null : (targetUri ?? this.targetUri),
      latestSnapshot: clearLatestSnapshot
          ? null
          : (latestSnapshot ?? this.latestSnapshot),
      lastError: clearLastError ? null : (lastError ?? this.lastError),
    );
  }
}

/// Auto-reconnecting WebSocket client for the LAN sync host.
///
/// Sends `hello` on connect, pushes `status` on change and with each heartbeat
/// `ping`, and automatically reconnects with bounded backoff if the host
/// restarts or drops the connection.
class SyncHostClient {
  SyncHostClient({
    DateTime Function()? clock,
    this.heartbeatInterval = kSyncHeartbeatInterval,
    this.initialReconnectDelay = const Duration(seconds: 1),
    this.maxReconnectDelay = const Duration(seconds: 5),
    this.pongTimeout = kSyncStaleTimeout,
    WebSocketChannel Function(Uri uri)? channelFactory,
  }) : _clock = clock ?? DateTime.now,
       _channelFactory = channelFactory ?? WebSocketChannel.connect;

  final DateTime Function() _clock;
  final Duration heartbeatInterval;
  final Duration initialReconnectDelay;
  final Duration maxReconnectDelay;
  final Duration pongTimeout;
  final WebSocketChannel Function(Uri uri) _channelFactory;

  final _stateController = StreamController<SyncClientState>.broadcast();
  final _requestController =
      StreamController<RequestKeyboardMessage>.broadcast();

  SyncClientState _state = const SyncClientState();
  Uri? _targetUri;
  HelloMessage? _identity;
  StatusMessage? _latestLocalStatus;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _socketSub;
  Timer? _heartbeatTimer;
  Timer? _reconnectTimer;
  DateTime? _lastIncomingAt;
  int _reconnectAttempt = 0;
  int _generation = 0;
  bool _disposed = false;

  SyncClientState get current => _state;
  Stream<SyncClientState> get states => _stateController.stream;
  Stream<RequestKeyboardMessage> get keyboardRequests =>
      _requestController.stream;

  /// Updates the local device's identity sent in `hello`.
  void updateIdentity(HelloMessage identity) {
    final changed =
        _identity?.deviceId != identity.deviceId ||
        _identity?.name != identity.name ||
        _identity?.platform != identity.platform ||
        _identity?.appVersion != identity.appVersion;
    _identity = identity;
    if (changed && _state.isConnected) {
      _send(identity);
    }
  }

  /// Updates the local device's status and sends it immediately if connected.
  void updateLocalStatus(StatusMessage status) {
    _latestLocalStatus = status;
    if (_state.isConnected) {
      _send(status);
    }
  }

  /// Sends a `request_keyboard` message to the host (for forwarding to holder).
  /// With [take], a holder that allows it releases the Uhost by itself.
  void sendRequestKeyboard({bool take = false}) {
    final id = _identity;
    if (id == null || !_state.isConnected) return;
    _send(
      RequestKeyboardMessage(
        fromDeviceId: id.deviceId,
        fromDeviceName: id.name,
        at: _clock().toUtc(),
        take: take,
      ),
    );
  }

  /// Connects to [uri], or disconnects if [uri] is null.
  Future<void> setTarget(Uri? uri) async {
    if (_disposed) return;
    if (_targetUri == uri &&
        (uri == null || _state.connectionState != SyncConnectionState.disconnected)) {
      return;
    }

    _targetUri = uri;
    _reconnectAttempt = 0;
    _cancelReconnect();
    await _closeSocket();

    if (uri == null) {
      _emit(
        _state.copyWith(
          connectionState: SyncConnectionState.disconnected,
          clearTargetUri: true,
          clearLatestSnapshot: true,
          clearLastError: true,
        ),
      );
      return;
    }

    _emit(
      _state.copyWith(
        connectionState: SyncConnectionState.connecting,
        targetUri: uri,
        clearLastError: true,
      ),
    );
    unawaited(_connect());
  }

  Future<void> _connect() async {
    if (_disposed || _targetUri == null) return;
    final uri = _targetUri!;
    final gen = ++_generation;

    _emit(
      _state.copyWith(
        connectionState: SyncConnectionState.connecting,
        targetUri: uri,
      ),
    );

    WebSocketChannel channel;
    try {
      channel = _channelFactory(uri);
      await channel.ready;
    } catch (e) {
      if (_disposed || gen != _generation) return;
      _handleDisconnect(gen, 'Host unreachable: $e');
      return;
    }

    if (_disposed || gen != _generation) {
      unawaited(channel.sink.close());
      return;
    }

    _channel = channel;
    _reconnectAttempt = 0;
    _lastIncomingAt = _clock().toUtc();

    _socketSub = channel.stream.listen(
      (data) => _handleIncoming(gen, data),
      onDone: () => _handleDisconnect(gen, 'Connection closed'),
      onError: (Object err) => _handleDisconnect(gen, 'Connection error: $err'),
      cancelOnError: true,
    );

    _emit(
      _state.copyWith(
        connectionState: SyncConnectionState.connected,
        targetUri: uri,
        clearLastError: true,
      ),
    );

    if (_identity != null) {
      _send(_identity!);
    }
    if (_latestLocalStatus != null) {
      _send(_latestLocalStatus!);
    }

    _startHeartbeat(gen);
  }

  void _handleIncoming(int gen, Object? raw) {
    if (_disposed || gen != _generation || raw is! String) return;
    _lastIncomingAt = _clock().toUtc();

    final SyncMessage message;
    try {
      message = SyncMessage.decode(raw);
    } on SyncProtocolException catch (e) {
      _emit(_state.copyWith(lastError: e.message));
      return;
    }

    switch (message) {
      case SnapshotMessage():
        _emit(_state.copyWith(latestSnapshot: message, clearLastError: true));
      case RequestKeyboardMessage():
        if (!_requestController.isClosed) {
          _requestController.add(message);
        }
      case PongMessage():
        // Liveness already recorded via _lastIncomingAt.
        break;
      case HelloMessage():
      case StatusMessage():
      case PingMessage():
        break;
    }
  }

  void _startHeartbeat(int gen) {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(heartbeatInterval, (_) {
      if (_disposed || gen != _generation || !_state.isConnected) return;

      final now = _clock().toUtc();
      final lastIn = _lastIncomingAt;
      if (lastIn != null && now.difference(lastIn) > pongTimeout) {
        _handleDisconnect(gen, 'Host heartbeat timed out');
        return;
      }

      _send(PingMessage(at: now));
      final latest = _latestLocalStatus;
      if (latest != null) {
        _send(
          StatusMessage(
            deviceId: latest.deviceId,
            link: latest.link,
            budproActive: latest.budproActive,
            uhostAdvertSeenAt: latest.uhostAdvertSeenAt,
            btState: latest.btState,
            at: now,
            releaseOnTake: latest.releaseOnTake,
          ),
        );
      }
    });
  }

  void _handleDisconnect(int gen, String reason) {
    if (_disposed || gen != _generation) return;
    _generation++;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    unawaited(_closeSocket());

    _emit(
      _state.copyWith(
        connectionState: SyncConnectionState.disconnected,
        clearLatestSnapshot: true,
        lastError: reason,
      ),
    );

    if (_targetUri != null) {
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    _cancelReconnect();
    final multiplier = 1 << _reconnectAttempt.clamp(0, 4);
    final delayMs = (initialReconnectDelay.inMilliseconds * multiplier).clamp(
      initialReconnectDelay.inMilliseconds,
      maxReconnectDelay.inMilliseconds,
    );
    _reconnectAttempt++;

    _reconnectTimer = Timer(Duration(milliseconds: delayMs), () {
      if (_disposed || _targetUri == null) return;
      unawaited(_connect());
    });
  }

  void _cancelReconnect() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  void _send(SyncMessage message) {
    final channel = _channel;
    if (channel == null) return;
    try {
      channel.sink.add(message.encode());
    } catch (_) {}
  }

  Future<void> _closeSocket() async {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    await _socketSub?.cancel();
    _socketSub = null;
    final channel = _channel;
    _channel = null;
    if (channel != null) {
      try {
        await channel.sink.close();
      } catch (_) {}
    }
  }

  void _emit(SyncClientState next) {
    _state = next;
    if (!_stateController.isClosed) {
      _stateController.add(next);
    }
  }

  Future<void> dispose() async {
    _disposed = true;
    _generation++;
    _targetUri = null;
    _cancelReconnect();
    await _closeSocket();
    await _stateController.close();
    await _requestController.close();
  }
}
