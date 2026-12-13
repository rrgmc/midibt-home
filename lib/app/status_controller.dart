import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show ChangeNotifier, kIsWeb;

import '../connect/connection_manager.dart';
import '../core/app_settings.dart';
import '../core/connection_actions.dart';
import '../core/handover.dart';
import '../core/status_derivation.dart';
import '../core/status_model.dart';
import '../detect/ble_signals.dart';
import '../detect/midi_signals.dart';
import '../sync/protocol.dart';
import '../sync/sync_coordinator.dart';
import 'host_shell.dart';
import 'settings_store.dart';

/// Coordinates detectors, foreground scan timers, settings, LAN sync, and status derivation.
class StatusController extends ChangeNotifier {
  StatusController({
    required this.bleDetector,
    required this.midiDetector,
    required this.settingsStore,
    this.syncCoordinator,
    HostShell? hostShell,
    ConnectionManager? connectionManager,
    this.appVersion = '1.0.0',
    bool? ignoreAdapterOff,
    DateTime Function()? clock,
    this.enablePeriodicTimers = true,
  }) : _ignoreAdapterOff = ignoreAdapterOff ?? (!kIsWeb && Platform.isWindows),
       hostShell = hostShell ?? NoopHostShell(),
       connectionManager = connectionManager ?? const NoopConnectionManager(),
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
  final HostShell hostShell;

  /// Changes this device's link to the Uhost; used only from a user's tap
  /// ([runConnectionAction]), never from detection or a LAN message, except
  /// Release for a take request when the user turned on
  /// [AppSettings.releaseOnTake].
  final ConnectionManager connectionManager;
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
  StreamSubscription<RequestKeyboardMessage>? _requestSub;
  final _outcomeController =
      StreamController<OutgoingRequestOutcome>.broadcast();
  final _noticeController = StreamController<String>.broadcast();
  IncomingKeyboardRequest? _incomingRequest;
  OutgoingKeyboardRequest? _outgoingRequest;
  Timer? _scanTimer;
  Timer? _pollTimer;
  Timer? _tickTimer;
  bool _started = false;
  bool _disposed = false;
  bool _inForeground = true;
  ConnectionAction? _runningAction;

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

  /// A request from another device while this one holds the interface.
  IncomingKeyboardRequest? get incomingRequest => _incomingRequest;

  /// The request this device sent, while the holder has not released yet.
  OutgoingKeyboardRequest? get outgoingRequest => _outgoingRequest;

  /// One event per resolved [outgoingRequest] (free now, held here, expired).
  Stream<OutgoingRequestOutcome> get outgoingOutcomes =>
      _outcomeController.stream;

  /// One-off messages for this device's user (another device took the
  /// keyboard), shown as a snackbar.
  Stream<String> get notices => _noticeController.stream;

  bool get _localHolds =>
      _localStatus.kind == LocalStatusKind.heldByThisDeviceBle ||
      _localStatus.kind == LocalStatusKind.heldByThisDeviceBudPro;

  /// How this device holds the interface, for the release steps.
  DeviceLinkKind get localLink {
    switch (_localStatus.kind) {
      case LocalStatusKind.heldByThisDeviceBle:
        return DeviceLinkKind.ble;
      case LocalStatusKind.heldByThisDeviceBudPro:
        return DeviceLinkKind.budpro;
      default:
        return DeviceLinkKind.none;
    }
  }

  String get platformName => _platformName;

  /// The holder(s) other than this device in the latest host snapshot.
  List<DeviceSyncSnapshot> get remoteHolders {
    final snapshot = syncState.latestSnapshot;
    if (snapshot == null) return const [];
    final result = <DeviceSyncSnapshot>[];
    for (final id in snapshot.holders) {
      if (id == _settings.deviceId) continue;
      final device = snapshot.deviceById(id);
      if (device != null && !device.stale) result.add(device);
    }
    return result;
  }

