/// Default name match for the USB MIDI dongle linked to the interface.
const String kDefaultBudProName = 'WIDI Bud Pro';

/// Case-insensitive substring match; an empty [pattern] matches nothing.
bool nameMatches(String candidate, String pattern) {
  final normalized = pattern.trim().toLowerCase();
  if (normalized.isEmpty) return false;
  return candidate.toLowerCase().contains(normalized);
}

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

  /// A USB (native) MIDI device whose name contains [budProNameMatch].
  bool isBudPro(String budProNameMatch) =>
      isNative && nameMatches(name, budProNameMatch);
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
    this.budProNameMatch = kDefaultBudProName,
    this.totalMessagesReceived = 0,
    this.lastMessageAt,
    this.recentEvents = const [],
  });

  final List<MidiDeviceInfo> devices;
  final DateTime? checkedAt;
  final String? error;
  final bool listeningToBudPro;

  /// The name match the detector listens with (see [MidiDetector.setBudProNameMatch]).
  final String budProNameMatch;
  final int totalMessagesReceived;
  final DateTime? lastMessageAt;
  final List<IncomingMidiEvent> recentEvents;

  List<MidiDeviceInfo> budProDevices([String? nameMatch]) => devices
      .where((d) => d.isBudPro(nameMatch ?? budProNameMatch))
      .toList(growable: false);

  MidiSnapshot copyWith({
    List<MidiDeviceInfo>? devices,
    DateTime? checkedAt,
    String? error,
    bool clearError = false,
    bool? listeningToBudPro,
    String? budProNameMatch,
    int? totalMessagesReceived,
    DateTime? lastMessageAt,
    List<IncomingMidiEvent>? recentEvents,
  }) {
    return MidiSnapshot(
      devices: devices ?? this.devices,
      checkedAt: checkedAt ?? this.checkedAt,
      error: clearError ? null : (error ?? this.error),
      listeningToBudPro: listeningToBudPro ?? this.listeningToBudPro,
      budProNameMatch: budProNameMatch ?? this.budProNameMatch,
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

  /// Which USB MIDI devices count as the Bud Pro (and are listened to).
  Future<void> setBudProNameMatch(String pattern);
  void clearEvents();
  Future<void> dispose();
}
