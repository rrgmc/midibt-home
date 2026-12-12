import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show ChangeNotifier, kIsWeb;

import '../core/app_settings.dart';
import '../core/status_derivation.dart';
import '../core/status_model.dart';
import '../detect/ble_signals.dart';
import '../detect/midi_signals.dart';
import '../sync/protocol.dart';
import '../sync/sync_coordinator.dart';
import 'settings_store.dart';

/// Coordinates detectors, foreground scan timers, settings, LAN sync, and status derivation.
class StatusController extends ChangeNotifier {
  StatusController({
    required this.bleDetector,
    required this.midiDetector,
    required this.settingsStore,
    this.syncCoordinator,
    this.appVersion = '1.0.0',
    bool? ignoreAdapterOff,
    DateTime Function()? clock,
    this.enablePeriodicTimers = true,
  }) : _ignoreAdapterOff = ignoreAdapterOff ?? (!kIsWeb && Platform.isWindows),
       _clock = clock ?? DateTime.now {
    _ble = bleDetector.current;
    _midi = midiDetector.current;
    _localStatus = _deriveLocalNow();
    _status = _deriveDisplayNow();
  }

  final BleDetector bleDetector;
  final MidiDetector midiDetector;
  final SettingsStore settingsStore;
  final SyncCoordinator? syncCoordinator;
  final String appVersion;
  final bool _ignoreAdapterOff;
  final DateTime Function() _clock;
  final bool enablePeriodicTimers;

  AppSettings _settings = const AppSettings();
  late BleSnapshot _ble;
  late MidiSnapshot _midi;
  late DerivedStatus _localStatus;
  late DerivedStatus _status;

  StreamSubscription<BleSnapshot>? _bleSub;
  StreamSubscription<MidiSnapshot>? _midiSub;
  Timer? _scanTimer;
  Timer? _pollTimer;
  Timer? _tickTimer;
  bool _started = false;
  bool _disposed = false;
  bool _inForeground = true;

  AppSettings get settings => _settings;
  BleSnapshot get ble => _ble;
  MidiSnapshot get midi => _midi;
  DerivedStatus get localStatus => _localStatus;
  DerivedStatus get status => _status;
  bool get isScanning => _ble.isScanning;
  SyncCoordinatorState get syncState =>
      syncCoordinator?.state ?? const SyncCoordinatorState();
  List<DeviceSyncSnapshot> get syncDevices =>
      syncState.latestSnapshot?.devices ?? const [];

  String get _platformName {
    if (kIsWeb) return 'web';
    return Platform.operatingSystem;
  }

  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;

    _settings = await settingsStore.load();
    if (_disposed) return;

    syncCoordinator?.addListener(_onSyncChanged);

    _bleSub = bleDetector.snapshots.listen((snap) {
      final prevAdapter = _ble.adapterState;
      _ble = snap;
      _recompute();
      if (prevAdapter != 'on' && snap.adapterState == 'on' && _inForeground) {
        unawaited(scanNow());
      }
    });
    _midiSub = midiDetector.snapshots.listen((snap) {
      _midi = snap;
      _recompute();
    });

    await bleDetector.start();
    await midiDetector.start();
    if (_disposed) return;

    await midiDetector.setBudProListening(_settings.listenToBudPro);
    if (_disposed) return;

    if (syncCoordinator != null) {
      await syncCoordinator!.configure(
        settings: _settings,
        platform: _platformName,
        appVersion: appVersion,
      );
      if (_disposed) return;
    }

    _recompute();
    await scanNow();
    _startForegroundTimers();
  }

  Future<void> scanNow() async {
    if (_disposed) return;
    await Future.wait([
      bleDetector.refreshSystemDevices(),
      midiDetector.refreshDevices(),
    ]);
    if (_disposed) return;
    if (!_ble.isScanning) {
      unawaited(
        bleDetector.startPassiveScan(
          filterByMidiService: true,
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  void setForeground(bool inForeground) {
    if (_disposed || _inForeground == inForeground) return;
    _inForeground = inForeground;
    if (inForeground) {
      unawaited(scanNow());
      _startForegroundTimers();
    } else {
      _stopForegroundTimers();
      unawaited(bleDetector.stopScan());
    }
  }

  Future<void> updateSettings(AppSettings next) async {
    final prevListen = _settings.listenToBudPro;
    _settings = next;
    await settingsStore.save(next);
    if (_disposed) return;

    if (prevListen != next.listenToBudPro) {
      await midiDetector.setBudProListening(next.listenToBudPro);
    }
    if (syncCoordinator != null) {
      await syncCoordinator!.configure(
        settings: next,
        platform: _platformName,
        appVersion: appVersion,
      );
    }
    if (_disposed) return;
    _recompute();
  }

  Future<void> clearRememberedUhostId() async {
    await updateSettings(
      _settings.copyWith(clearRememberedUhostRemoteId: true),
    );
  }

  void _onSyncChanged() {
    if (_disposed) return;
    _status = _deriveDisplayNow();
    notifyListeners();
  }

  void _startForegroundTimers() {
    if (!enablePeriodicTimers || !_inForeground || _disposed) return;
    _stopForegroundTimers();

    _scanTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (!_inForeground || _disposed || _ble.isScanning) return;
      unawaited(
        bleDetector.startPassiveScan(
          filterByMidiService: true,
          duration: const Duration(seconds: 4),
        ),
      );
    });

    _pollTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (!_inForeground || _disposed) return;
      unawaited(bleDetector.refreshSystemDevices());
      unawaited(midiDetector.refreshDevices());
    });

    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_inForeground || _disposed) return;
      _recompute();
    });
  }

  void _stopForegroundTimers() {
    _scanTimer?.cancel();
    _scanTimer = null;
    _pollTimer?.cancel();
    _pollTimer = null;
    _tickTimer?.cancel();
    _tickTimer = null;
  }

  DerivedStatus _deriveLocalNow() {
    return deriveLocalStatus(
      ble: _ble,
      midi: _midi,
      now: _clock(),
      uhostNameMatch: _settings.uhostNameMatch,
      rememberedUhostRemoteId: _settings.rememberedUhostRemoteId,
      ignoreAdapterOff: _ignoreAdapterOff,
    );
  }

  DerivedStatus _deriveDisplayNow() {
    return deriveDisplayStatus(
      local: _localStatus,
      sharedSnapshot: syncCoordinator?.state.latestSnapshot,
      localDeviceId: _settings.deviceId,
    );
  }

  void _recompute() {
    if (_disposed) return;
    final nextLocal = _deriveLocalNow();
    _localStatus = nextLocal;

    final matchedId = nextLocal.matchedUhostRemoteId;
    if (matchedId != null &&
        matchedId.isNotEmpty &&
        matchedId != _settings.rememberedUhostRemoteId) {
      _settings = _settings.copyWith(rememberedUhostRemoteId: matchedId);
      unawaited(settingsStore.save(_settings));
    }

    syncCoordinator?.publishLocalStatus(
      deviceId: _settings.deviceId,
      local: nextLocal,
      ble: _ble,
    );

    _status = _deriveDisplayNow();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopForegroundTimers();
    syncCoordinator?.removeListener(_onSyncChanged);
    unawaited(_bleSub?.cancel());
    unawaited(_midiSub?.cancel());
    unawaited(bleDetector.dispose());
    unawaited(midiDetector.dispose());
    syncCoordinator?.dispose();
    super.dispose();
  }
}