  /// True when another known device holds the interface and the host can
  /// forward a request to it.
  bool get canRequestKeyboard =>
      syncState.isSharedAvailable && !_localHolds && remoteHolders.isNotEmpty;

  /// True when every remote holder releases by itself on a take request, so
  /// this device can take the keyboard without the holder's user.
  bool get canTakeKeyboard =>
      canRequestKeyboard && remoteHolders.every((d) => d.releaseOnTake);

  /// True when this device would release on a take request now: its user
  /// allowed it and Release is available (held here over Bluetooth).
  bool get _releasesOnTake =>
      _settings.releaseOnTake &&
      availableConnectionActions(
        support: connectionManager.support,
        localKind: _localStatus.kind,
        displayKind: _localStatus.kind,
        hasTarget: _uhostRemoteId != null,
      ).contains(ConnectionAction.release);

  /// True while a request was sent less than [kHandoverResendCooldown] ago.
  bool get requestCoolingDown {
    final sent = _outgoingRequest?.sentAt;
    return sent != null && _clock().difference(sent) < kHandoverResendCooldown;
  }

  /// Asks the holder (through the host) to release the interface.
  bool requestKeyboard() => _sendRequest(take: false);

  /// Has the holder release the interface without asking its user; only
  /// while [canTakeKeyboard].
  bool takeKeyboard() => canTakeKeyboard && _sendRequest(take: true);

  bool _sendRequest({required bool take}) {
    if (_disposed || !canRequestKeyboard || requestCoolingDown) return false;
    syncCoordinator?.sendRequestKeyboard(take: take);
    _outgoingRequest = OutgoingKeyboardRequest(
      sentAt: _clock(),
      holderNames: [for (final d in remoteHolders) d.name],
      take: take,
    );
    notifyListeners();
    return true;
  }

  void dismissIncomingRequest() {
    if (_incomingRequest == null) return;
    _incomingRequest = null;
    notifyListeners();
  }

  void cancelOutgoingRequest() {
    if (_outgoingRequest == null) return;
    _outgoingRequest = null;
    notifyListeners();
  }

  /// The connection action running now, if any (its button shows progress
  /// and the others are disabled).
  ConnectionAction? get runningConnectionAction => _runningAction;

  String? get _uhostRemoteId {
    final matched = _localStatus.matchedUhostRemoteId;
    if (matched != null && matched.isNotEmpty) return matched;
    final remembered = _settings.rememberedUhostRemoteId;
    if (remembered != null && remembered.isNotEmpty) return remembered;
    return null;
  }

  ConnectionTarget get _connectionTarget =>
      ConnectionTarget(remoteId: _uhostRemoteId, name: _settings.uhostNameMatch);

  /// The help text for the current status, naming the buttons shown.
  String get helpText => connectionHelpText(
    _status,
    connectionActions,
    platform: _platformName,
    releaseSupported: connectionManager.support.supports(
      ConnectionAction.release,
    ),
  );

  /// The connection buttons to show now, in display order.
  List<ConnectionAction> get connectionActions => availableConnectionActions(
    support: connectionManager.support,
    localKind: _localStatus.kind,
    displayKind: _status.kind,
    hasTarget: _uhostRemoteId != null,
  );

  /// Runs [action]. Call only from a user's tap on this device.
  ///
  /// Refuses an action that is not available in the current status (Connect
  /// while the Uhost is not free, for example), and a second action while one
  /// runs. Connect is cancelled after [kConnectTimeout].
  Future<ConnectionResult> runConnectionAction(ConnectionAction action) async {
    if (_disposed) return const ConnectionResult.failed('Closed.');
    if (_runningAction != null) {
      return const ConnectionResult.failed('Another action is running.');
    }
    if (!connectionActions.contains(action)) {
      return const ConnectionResult.failed('Not available right now.');
    }
    return _runAction(action);
  }

