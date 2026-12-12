/// Default substring used to identify a WIDI Bud Pro USB MIDI dongle.
const String kBudProNameSubstring = 'widi bud pro';

/// Raw MIDI device reported by the OS.
class MidiDeviceInfo {
  const MidiDeviceInfo({
    required this.id,
    required this.name,
    required this.type,
    required this.connected,
    required this.inputPortCount,
    required this.outputPortCount,
  });

  final String id;
  final String name;
  final String type;
  final bool connected;
  final int inputPortCount;
  final int outputPortCount;

  bool get isNative => type == 'native';

  bool get isBudPro =>
      isNative && name.toLowerCase().contains(kBudProNameSubstring);
}

/// Summary of an incoming MIDI message observed on a listened USB MIDI port.
class IncomingMidiEvent {
  const IncomingMidiEvent({
    required this.deviceName,
    required this.summary,
    required this.receivedAt,
  });

  final String deviceName;
  final String summary;
  final DateTime receivedAt;
}

/// Snapshot of raw MIDI signals for the Phase 1 spike.
class MidiSnapshot {
  const MidiSnapshot({
    this.devices = const [],
    this.checkedAt,
    this.error,
    this.listeningToBudPro = false,
    this.totalMessagesReceived = 0,
    this.lastMessageAt,
    this.recentEvents = const [],
  });

  final List<MidiDeviceInfo> devices;
  final DateTime? checkedAt;
  final String? error;
  final bool listeningToBudPro;
  final int totalMessagesReceived;
  final DateTime? lastMessageAt;
  final List<IncomingMidiEvent> recentEvents;

  List<MidiDeviceInfo> get budProDevices =>
      devices.where((d) => d.isBudPro).toList(growable: false);

  MidiSnapshot copyWith({
    List<MidiDeviceInfo>? devices,
    DateTime? checkedAt,
    String? error,
    bool clearError = false,
    bool? listeningToBudPro,
    int? totalMessagesReceived,
    DateTime? lastMessageAt,
    List<IncomingMidiEvent>? recentEvents,
  }) {
    return MidiSnapshot(
      devices: devices ?? this.devices,
      checkedAt: checkedAt ?? this.checkedAt,
      error: clearError ? null : (error ?? this.error),
      listeningToBudPro: listeningToBudPro ?? this.listeningToBudPro,
      totalMessagesReceived:
          totalMessagesReceived ?? this.totalMessagesReceived,
      lastMessageAt: lastMessageAt ?? this.lastMessageAt,
      recentEvents: recentEvents ?? this.recentEvents,
    );
  }
}

/// USB/native MIDI detector interface (never opens BLE MIDI devices).
abstract class MidiDetector {
  MidiSnapshot get current;
  Stream<MidiSnapshot> get snapshots;

  Future<void> start();
  Future<void> refreshDevices();
  Future<void> setBudProListening(bool enabled);
  void clearEvents();
  Future<void> dispose();
}
