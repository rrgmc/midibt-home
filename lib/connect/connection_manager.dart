import 'package:flutter/services.dart';

import '../core/connection_actions.dart';

/// The Uhost a connection action is about.
class ConnectionTarget {
  const ConnectionTarget({this.remoteId, required this.name});

  /// Remote ID as the detectors report it (MAC address on Android and
  /// Windows, `CBPeripheral` identifier on Apple), or null when unknown.
  final String? remoteId;

  /// Advertised name, for OS pickers and messages.
  final String name;
}

/// What a connection action did.
class ConnectionResult {
  const ConnectionResult.ok([this.message]) : ok = true;
  const ConnectionResult.failed(this.message) : ok = false;

  final bool ok;

  /// Shown to the user; for a success, only when there is something to say.
  final String? message;
}

/// Changes this device's Bluetooth link to the Uhost.
///
/// Kept apart from `lib/detect/` so detectors stay passive. Every method runs
/// only from a user's tap on this device: never on startup, in the background
/// or from a LAN message. The one exception: [release] for a take request,
/// when this device's user turned on `AppSettings.releaseOnTake`.
abstract class ConnectionManager {
  /// What the OS allows now. Call [refresh] to update it.
  ConnectionSupport get support;

  /// Asks the platform again what it allows (after an action, on resume).
  Future<void> refresh();

  /// Opens this device's link to a free Uhost. Implementations cancel the
  /// attempt after [timeout].
  Future<ConnectionResult> connect(
    ConnectionTarget target, {
    Duration timeout = kConnectTimeout,
  });

  /// Cancels a pending [connect].
  Future<void> cancelConnect();

  Future<ConnectionResult> release(ConnectionTarget target);
  Future<ConnectionResult> pair(ConnectionTarget target);
  Future<ConnectionResult> forget(ConnectionTarget target);
  Future<ConnectionResult> openBluetoothSettings();
  Future<ConnectionResult> openMidiSetup();

  Future<void> dispose();
}

/// A platform with no connection actions: the manual steps stay the only way.
class NoopConnectionManager implements ConnectionManager {
  const NoopConnectionManager();

  static const _unsupported = ConnectionResult.failed(
    'Not available on this device.',
  );

  @override
  ConnectionSupport get support => ConnectionSupport.none;

  @override
  Future<void> refresh() async {}

  @override
  Future<ConnectionResult> connect(
    ConnectionTarget target, {
    Duration timeout = kConnectTimeout,
  }) async => _unsupported;

  @override
  Future<void> cancelConnect() async {}

  @override
  Future<ConnectionResult> release(ConnectionTarget target) async =>
      _unsupported;

  @override
  Future<ConnectionResult> pair(ConnectionTarget target) async => _unsupported;

  @override
  Future<ConnectionResult> forget(ConnectionTarget target) async =>
      _unsupported;

  @override
  Future<ConnectionResult> openBluetoothSettings() async => _unsupported;

  @override
  Future<ConnectionResult> openMidiSetup() async => _unsupported;

  @override
  Future<void> dispose() async {}
}

/// [ConnectionManager] backed by the native runner of each platform, on the
/// method channel [kConnectionChannel].
///
/// The native side answers `getCapabilities` with `{actions: [...],
/// needTarget: [...]}` (names of [ConnectionAction]) and every action with
/// `{ok: bool, message: String?}`. Android, Windows, iOS and macOS each
/// implement only what their OS allows; see `docs/plan.md`, "Managing the
/// connection".
class MethodChannelConnectionManager implements ConnectionManager {
  MethodChannelConnectionManager({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(kConnectionChannel);

  static const String kConnectionChannel = 'midibt_home/connection';

  final MethodChannel _channel;
  ConnectionSupport _support = ConnectionSupport.none;

  @override
  ConnectionSupport get support => _support;

  @override
  Future<void> refresh() async {
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>(
        'getCapabilities',
      );
      _support = ConnectionSupport(
        actions: _parseActions(raw?['actions']),
        needTarget: _parseActions(raw?['needTarget']),
      );
    } on MissingPluginException {
      _support = ConnectionSupport.none;
    } on PlatformException {
      _support = ConnectionSupport.none;
    }
  }

  static Set<ConnectionAction> _parseActions(Object? raw) {
    if (raw is! List) return const {};
    final byName = {for (final a in ConnectionAction.values) a.name: a};
    return {
      for (final name in raw)
        if (byName[name] != null) byName[name]!,
    };
  }

  Future<ConnectionResult> _invoke(
    String method, [
    Map<String, Object?>? args,
  ]) async {
    try {
      final raw = await _channel.invokeMapMethod<String, Object?>(
        method,
        args,
      );
      final message = raw?['message'] as String?;
      if (raw?['ok'] == true) return ConnectionResult.ok(message);
      return ConnectionResult.failed(message ?? 'It did not work.');
    } on MissingPluginException {
      return const ConnectionResult.failed('Not available on this device.');
    } on PlatformException catch (e) {
      return ConnectionResult.failed(e.message ?? e.code);
    }
  }

  Map<String, Object?> _targetArgs(ConnectionTarget target) => {
    'remoteId': target.remoteId,
    'name': target.name,
  };

  @override
  Future<ConnectionResult> connect(
    ConnectionTarget target, {
    Duration timeout = kConnectTimeout,
  }) {
    return _invoke('connect', {
      ..._targetArgs(target),
      'timeoutMs': timeout.inMilliseconds,
    });
  }

  @override
  Future<void> cancelConnect() async {
    await _invoke('cancelConnect');
  }

  @override
  Future<ConnectionResult> release(ConnectionTarget target) =>
      _invoke('release', _targetArgs(target));

  @override
  Future<ConnectionResult> pair(ConnectionTarget target) =>
      _invoke('pair', _targetArgs(target));

  @override
  Future<ConnectionResult> forget(ConnectionTarget target) =>
      _invoke('forget', _targetArgs(target));

  @override
  Future<ConnectionResult> openBluetoothSettings() =>
      _invoke('openBluetoothSettings');

  @override
  Future<ConnectionResult> openMidiSetup() => _invoke('openMidiSetup');

  @override
  Future<void> dispose() async {}
}
