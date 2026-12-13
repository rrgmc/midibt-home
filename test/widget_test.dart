import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midibt_home/app/spike_screen.dart';
import 'package:midibt_home/detect/ble_signals.dart';
import 'package:midibt_home/detect/midi_signals.dart';

class _FakeBleDetector implements BleDetector {
  _FakeBleDetector(this._current);

  BleSnapshot _current;
  final _controller = StreamController<BleSnapshot>.broadcast();

  @override
  BleSnapshot get current => _current;

  @override
  Stream<BleSnapshot> get snapshots => _controller.stream;

  @override
  Future<void> start() async {}

  @override
  Future<void> refreshSystemDevices() async {}

  @override
  Future<void> startPassiveScan({
    bool filterByMidiService = true,
    Duration duration = const Duration(seconds: 4),
  }) async {}

  @override
  Future<void> stopScan() async {}

  @override
  void clearAdverts() {
    _current = _current.copyWith(adverts: const []);
    _controller.add(_current);
  }

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

class _FakeMidiDetector implements MidiDetector {
  _FakeMidiDetector(this._current);

  MidiSnapshot _current;
  final _controller = StreamController<MidiSnapshot>.broadcast();

  @override
  MidiSnapshot get current => _current;

  @override
  Stream<MidiSnapshot> get snapshots => _controller.stream;

  @override
  Future<void> start() async {}

  @override
  Future<void> refreshDevices() async {}

  @override
  Future<void> setBudProListening(bool enabled) async {
    _current = _current.copyWith(listeningToBudPro: enabled);
    _controller.add(_current);
  }

  @override
  Future<void> setBudProNameMatch(String pattern) async {
    _current = _current.copyWith(budProNameMatch: pattern);
    _controller.add(_current);
  }

  @override
  void clearEvents() {
    _current = _current.copyWith(totalMessagesReceived: 0, recentEvents: const []);
    _controller.add(_current);
  }

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

void main() {
  testWidgets('SpikeScreen renders BLE and MIDI signals', (tester) async {
    final now = DateTime(2026, 12, 12, 10, 0, 0);
    final ble = _FakeBleDetector(
      BleSnapshot(
        adapterState: 'on',
        systemMidiDevices: const [
          BleSystemDevice(
            remoteId: 'AA:BB:CC:DD:EE:FF',
            name: 'WIDI Uhost',
            platformName: 'WIDI Uhost',
          ),
        ],
        adverts: [
          BleAdvert(
            remoteId: '11:22:33:44:55:66',
            advName: 'WIDI Uhost',
            platformName: '',
            rssi: -52,
            serviceUuids: const [kBleMidiServiceUuid],
            lastSeen: now,
          ),
        ],
        systemDevicesCheckedAt: now,
      ),
    );
    final midi = _FakeMidiDetector(
      MidiSnapshot(
        devices: const [
          MidiDeviceInfo(
            id: 'usb-1',
            name: 'WIDI Bud Pro',
            type: 'native',
            connected: false,
            inputPortCount: 1,
            outputPortCount: 1,
          ),
        ],
        checkedAt: now,
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: SpikeScreen(bleDetector: ble, midiDetector: midi),
      ),
    );

    expect(find.text('MIDIBT Home — Phase 1 Spike'), findsOneWidget);
    expect(find.text('WIDI Uhost'), findsOneWidget);
    expect(find.text('WIDI Uhost  (-52 dBm)'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('WIDI Bud Pro  [Bud Pro match]'),
      200,
    );
    expect(find.text('WIDI Bud Pro  [Bud Pro match]'), findsOneWidget);
  });
}
