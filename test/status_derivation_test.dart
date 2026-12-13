import 'package:flutter_test/flutter_test.dart';
import 'package:midibt_home/core/status_derivation.dart';
import 'package:midibt_home/core/status_model.dart';
import 'package:midibt_home/detect/ble_signals.dart';
import 'package:midibt_home/detect/midi_signals.dart';

class _Case {
  const _Case({
    required this.name,
    required this.ble,
    required this.midi,
    required this.expectedKind,
    required this.expectedSeverity,
    this.expectedBudProStatus,
    this.expectedMatchedRemoteId,
    this.uhostNameMatch = kDefaultUhostName,
    this.budProNameMatch = kDefaultBudProName,
    this.rememberedUhostRemoteId,
    this.ignoreAdapterOff = false,
  });

  final String name;
  final BleSnapshot ble;
  final MidiSnapshot midi;
  final LocalStatusKind expectedKind;
  final StatusSeverity expectedSeverity;
  final BudProLinkStatus? expectedBudProStatus;
  final String? expectedMatchedRemoteId;
  final String uhostNameMatch;
  final String budProNameMatch;
  final String? rememberedUhostRemoteId;
  final bool ignoreAdapterOff;
}

void main() {
  final now = DateTime(2026, 12, 12, 10, 0, 30);

  BleSystemDevice uhostSystemDevice({
    String remoteId = 'AA:BB:CC:DD:EE:FF',
    String name = 'WIDI Uhost',
    String platformName = 'WIDI Uhost',
  }) {
    return BleSystemDevice(
      remoteId: remoteId,
      name: name,
      platformName: platformName,
    );
  }

  BleAdvert uhostAdvert({
    String remoteId = 'AA:BB:CC:DD:EE:FF',
    String advName = 'WIDI Uhost',
    String platformName = '',
    int rssi = -54,
    List<String> serviceUuids = const [kBleMidiServiceUuid],
    Duration age = const Duration(seconds: 3),
  }) {
    return BleAdvert(
      remoteId: remoteId,
      advName: advName,
      platformName: platformName,
      rssi: rssi,
      serviceUuids: serviceUuids,
      lastSeen: now.subtract(age),
    );
  }

  BleAdvert budProAdvert({
    Duration age = const Duration(seconds: 2),
    String advName = 'WIDI Bud Pro',
  }) {
    return BleAdvert(
      remoteId: 'BB:BB:BB:BB:BB:BB',
      advName: advName,
      platformName: '',
      rssi: -45,
      serviceUuids: const [kBleMidiServiceUuid],
      lastSeen: now.subtract(age),
    );
  }

  const budProMidiDevice = MidiDeviceInfo(
    id: 'usb-budpro',
    name: 'WIDI Bud Pro',
    type: 'native',
    connected: false,
    inputPortCount: 1,
    outputPortCount: 1,
  );

  const otherDongle = MidiDeviceInfo(
    id: 'usb-other',
    name: 'Acme BLE Dongle',
    type: 'native',
    connected: false,
    inputPortCount: 1,
    outputPortCount: 1,
  );

  final cases = <_Case>[
    _Case(
      name: 'Custom budProNameMatch: a renamed dongle plugged in -> heldByThisDeviceBudPro',
      ble: BleSnapshot(adapterState: 'on', systemDevicesCheckedAt: now),
      midi: const MidiSnapshot(devices: [otherDongle]),
      budProNameMatch: 'acme ble',
      expectedKind: LocalStatusKind.heldByThisDeviceBudPro,
      expectedSeverity: StatusSeverity.green,
      expectedBudProStatus: BudProLinkStatus.pluggedInIdle,
    ),
    _Case(
      name: 'Custom budProNameMatch: a WIDI Bud Pro no longer counts',
      ble: BleSnapshot(
        adapterState: 'on',
        adverts: [uhostAdvert()],
        systemDevicesCheckedAt: now,
      ),
      midi: const MidiSnapshot(devices: [budProMidiDevice]),
      budProNameMatch: 'acme ble',
      expectedKind: LocalStatusKind.free,
      expectedSeverity: StatusSeverity.grey,
      expectedBudProStatus: BudProLinkStatus.absent,
    ),
    _Case(
      name: 'Custom budProNameMatch: the renamed dongle advert never counts as a free Uhost',
      ble: BleSnapshot(
        adapterState: 'on',
        adverts: [budProAdvert(advName: 'Acme BLE Dongle')],
        systemDevicesCheckedAt: now,
      ),
      midi: const MidiSnapshot(devices: [otherDongle]),
      uhostNameMatch: 'acme',
      budProNameMatch: 'acme ble',
      expectedKind: LocalStatusKind.takenByOtherOrOff,
      expectedSeverity: StatusSeverity.redAmber,
      expectedBudProStatus: BudProLinkStatus.pluggedInNotLinked,
    ),
    _Case(
      name: 'Uhost connected via BLE system devices -> heldByThisDeviceBle',
      ble: BleSnapshot(
        adapterState: 'on',
        systemMidiDevices: [uhostSystemDevice()],
        systemDevicesCheckedAt: now.subtract(const Duration(seconds: 2)),
      ),
      midi: const MidiSnapshot(),
      expectedKind: LocalStatusKind.heldByThisDeviceBle,
      expectedSeverity: StatusSeverity.green,
      expectedBudProStatus: BudProLinkStatus.absent,
      expectedMatchedRemoteId: 'AA:BB:CC:DD:EE:FF',
    ),
    _Case(
      name: 'Renamed Uhost connected via BLE matched by remembered remote ID',
      ble: BleSnapshot(
        adapterState: 'on',
        systemMidiDevices: [
          uhostSystemDevice(
            remoteId: '12:34:56:78:9A:BC',
            name: 'Studio Keys',
            platformName: 'Studio Keys',
          ),
        ],
        systemDevicesCheckedAt: now,
      ),
      midi: const MidiSnapshot(),
      rememberedUhostRemoteId: '12:34:56:78:9a:bc',
      expectedKind: LocalStatusKind.heldByThisDeviceBle,
      expectedSeverity: StatusSeverity.green,
      expectedMatchedRemoteId: '12:34:56:78:9A:BC',
    ),
    _Case(
      name: 'Bud Pro plugged in and actively receiving MIDI -> heldByThisDeviceBudPro (active)',
      ble: BleSnapshot(
        adapterState: 'on',
        systemDevicesCheckedAt: now,
      ),
      midi: MidiSnapshot(
        devices: const [budProMidiDevice],
        listeningToBudPro: true,
        totalMessagesReceived: 12,
        lastMessageAt: now.subtract(const Duration(seconds: 1)),
      ),
      expectedKind: LocalStatusKind.heldByThisDeviceBudPro,
      expectedSeverity: StatusSeverity.green,
      expectedBudProStatus: BudProLinkStatus.active,
    ),
    _Case(
      name: 'Bud Pro plugged in, silent, not advertising -> heldByThisDeviceBudPro (pluggedInIdle)',
      ble: BleSnapshot(
        adapterState: 'on',
        systemDevicesCheckedAt: now,
      ),
      midi: const MidiSnapshot(
        devices: [budProMidiDevice],
        listeningToBudPro: true,
      ),
      expectedKind: LocalStatusKind.heldByThisDeviceBudPro,
      expectedSeverity: StatusSeverity.green,
      expectedBudProStatus: BudProLinkStatus.pluggedInIdle,
    ),
    _Case(
      name: 'Bud Pro plugged in, silent, AND advertising Bud Pro -> takenByOtherOrOff (pluggedInNotLinked)',
      ble: BleSnapshot(
        adapterState: 'on',
        adverts: [budProAdvert()],
        systemDevicesCheckedAt: now,
      ),
      midi: const MidiSnapshot(
        devices: [budProMidiDevice],
        listeningToBudPro: true,
      ),
      expectedKind: LocalStatusKind.takenByOtherOrOff,
      expectedSeverity: StatusSeverity.redAmber,
      expectedBudProStatus: BudProLinkStatus.pluggedInNotLinked,
    ),
    _Case(
      name: 'Bud Pro plugged in (unlinked) while Uhost advertises -> free',
      ble: BleSnapshot(
        adapterState: 'on',
        adverts: [budProAdvert(), uhostAdvert()],
        systemDevicesCheckedAt: now,
      ),
      midi: const MidiSnapshot(
        devices: [budProMidiDevice],
        listeningToBudPro: true,
      ),
      expectedKind: LocalStatusKind.free,
      expectedSeverity: StatusSeverity.grey,
      expectedBudProStatus: BudProLinkStatus.pluggedInNotLinked,
      expectedMatchedRemoteId: 'AA:BB:CC:DD:EE:FF',
    ),
    _Case(
      name: 'Uhost advertising with MIDI service UUID -> free',
      ble: BleSnapshot(
        adapterState: 'on',
        adverts: [uhostAdvert()],
        systemDevicesCheckedAt: now,
      ),
      midi: const MidiSnapshot(),
      expectedKind: LocalStatusKind.free,
      expectedSeverity: StatusSeverity.grey,
      expectedMatchedRemoteId: 'AA:BB:CC:DD:EE:FF',
    ),
    _Case(
      name: 'Custom uhostNameMatch matches renamed Uhost advert -> free',
      ble: BleSnapshot(
        adapterState: 'on',
        adverts: [uhostAdvert(advName: 'Piano WIDI')],
        systemDevicesCheckedAt: now,
      ),
      midi: const MidiSnapshot(),
      uhostNameMatch: 'piano widi',
      expectedKind: LocalStatusKind.free,
      expectedSeverity: StatusSeverity.grey,
      expectedMatchedRemoteId: 'AA:BB:CC:DD:EE:FF',
    ),
    _Case(
      name: 'Advert without BLE MIDI service UUID is ignored (Windows winrt quirk)',
      ble: BleSnapshot(
        adapterState: 'on',
        adverts: [uhostAdvert(serviceUuids: const ['00001800-0000-1000-8000-00805f9b34fb'])],
        systemDevicesCheckedAt: now,
      ),
      midi: const MidiSnapshot(),
      expectedKind: LocalStatusKind.takenByOtherOrOff,
      expectedSeverity: StatusSeverity.redAmber,
    ),
    _Case(
      name: 'Stale Uhost advert older than freshness window -> takenByOtherOrOff',
      ble: BleSnapshot(
        adapterState: 'on',
        adverts: [uhostAdvert(age: const Duration(seconds: 20))],
        systemDevicesCheckedAt: now,
      ),
      midi: const MidiSnapshot(),
      expectedKind: LocalStatusKind.takenByOtherOrOff,
      expectedSeverity: StatusSeverity.redAmber,
    ),
    _Case(
      name: 'Bud Pro advert alone never counts as free Uhost',
      ble: BleSnapshot(
        adapterState: 'on',
        adverts: [budProAdvert()],
        systemDevicesCheckedAt: now,
      ),
      midi: const MidiSnapshot(),
      expectedKind: LocalStatusKind.takenByOtherOrOff,
      expectedSeverity: StatusSeverity.redAmber,
    ),
    _Case(
      name: 'Nothing connected and nothing advertising -> takenByOtherOrOff',
      ble: BleSnapshot(
        adapterState: 'on',
        systemDevicesCheckedAt: now.subtract(const Duration(seconds: 5)),
      ),
      midi: const MidiSnapshot(),
      expectedKind: LocalStatusKind.takenByOtherOrOff,
      expectedSeverity: StatusSeverity.redAmber,
    ),
    _Case(
      name: 'Windows adapterState==off with ignoreAdapterOff=true -> takenByOtherOrOff (not unknown)',
      ble: BleSnapshot(
        adapterState: 'off',
        systemDevicesCheckedAt: now,
      ),
      midi: const MidiSnapshot(),
      ignoreAdapterOff: true,
      expectedKind: LocalStatusKind.takenByOtherOrOff,
      expectedSeverity: StatusSeverity.redAmber,
    ),
    _Case(
      name: 'Non-Windows adapterState==off -> unknown',
      ble: BleSnapshot(
        adapterState: 'off',
        systemDevicesCheckedAt: now,
      ),
      midi: const MidiSnapshot(),
      ignoreAdapterOff: false,
      expectedKind: LocalStatusKind.unknown,
      expectedSeverity: StatusSeverity.amber,
    ),
    _Case(
      name: 'Bluetooth unauthorized -> unknown',
      ble: BleSnapshot(
        adapterState: 'unauthorized',
        systemDevicesCheckedAt: now,
      ),
      midi: const MidiSnapshot(),
      expectedKind: LocalStatusKind.unknown,
      expectedSeverity: StatusSeverity.amber,
    ),
    _Case(
      name: 'Bluetooth unavailable -> unknown',
      ble: BleSnapshot(
        adapterState: 'unavailable',
        systemDevicesCheckedAt: now,
      ),
      midi: const MidiSnapshot(),
      expectedKind: LocalStatusKind.unknown,
      expectedSeverity: StatusSeverity.amber,
    ),
    _Case(
      name: 'systemDevicesError -> unknown',
      ble: BleSnapshot(
        adapterState: 'on',
        systemDevicesError: 'Permission denied',
        systemDevicesCheckedAt: now,
      ),
      midi: const MidiSnapshot(),
      expectedKind: LocalStatusKind.unknown,
      expectedSeverity: StatusSeverity.amber,
    ),
    _Case(
      name: 'scanError -> unknown',
      ble: BleSnapshot(
        adapterState: 'on',
        scanError: 'Scan failed',
        systemDevicesCheckedAt: now,
      ),
      midi: const MidiSnapshot(),
      expectedKind: LocalStatusKind.unknown,
      expectedSeverity: StatusSeverity.amber,
    ),
    _Case(
      name: 'No systemDevicesCheckedAt yet -> unknown',
      ble: const BleSnapshot(adapterState: 'on'),
      midi: const MidiSnapshot(),
      expectedKind: LocalStatusKind.unknown,
      expectedSeverity: StatusSeverity.amber,
    ),
    _Case(
      name: 'Stale systemDevicesCheckedAt -> unknown',
      ble: BleSnapshot(
        adapterState: 'on',
        systemDevicesCheckedAt: now.subtract(const Duration(seconds: 45)),
      ),
      midi: const MidiSnapshot(),
      expectedKind: LocalStatusKind.unknown,
      expectedSeverity: StatusSeverity.amber,
    ),
    _Case(
      name: 'BLE Uhost takes precedence over Bud Pro if both present',
      ble: BleSnapshot(
        adapterState: 'on',
        systemMidiDevices: [uhostSystemDevice()],
        systemDevicesCheckedAt: now,
      ),
      midi: MidiSnapshot(
        devices: const [budProMidiDevice],
        listeningToBudPro: true,
        lastMessageAt: now,
      ),
      expectedKind: LocalStatusKind.heldByThisDeviceBle,
      expectedSeverity: StatusSeverity.green,
      expectedBudProStatus: BudProLinkStatus.active,
    ),
  ];

  group('deriveLocalStatus (table-driven)', () {
    for (final c in cases) {
      test(c.name, () {
        final result = deriveLocalStatus(
          ble: c.ble,
          midi: c.midi,
          now: now,
          uhostNameMatch: c.uhostNameMatch,
          budProNameMatch: c.budProNameMatch,
          rememberedUhostRemoteId: c.rememberedUhostRemoteId,
          ignoreAdapterOff: c.ignoreAdapterOff,
        );
        expect(result.kind, c.expectedKind);
        expect(result.severity, c.expectedSeverity);
        if (c.expectedBudProStatus != null) {
          expect(result.budProStatus, c.expectedBudProStatus);
        }
        if (c.expectedMatchedRemoteId != null) {
          expect(result.matchedUhostRemoteId, c.expectedMatchedRemoteId);
        }
        expect(result.title, isNotEmpty);
        expect(result.detail, isNotEmpty);
        expect(result.helpText, isNotEmpty);
      });
    }
  });
}