  Future<ConnectionResult> _runAction(ConnectionAction action) async {
    _runningAction = action;
    notifyListeners();
    final target = _connectionTarget;
    ConnectionResult result;
    try {
      result = await _runOnManager(action, target);
    } catch (e) {
      result = ConnectionResult.failed('$e');
    }
    if (_disposed) return result;

    _runningAction = null;
    await connectionManager.refresh();
    if (_disposed) return result;
    notifyListeners();
    if (action != ConnectionAction.openBluetoothSettings &&
        action != ConnectionAction.openMidiSetup) {
      unawaited(scanNow());
    }
    return result;
  }

  Future<ConnectionResult> _runOnManager(
    ConnectionAction action,
    ConnectionTarget target,
  ) {
    switch (action) {
      case ConnectionAction.connect:
        // The native side cancels at [kConnectTimeout] too; this catches a
        // platform that never answers.
        return connectionManager
            .connect(target, timeout: kConnectTimeout)
            .timeout(
              kConnectTimeout + const Duration(seconds: 5),
              onTimeout: () async {
                await connectionManager.cancelConnect();
                return const ConnectionResult.failed(
                  'The WIDI Uhost did not answer in time. Is it still free?',
                );
              },
            );
      case ConnectionAction.release:
        return connectionManager.release(target);
      case ConnectionAction.pair:
        return connectionManager.pair(target);
      case ConnectionAction.forget:
        return connectionManager.forget(target);
      case ConnectionAction.openBluetoothSettings:
        return connectionManager.openBluetoothSettings();
      case ConnectionAction.openMidiSetup:
        return connectionManager.openMidiSetup();
    }
  }

  void _onKeyboardRequest(RequestKeyboardMessage message) {
    if (_disposed) return;
    if (message.fromDeviceId == _settings.deviceId) return;
    if (!_localHolds) return;

    final fromName = _deviceName(message.fromDeviceId, message.fromDeviceName);
    if (message.take && _releasesOnTake && _runningAction == null) {
      unawaited(_releaseForTake(message.fromDeviceId, fromName));
      return;
    }
    _showIncomingRequest(message.fromDeviceId, fromName);
  }

  /// Releases the Uhost for a take request; this device's user allowed it
  /// with [AppSettings.releaseOnTake]. If Release fails, the request shows as
  /// an ordinary one, with the error.
  Future<void> _releaseForTake(String fromDeviceId, String fromName) async {
    final result = await _runAction(ConnectionAction.release);
    if (_disposed) return;
    if (result.ok) {
      const body = 'This device released the WIDI Uhost.';
      if (!_noticeController.isClosed) {
        _noticeController.add('$fromName took the keyboard. $body');
      }
      unawaited(
        hostShell
            .notify(title: '$fromName took the keyboard', body: body)
            .catchError((Object _) {}),
      );
      return;
    }
    _showIncomingRequest(
      fromDeviceId,
      fromName,
      failure: 'Release failed: ${result.message ?? 'unknown error'}',
    );
  }

  void _showIncomingRequest(
    String fromDeviceId,
    String fromName, {
    String? failure,
  }) {
    if (!_localHolds) return;
    _incomingRequest = IncomingKeyboardRequest(
      fromDeviceId: fromDeviceId,
      fromDeviceName: fromName,
      receivedAt: _clock(),
    );
    notifyListeners();

    final steps = holderReleaseSteps(
      link: localLink,
      platform: _platformName,
      canRelease: connectionActions.contains(ConnectionAction.release),
      canForget: connectionActions.contains(ConnectionAction.forget),
    );
    unawaited(
      hostShell
          .notify(
            title: '$fromName wants the keyboard',
            body: failure == null ? steps.first : '$failure ${steps.first}',
          )
          .catchError((Object _) {}),
    );
  }

  String _deviceName(String deviceId, String? fallback) {
    final device = syncState.latestSnapshot?.deviceById(deviceId);
    if (device != null) return device.name;
    if (fallback != null && fallback.isNotEmpty) return fallback;
    return deviceId;
  }

