import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midibt_home/app/settings_screen.dart';
import 'package:midibt_home/core/app_settings.dart';
import 'package:midibt_home/core/device_candidates.dart';
import 'package:midibt_home/detect/ble_signals.dart';
import 'package:midibt_home/detect/midi_signals.dart';

void main() {
  final now = DateTime(2026, 12, 13, 10, 0, 0);

  BleAdvert advert(
    String id,
    String name, {
    int rssi = -60,
    Duration age = const Duration(seconds: 2),
    bool midi = true,
  }) => BleAdvert(
    remoteId: id,
    advName: name,
    platformName: '',
    rssi: rssi,
    serviceUuids: midi ? const [kBleMidiServiceUuid] : const [],
    lastSeen: now.subtract(age),
  );

  MidiDeviceInfo usb(String id, String name, {String type = 'native'}) =>
      MidiDeviceInfo(
        id: id,
        name: name,
        type: type,
        connected: false,
        inputPortCount: 1,
        outputPortCount: 1,
      );

  group('bleMidiCandidates', () {
    test('connected first, then fresh MIDI adverts by signal strength', () {
      final list = bleMidiCandidates(
        BleSnapshot(
          adapterState: 'on',
          systemMidiDevices: const [
            BleSystemDevice(
              remoteId: 'AA:AA:AA:AA:AA:AA',
              name: 'Keys Link',
              platformName: 'Keys Link',
            ),
          ],
          adverts: [
            advert('AA:AA:AA:AA:AA:AA', 'Keys Link'), // already listed
            advert('BB:BB:BB:BB:BB:BB', 'WIDI Uhost', rssi: -70),
            advert('CC:CC:CC:CC:CC:CC', 'WIDI Bud Pro', rssi: -40),
            advert('DD:DD:DD:DD:DD:DD', 'Headphones', midi: false),
            advert('EE:EE:EE:EE:EE:EE', 'Old', age: const Duration(minutes: 5)),
            advert('FF:FF:FF:FF:FF:FF', '   '),
          ],
        ),
        now: now,
      );

      expect(list.map((c) => c.name), [
        'Keys Link',
        'WIDI Bud Pro',
        'WIDI Uhost',
      ]);
      expect(list.first.detail, 'Connected to this device');
      expect(list.last.bluetoothId, 'BB:BB:BB:BB:BB:BB');
    });
  });

  group('usbMidiCandidates', () {
    test('lists the OS MIDI devices once each, without Bluetooth ones', () {
      final list = usbMidiCandidates(
        MidiSnapshot(
          devices: [
            usb('1', 'WIDI Bud Pro'),
            usb('2', 'WIDI Bud Pro'),
            usb('3', 'Acme Dongle'),
            usb('4', 'Some BLE port', type: 'BLE'),
          ],
        ),
      );
      expect(list.map((c) => c.name), ['WIDI Bud Pro', 'Acme Dongle']);
      expect(list.every((c) => c.bluetoothId == null), isTrue);
    });
  });

  group('SettingsScreen pickers', () {
    testWidgets('fill the fields from the live lists and save them', (
      tester,
    ) async {
      final changes = ValueNotifier<int>(0);
      var ble = <DeviceCandidate>[];
      AppSettings? saved;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => SettingsScreen(
                      initialSettings: const AppSettings(deviceName: 'Desk'),
                      onSave: (s) async => saved = s,
                      devicesChanged: changes,
                      uhostCandidates: () => ble,
                      budProCandidates: () => const [
                        DeviceCandidate(name: 'Acme Dongle', detail: 'USB'),
                      ],
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // Nothing seen yet: the dialog says why, then updates live.
      await tester.tap(find.byTooltip('Choose a Bluetooth MIDI device'));
      await tester.pumpAndSettle();
      expect(find.textContaining('No Bluetooth MIDI device seen'), findsOne);

      ble = const [
        DeviceCandidate(
          name: 'Stage Uhost',
          detail: 'Advertising (-50 dBm)',
          bluetoothId: '12:34:56:78:9A:BC',
        ),
      ];
      changes.value++;
      await tester.pumpAndSettle();
      await tester.tap(find.text('Stage Uhost'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Choose a USB MIDI device'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Acme Dongle'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(saved!.uhostNameMatch, 'Stage Uhost');
      expect(saved!.rememberedUhostRemoteId, '12:34:56:78:9A:BC');
      expect(saved!.budProNameMatch, 'Acme Dongle');
    });

    testWidgets('no picker buttons without candidate lists', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: SettingsScreen(
            initialSettings: const AppSettings(),
            onSave: (_) async {},
          ),
        ),
      );
      expect(find.byTooltip('Choose a Bluetooth MIDI device'), findsNothing);
      expect(find.byTooltip('Choose a USB MIDI device'), findsNothing);
    });
  });
}
