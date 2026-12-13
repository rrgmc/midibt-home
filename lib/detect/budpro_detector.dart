import 'dart:async';

import 'package:flutter_midi_command/flutter_midi_command.dart';

import 'midi_signals.dart';

/// USB/native MIDI detector backed by `flutter_midi_command`.
///
/// Explicitly disables BLE transport in `MidiCommand` so it never scans or
/// connects to Bluetooth MIDI devices (preserving the hard rule).
class FlutterMidiCommandDetector implements MidiDetector {
  FlutterMidiCommandDetector({MidiCommand? midiCommand})
    : _midi = midiCommand ?? MidiCommand();

  static const int _maxRecentEvents = 25;

  final MidiCommand _midi;
  final StreamController<MidiSnapshot> _controller =
      StreamController<MidiSnapshot>.broadcast();

  MidiSnapshot _current = const MidiSnapshot();
  List<MidiDevice> _rawDevices = const [];
  final Map<String, MidiDevice> _connectedBudPros = {};

  StreamSubscription<MidiSetupChange>? _setupSub;
  StreamSubscription<MidiDataReceivedEvent>? _dataSub;

  @override
  MidiSnapshot get current => _current;

  @override
  Stream<MidiSnapshot> get snapshots => _controller.stream;

  void _emit(MidiSnapshot next) {
    _current = next;
    if (!_controller.isClosed) {
      _controller.add(next);
    }
  }

  @override
  Future<void> start() async {
    // Hard rule: never let flutter_midi_command touch BLE.
    _midi.configureBleTransport(null);

    _setupSub?.cancel();
    _setupSub = _midi.onMidiSetupChanged?.listen(
      (_) => refreshDevices(),
      onError: (_) {},
    );

    _dataSub?.cancel();
    _dataSub = _midi.onMidiDataReceived?.listen(
      _handleMidiData,
      onError: (Object error) {
        _emit(_current.copyWith(error: 'MIDI receive error: $error'));
      },
    );

    await refreshDevices();
  }

  void _handleMidiData(MidiDataReceivedEvent event) {
    final now = DateTime.now();
    final item = IncomingMidiEvent(
      deviceName: event.device.name,
      summary: event.message.toString(),
      receivedAt: now,
    );
    final updated = [item, ..._current.recentEvents];
    if (updated.length > _maxRecentEvents) {
      updated.removeRange(_maxRecentEvents, updated.length);
    }
    _emit(
      _current.copyWith(
        totalMessagesReceived: _current.totalMessagesReceived + 1,
        lastMessageAt: now,
        recentEvents: updated,
      ),
    );
  }

  @override
  Future<void> refreshDevices() async {
    try {
      final raw = await _midi.devices ?? const <MidiDevice>[];
      _rawDevices = raw;
      final mapped = raw
          .map(
            (d) => MidiDeviceInfo(
              id: d.id,
              name: d.name,
              type: d.type.wireValue,
              connected: d.connected,
              inputPortCount: d.inputPorts.length,
              outputPortCount: d.outputPorts.length,
            ),
          )
          .toList(growable: false);
      _emit(
        _current.copyWith(
          devices: mapped,
          checkedAt: DateTime.now(),
          clearError: true,
        ),
      );
      if (_current.listeningToBudPro) {
        await _syncBudProConnections();
      }
    } catch (e) {
      _emit(
        _current.copyWith(
          checkedAt: DateTime.now(),
          error: '$e',
        ),
      );
    }
  }

  @override
  Future<void> setBudProListening(bool enabled) async {
    _emit(_current.copyWith(listeningToBudPro: enabled, clearError: true));
    if (enabled) {
      await _syncBudProConnections();
    } else {
      _disconnectAllBudPros();
    }
  }

  @override
  Future<void> setBudProNameMatch(String pattern) async {
    if (pattern == _current.budProNameMatch) return;
    _emit(_current.copyWith(budProNameMatch: pattern));
    if (_current.listeningToBudPro) {
      await _syncBudProConnections();
    }
  }

  Future<void> _syncBudProConnections() async {
    final budPros = _rawDevices.where(
      (d) =>
          d.type == MidiDeviceType.serial &&
          nameMatches(d.name, _current.budProNameMatch),
    );
    final activeIds = budPros.map((d) => d.id).toSet();

    // Close ports that no longer match (unplugged, or the name match changed).
    _connectedBudPros.removeWhere((id, device) {
      if (activeIds.contains(id)) return false;
      try {
        _midi.disconnectDevice(device);
      } catch (_) {}
      return true;
    });

    for (final device in budPros) {
      if (_connectedBudPros.containsKey(device.id)) continue;
      try {
        await _midi.connectToDevice(device);
        _connectedBudPros[device.id] = device;
      } catch (e) {
        _emit(
          _current.copyWith(
            error: 'Could not open ${device.name}: $e',
          ),
        );
      }
    }
  }

  void _disconnectAllBudPros() {
    for (final device in _connectedBudPros.values) {
      try {
        _midi.disconnectDevice(device);
      } catch (_) {}
    }
    _connectedBudPros.clear();
  }

  @override
  void clearEvents() {
    _emit(
      _current.copyWith(
        totalMessagesReceived: 0,
        recentEvents: const [],
      ),
    );
  }

  @override
  Future<void> dispose() async {
    _disconnectAllBudPros();
    await _setupSub?.cancel();
    await _dataSub?.cancel();
    await _controller.close();
  }
}