  /// Clears requests the latest status has answered.
  void _resolveRequests() {
    final now = _clock();

    final incoming = _incomingRequest;
    if (incoming != null &&
        (!_localHolds ||
            now.difference(incoming.receivedAt) > kHandoverRequestTimeout)) {
      _incomingRequest = null;
    }

    final outgoing = _outgoingRequest;
    if (outgoing == null) return;
    OutgoingRequestOutcome outcome = OutgoingRequestOutcome.pending;
    if (_localHolds) {
      outcome = OutgoingRequestOutcome.nowHeldHere;
    } else if (_status.kind == LocalStatusKind.free) {
      outcome = OutgoingRequestOutcome.nowFree;
    } else if (now.difference(outgoing.sentAt) > kHandoverRequestTimeout) {
      outcome = OutgoingRequestOutcome.expired;
    }
    if (outcome == OutgoingRequestOutcome.pending) return;
    _outgoingRequest = null;
    if (!_outcomeController.isClosed) _outcomeController.add(outcome);
  }

  Future<void> _applyShellSettings() async {
    if (!hostShell.supportsTray) return;
    try {
      await hostShell.configure(
        closeToTray: _settings.closeToTray,
        tooltip: 'MIDIBT Home — ${_status.title}',
      );
    } catch (_) {
      // The tray is a convenience; the app works without it.
    }
  }

  String? _lastTrayTooltip;

  void _updateTrayTooltip() {
    if (!hostShell.supportsTray || !_settings.closeToTray) return;
    final tooltip = 'MIDIBT Home — ${_status.title}';
    if (tooltip == _lastTrayTooltip) return;
    _lastTrayTooltip = tooltip;
    unawaited(_applyShellSettings());
  }

  String get _platformName {
    if (kIsWeb) return 'web';
    return Platform.operatingSystem;
  }

  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;

    _settings = await settingsStore.load();
    if (_disposed) return;

    await connectionManager.refresh();
    if (_disposed) return;

    syncCoordinator?.addListener(_onSyncChanged);
    _requestSub = syncCoordinator?.keyboardRequests.listen(_onKeyboardRequest);
    await _applyShellSettings();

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

    await midiDetector.setBudProNameMatch(_settings.budProNameMatch);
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
      unawaited(connectionManager.refresh().then((_) => _recompute()));
      unawaited(scanNow());
      _startForegroundTimers();
    } else {
      _stopForegroundTimers();
      unawaited(bleDetector.stopScan());
    }
  }

  Future<void> updateSettings(AppSettings next) async {
    final prevListen = _settings.listenToBudPro;
    final prevBudProMatch = _settings.budProNameMatch;
    _settings = next;
    await settingsStore.save(next);
    if (_disposed) return;

    if (prevBudProMatch != next.budProNameMatch) {
      await midiDetector.setBudProNameMatch(next.budProNameMatch);
    }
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
    await _applyShellSettings();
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
    _resolveRequests();
    _updateTrayTooltip();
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
      budProNameMatch: _settings.budProNameMatch,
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
      releaseOnTake: _releasesOnTake,
    );

    _status = _deriveDisplayNow();
    _resolveRequests();
    _updateTrayTooltip();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _stopForegroundTimers();
    syncCoordinator?.removeListener(_onSyncChanged);
    unawaited(_bleSub?.cancel());
    unawaited(_midiSub?.cancel());
    unawaited(_requestSub?.cancel());
    unawaited(_outcomeController.close());
    unawaited(_noticeController.close());
    unawaited(bleDetector.dispose());
    unawaited(midiDetector.dispose());
    if (_runningAction == ConnectionAction.connect) {
      unawaited(connectionManager.cancelConnect());
    }
    unawaited(connectionManager.dispose());
    syncCoordinator?.dispose();
    super.dispose();
  }
}
