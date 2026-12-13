import 'dart:async';

import 'ble_signals.dart';
import 'midi_signals.dart';

/// Predefined hardware scenarios for `--fake` mode and widget tests.
enum FakeScenario {
  uhostConnectedHere('Uhost (Bluetooth)'),
  budProActive('Bud Pro (active)'),
  budProNotLinked('Bud Pro (not linked)'),
  uhostFree('Free (advertising)'),
  takenOrOff('Taken / off'),
  bluetoothOff('Bluetooth off');

  const FakeScenario(this.label);
  final String label;
}

/// Scriptable passive BLE detector for `--fake` mode and tests.
class FakeBleDetector implements BleDetector {
  FakeBleDetector({
    BleSnapshot initial = const BleSnapshot(adapterState: 'on'),
    DateTime Function()? clock,
  }) : _current = initial,
       _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final StreamController<BleSnapshot> _controller =
      StreamController<BleSnapshot>.broadcast();
  BleSnapshot _current;
  bool _advertiseUhostOnScan = false;
  bool _advertiseBudProOnScan = false;

  @override
  BleSnapshot get current => _current;

  @override
  Stream<BleSnapshot> get snapshots => _controller.stream;

  void emitSnapshot(BleSnapshot next) {
    _current = next;
    if (!_controller.isClosed) {
      _controller.add(next);
    }
  }

  void configureScanAdverts({
    required bool advertiseUhost,
    required bool advertiseBudPro,
  }) {
    _advertiseUhostOnScan = advertiseUhost;
    _advertiseBudProOnScan = advertiseBudPro;
  }

  @override
  Future<void> start() async {
    await refreshSystemDevices();
  }

  @override
  Future<void> refreshSystemDevices() async {
    emitSnapshot(_current.copyWith(systemDevicesCheckedAt: _clock()));
  }

  @override
  Future<void> startPassiveScan({
    bool filterByMidiService = true,
    Duration duration = const Duration(seconds: 4),
  }) async {
    final now = _clock();
    final adverts = <BleAdvert>[
      if (_advertiseUhostOnScan)
        BleAdvert(
          remoteId: 'FA:KE:00:00:00:01',
          advName: kDefaultUhostName,
          platformName: kDefaultUhostName,
          rssi: -52,
          serviceUuids: const [kBleMidiServiceUuid],
          lastSeen: now,
        ),
      if (_advertiseBudProOnScan)
        BleAdvert(
          remoteId: 'FA:KE:00:00:00:02',
          advName: 'WIDI Bud Pro',
          platformName: 'WIDI Bud Pro',
          rssi: -46,
          serviceUuids: const [kBleMidiServiceUuid],
          lastSeen: now,
        ),
    ];
    emitSnapshot(
      _current.copyWith(
        isScanning: false,
        adverts: adverts,
        clearScanError: true,
      ),
    );
  }

  @override
  Future<void> stopScan() async {
    emitSnapshot(_current.copyWith(isScanning: false));
  }

  @override
  void clearAdverts() {
    emitSnapshot(_current.copyWith(adverts: const [], clearScanError: true));
  }

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

/// Scriptable USB/native MIDI detector for `--fake` mode and tests.
class FakeMidiDetector implements MidiDetector {
  FakeMidiDetector({
    MidiSnapshot initial = const MidiSnapshot(),
    DateTime Function()? clock,
  }) : _current = initial,
       _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final StreamController<MidiSnapshot> _controller =
      StreamController<MidiSnapshot>.broadcast();
  MidiSnapshot _current;

  @override
  MidiSnapshot get current => _current;

  @override
  Stream<MidiSnapshot> get snapshots => _controller.stream;

  void emitSnapshot(MidiSnapshot next) {
    _current = next;
    if (!_controller.isClosed) {
      _controller.add(next);
    }
  }

  void pushActiveSensing() {
    final now = _clock();
    final event = IncomingMidiEvent(
      deviceName: 'WIDI Bud Pro',
      summary: 'SenseMessage',
      receivedAt: now,
    );
    final updated = [event, ..._current.recentEvents];
    if (updated.length > 25) {
      updated.removeRange(25, updated.length);
    }
    emitSnapshot(
      _current.copyWith(
        totalMessagesReceived: _current.totalMessagesReceived + 1,
        lastMessageAt: now,
        recentEvents: updated,
      ),
    );
  }

  @override
  Future<void> start() async {
    await refreshDevices();
  }

  @override
  Future<void> refreshDevices() async {
    emitSnapshot(_current.copyWith(checkedAt: _clock()));
  }

  @override
  Future<void> setBudProListening(bool enabled) async {
    emitSnapshot(_current.copyWith(listeningToBudPro: enabled));
  }

  @override
  Future<void> setBudProNameMatch(String pattern) async {
    emitSnapshot(_current.copyWith(budProNameMatch: pattern));
  }

