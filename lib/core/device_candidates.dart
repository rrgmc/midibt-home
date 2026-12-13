import '../detect/ble_signals.dart';
import '../detect/midi_signals.dart';

/// A device the user can pick in Settings instead of typing its name. Built
/// only from what the detectors already see passively; picking one never
/// connects to it.
class DeviceCandidate {
  const DeviceCandidate({
    required this.name,
    required this.detail,
    this.bluetoothId,
  });

  final String name;

  /// Where it was seen, for the list ("Connected to this device", "-52 dBm").
  final String detail;

  /// The Bluetooth remote ID, for BLE MIDI devices.
  final String? bluetoothId;
}

/// Bluetooth MIDI devices for the Uhost picker: those connected to this device
/// first, then those advertising the BLE MIDI service within [freshness],
/// strongest signal first. A Uhost held by another device does not advertise,
/// so it is not listed.
List<DeviceCandidate> bleMidiCandidates(
  BleSnapshot ble, {
  required DateTime now,
  Duration freshness = const Duration(seconds: 30),
}) {
  final seen = <String>{};
  final result = <DeviceCandidate>[];

  for (final device in ble.systemMidiDevices) {
    final name = device.displayName.trim();
    if (name.isEmpty || !seen.add(device.remoteId.toLowerCase())) continue;
    result.add(
      DeviceCandidate(
        name: name,
        detail: 'Connected to this device',
        bluetoothId: device.remoteId,
      ),
    );
  }

  final adverts = ble.adverts.where((a) {
    final age = now.difference(a.lastSeen);
    return a.advertisesMidiService && !age.isNegative && age <= freshness;
  }).toList()..sort((a, b) => b.rssi.compareTo(a.rssi));
  for (final advert in adverts) {
    final name = advert.displayName.trim();
    if (name.isEmpty || !seen.add(advert.remoteId.toLowerCase())) continue;
    result.add(
      DeviceCandidate(
        name: name,
        detail: 'Advertising (${advert.rssi} dBm)',
        bluetoothId: advert.remoteId,
      ),
    );
  }
  return result;
}

/// MIDI devices the OS lists as its own (USB dongles such as the Bud Pro; some
/// OSes list a Bluetooth MIDI port here too), for the Bud Pro picker.
List<DeviceCandidate> usbMidiCandidates(MidiSnapshot midi) {
  final seen = <String>{};
  final result = <DeviceCandidate>[];
  for (final device in midi.devices) {
    final name = device.name.trim();
    if (!device.isNative || name.isEmpty) continue;
    if (!seen.add(name.toLowerCase())) continue;
    result.add(
      DeviceCandidate(
        name: name,
        detail:
            'USB MIDI: ${device.inputPortCount} in, ${device.outputPortCount} out',
      ),
    );
  }
  return result;
}
