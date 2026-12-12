import 'dart:async';

import '../core/connection_actions.dart';
import '../detect/fake_detectors.dart';
import 'connection_manager.dart';

/// [ConnectionManager] for `--fake` and tests: drives a [FakeHardwareRig], so
/// Connect turns the scenario into "connected here" and Release into "free".
class FakeConnectionManager implements ConnectionManager {
  FakeConnectionManager({
    this.rig,
    this.delay = const Duration(milliseconds: 800),
    ConnectionSupport? support,
  }) : _support =
           support ??
           const ConnectionSupport(
             actions: {
               ConnectionAction.connect,
               ConnectionAction.release,
               ConnectionAction.pair,
               ConnectionAction.forget,
               ConnectionAction.openBluetoothSettings,
             },
             needTarget: {
               ConnectionAction.connect,
               ConnectionAction.pair,
               ConnectionAction.forget,
             },
           );

  final FakeHardwareRig? rig;
  final Duration delay;
  ConnectionSupport _support;

  /// Every call, in order, for tests (`connect`, `release`, ...).
  final List<String> calls = [];

  /// When true, [connect] never completes on its own (to test the timeout).
  bool hangOnConnect = false;
  Completer<ConnectionResult>? _pendingConnect;

  set support(ConnectionSupport next) => _support = next;

  @override
  ConnectionSupport get support => _support;

  @override
  Future<void> refresh() async {}

  @override
  Future<ConnectionResult> connect(
    ConnectionTarget target, {
    Duration timeout = kConnectTimeout,
  }) async {
    calls.add('connect');
    if (hangOnConnect) {
      final pending = Completer<ConnectionResult>();
      _pendingConnect = pending;
      return pending.future;
    }
    await Future<void>.delayed(delay);
    rig?.applyScenario(FakeScenario.uhostConnectedHere);
    return const ConnectionResult.ok();
  }

  @override
  Future<void> cancelConnect() async {
    calls.add('cancelConnect');
    final pending = _pendingConnect;
    _pendingConnect = null;
    if (pending != null && !pending.isCompleted) {
      pending.complete(const ConnectionResult.failed('Cancelled.'));
    }
  }

  @override
  Future<ConnectionResult> release(ConnectionTarget target) async {
    calls.add('release');
    await Future<void>.delayed(delay);
    rig?.applyScenario(FakeScenario.uhostFree);
    return const ConnectionResult.ok();
  }

  @override
  Future<ConnectionResult> pair(ConnectionTarget target) async {
    calls.add('pair');
    return const ConnectionResult.ok('Paired (fake).');
  }

  @override
  Future<ConnectionResult> forget(ConnectionTarget target) async {
    calls.add('forget');
    await Future<void>.delayed(delay);
    rig?.applyScenario(FakeScenario.uhostFree);
    return const ConnectionResult.ok('Forgotten (fake).');
  }

  @override
  Future<ConnectionResult> openBluetoothSettings() async {
    calls.add('openBluetoothSettings');
    return const ConnectionResult.ok('Would open Bluetooth settings (fake).');
  }

  @override
  Future<ConnectionResult> openMidiSetup() async {
    calls.add('openMidiSetup');
    return const ConnectionResult.ok('Would open MIDI setup (fake).');
  }

  @override
  Future<void> dispose() async {}
}