  @override
  void clearEvents() {
    emitSnapshot(
      _current.copyWith(totalMessagesReceived: 0, recentEvents: const []),
    );
  }

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

/// Coordinates a paired [FakeBleDetector] and [FakeMidiDetector] for `--fake`.
class FakeHardwareRig {
  FakeHardwareRig({
    FakeScenario initialScenario = FakeScenario.uhostFree,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now,
       _scenario = initialScenario {
    ble = FakeBleDetector(clock: _clock);
    midi = FakeMidiDetector(clock: _clock);
    applyScenario(initialScenario);
  }

  static const _fakeBudProDevice = MidiDeviceInfo(
    id: 'fake-usb-budpro',
    name: 'WIDI Bud Pro',
    type: 'native',
    connected: false,
    inputPortCount: 1,
    outputPortCount: 1,
  );

  static const _fakeUhostSystemDevice = BleSystemDevice(
    remoteId: 'FA:KE:00:00:00:01',
    name: kDefaultUhostName,
    platformName: kDefaultUhostName,
  );

  final DateTime Function() _clock;
  late final FakeBleDetector ble;
  late final FakeMidiDetector midi;
  FakeScenario _scenario;
  Timer? _activeSensingTimer;

  FakeScenario get scenario => _scenario;

  void applyScenario(FakeScenario scenario) {
    _scenario = scenario;
    _activeSensingTimer?.cancel();
    _activeSensingTimer = null;

    final now = _clock();
    switch (scenario) {
      case FakeScenario.uhostConnectedHere:
        ble.configureScanAdverts(advertiseUhost: false, advertiseBudPro: false);
        ble.emitSnapshot(
          BleSnapshot(
            adapterState: 'on',
            systemMidiDevices: const [_fakeUhostSystemDevice],
            systemDevicesCheckedAt: now,
          ),
        );
        midi.emitSnapshot(
          MidiSnapshot(
            checkedAt: now,
            listeningToBudPro: midi.current.listeningToBudPro,
          ),
        );
      case FakeScenario.budProActive:
        ble.configureScanAdverts(advertiseUhost: false, advertiseBudPro: false);
        ble.emitSnapshot(
          BleSnapshot(
            adapterState: 'on',
            systemDevicesCheckedAt: now,
          ),
        );
        midi.emitSnapshot(
          MidiSnapshot(
            devices: const [_fakeBudProDevice],
            checkedAt: now,
            listeningToBudPro: true,
            totalMessagesReceived: 1,
            lastMessageAt: now,
            recentEvents: [
              IncomingMidiEvent(
                deviceName: 'WIDI Bud Pro',
                summary: 'SenseMessage',
                receivedAt: now,
              ),
            ],
          ),
        );
        _activeSensingTimer = Timer.periodic(
          const Duration(seconds: 2),
          (_) => midi.pushActiveSensing(),
        );
      case FakeScenario.budProNotLinked:
        ble.configureScanAdverts(advertiseUhost: false, advertiseBudPro: true);
        ble.emitSnapshot(
          BleSnapshot(
            adapterState: 'on',
            adverts: [
              BleAdvert(
                remoteId: 'FA:KE:00:00:00:02',
                advName: 'WIDI Bud Pro',
                platformName: 'WIDI Bud Pro',
                rssi: -46,
                serviceUuids: const [kBleMidiServiceUuid],
                lastSeen: now,
              ),
            ],
            systemDevicesCheckedAt: now,
          ),
        );
        midi.emitSnapshot(
          MidiSnapshot(
            devices: const [_fakeBudProDevice],
            checkedAt: now,
            listeningToBudPro: midi.current.listeningToBudPro,
          ),
        );
      case FakeScenario.uhostFree:
        ble.configureScanAdverts(advertiseUhost: true, advertiseBudPro: false);
        ble.emitSnapshot(
          BleSnapshot(
            adapterState: 'on',
            adverts: [
              BleAdvert(
                remoteId: 'FA:KE:00:00:00:01',
                advName: kDefaultUhostName,
                platformName: kDefaultUhostName,
                rssi: -52,
                serviceUuids: const [kBleMidiServiceUuid],
                lastSeen: now,
              ),
            ],
            systemDevicesCheckedAt: now,
          ),
        );
        midi.emitSnapshot(
          MidiSnapshot(
            checkedAt: now,
            listeningToBudPro: midi.current.listeningToBudPro,
          ),
        );
      case FakeScenario.takenOrOff:
        ble.configureScanAdverts(advertiseUhost: false, advertiseBudPro: false);
        ble.emitSnapshot(
          BleSnapshot(
            adapterState: 'on',
            systemDevicesCheckedAt: now,
          ),
        );
        midi.emitSnapshot(
          MidiSnapshot(
            checkedAt: now,
            listeningToBudPro: midi.current.listeningToBudPro,
          ),
        );
      case FakeScenario.bluetoothOff:
        ble.configureScanAdverts(advertiseUhost: false, advertiseBudPro: false);
        ble.emitSnapshot(
          BleSnapshot(
            adapterState: 'off',
            systemDevicesCheckedAt: now,
          ),
        );
        midi.emitSnapshot(
          MidiSnapshot(
            checkedAt: now,
            listeningToBudPro: midi.current.listeningToBudPro,
          ),
        );
    }
  }

  void dispose() {
    _activeSensingTimer?.cancel();
    _activeSensingTimer = null;
  }
}
