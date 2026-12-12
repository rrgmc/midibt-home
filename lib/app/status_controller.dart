import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show ChangeNotifier, kIsWeb;

import '../core/app_settings.dart';
import '../core/status_derivation.dart';
import '../core/status_model.dart';
import '../detect/ble_signals.dart';
import '../detect/midi_signals.dart';
import 'settings_store.dart';

/// Coordinates detectors, foreground scan timers, settings, and status derivation.
class StatusController extends ChangeNotifier {
  StatusController({
    required this.bleDetector,
    required this.midiDetector,
    required this.settingsStore,
    bool? ignoreAdapterOff,
    DateTime Function()? clock,
    this.enablePeriodicTimers = true,
  }) : _ignoreAdapterOff = ignoreAdapterOff ?? (!kIsWeb && Platform.isWindows),
       _clock = clock ?? DateTime.now {
    _ble = bleDetector.current;
    _midi = midiDetector.current;
    _status = _deriveNow();
  }

  final BleDetector bleDetector;
  final MidiDetector midiDetector;
  final SettingsStore settingsStore;
  final bool _ignoreAdapterOff;
  final DateTime Function() _clock;
  final bool enablePeriodicTimers;

  AppSettings _settings = const AppSettings();
  late BleSnapshot _ble;
  late MidiSnapshot _midi;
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
  DerivedStatus get status => _status;
  bool get isScanning => _ble.isScanning;

  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;

    _settings = await settingsStore.load();
    if (_disposed) return;

    _bleSub = bleDetector.snapshots.listen((snap) {
      _ble = snap;
      _recompute();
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
    _recompute();
  }

  Future<void> clearRememberedUhostId() async {
    await updateSettings(
      _settings.copyWith(clearRememberedUhostRemoteId: true),
    );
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

  DerivedStatus _deriveNow() {
    return deriveLocalStatus(
      ble: _ble,
      midi: _midi,
      now: _clock(),
      uhostNameMatch: _settings.uhostNameMatch,
      rememberedUhostRemoteId: _settings.rememberedUhostRemoteId,
      ignoreAdapterOff: _ignoreAdapterOff,
    );
  }

  void _recompute() {
    if (_disposed) return;
    final next = _deriveNow();
    _status = next;

    final matchedId = next.matchedUhostRemoteId;
    if (matchedId != null &&
        matchedId.isNotEmpty &&
        matchedId != _settings.rememberedUhostRemoteId) {
      _settings = _settings.copyWith(rememberedUhostRemoteId: matchedId);
      unawaited(settingsStore.save(_settings));
    }

    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopForegroundTimers();
    unawaited(_bleSub?.cancel());
    unawaited(_midiSub?.cancel());
    unawaited(bleDetector.dispose());
    unawaited(midiDetector.dispose());
    super.dispose();
  }
}
