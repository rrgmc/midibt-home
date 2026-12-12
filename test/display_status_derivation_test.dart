import 'package:flutter_test/flutter_test.dart';
import 'package:midibt_poc1/core/status_derivation.dart';
import 'package:midibt_poc1/core/status_model.dart';
import 'package:midibt_poc1/sync/protocol.dart';
import 'package:midibt_poc1/sync/sync_coordinator.dart';

void main() {
  final now = DateTime.utc(2026, 12, 12, 15, 0, 0);

  DerivedStatus makeLocal(LocalStatusKind kind) {
    return DerivedStatus(
      kind: kind,
      severity: switch (kind) {
        LocalStatusKind.heldByThisDeviceBle ||
        LocalStatusKind.heldByThisDeviceBudPro => StatusSeverity.green,
        LocalStatusKind.free => StatusSeverity.grey,
        LocalStatusKind.takenByKnownDevice => StatusSeverity.red,
        LocalStatusKind.takenByOtherOrOff => StatusSeverity.redAmber,
        LocalStatusKind.multipleHolders ||
        LocalStatusKind.unknown => StatusSeverity.amber,
      },
      title: 'Local $kind',
      detail: 'Local detail',
      helpText: 'Local help',
      budProStatus: BudProLinkStatus.absent,
      derivedAt: now,
    );
  }

  group('deriveDisplayStatus', () {
    test('falls back to local status when sharedSnapshot is null', () {
      final local = makeLocal(LocalStatusKind.takenByOtherOrOff);
      final display = deriveDisplayStatus(
        local: local,
        sharedSnapshot: null,
        localDeviceId: 'pc',
      );
      expect(identical(display, local), isTrue);
    });

    test('shows Taken by <device> (red) when another device holds BLE', () {
      final local = makeLocal(LocalStatusKind.takenByOtherOrOff);
      final snap = SnapshotMessage(
        devices: [
          DeviceSyncSnapshot(
            deviceId: 'ipad',
            name: 'iPad Pro',
            platform: 'ios',
            appVersion: '1.0.0',
            link: DeviceLinkKind.ble,
            budproActive: false,
            btState: 'on',
            lastSeenAt: now,
            stale: false,
          ),
        ],
        holder: 'ipad',
        holders: const ['ipad'],
        derivedState: SharedDerivedState.held,
        at: now,
      );

      final display = deriveDisplayStatus(
        local: local,
        sharedSnapshot: snap,
        localDeviceId: 'pc',
      );
      expect(display.kind, LocalStatusKind.takenByKnownDevice);
      expect(display.severity, StatusSeverity.red);
      expect(display.title, 'Taken by iPad Pro');
      expect(display.helpText, contains('Turn off Bluetooth on iPad Pro'));
    });

    test('shows Bud Pro unplug instructions when another device holds Bud Pro', () {
      final local = makeLocal(LocalStatusKind.takenByOtherOrOff);
      final snap = SnapshotMessage(
        devices: [
          DeviceSyncSnapshot(
            deviceId: 'mac',
            name: 'Studio Mac',
            platform: 'macos',
            appVersion: '1.0.0',
            link: DeviceLinkKind.budpro,
            budproActive: true,
            btState: 'on',
            lastSeenAt: now,
            stale: false,
          ),
        ],
        holder: 'mac',
        holders: const ['mac'],
        derivedState: SharedDerivedState.held,
        at: now,
      );

      final display = deriveDisplayStatus(
        local: local,
        sharedSnapshot: snap,
        localDeviceId: 'pc',
      );
      expect(display.kind, LocalStatusKind.takenByKnownDevice);
      expect(display.severity, StatusSeverity.red);
      expect(display.detail, contains('WIDI Bud Pro (active)'));
      expect(display.helpText, contains('Unplug the WIDI Bud Pro dongle from Studio Mac'));
    });

    test('shows amber conflict when multiple holders report holding at once', () {
      final local = makeLocal(LocalStatusKind.heldByThisDeviceBle);
      final snap = SnapshotMessage(
        devices: [
          DeviceSyncSnapshot(
            deviceId: 'pc',
            name: 'Studio PC',
            platform: 'windows',
            appVersion: '1.0.0',
            link: DeviceLinkKind.ble,
            budproActive: false,
            btState: 'on',
            lastSeenAt: now,
            stale: false,
          ),
          DeviceSyncSnapshot(
            deviceId: 'ipad',
            name: 'iPad',
            platform: 'ios',
            appVersion: '1.0.0',
            link: DeviceLinkKind.ble,
            budproActive: false,
            btState: 'on',
            lastSeenAt: now,
            stale: false,
          ),
        ],
        holder: null,
        holders: const ['pc', 'ipad'],
        derivedState: SharedDerivedState.multipleHolders,
        at: now,
      );

      final display = deriveDisplayStatus(
        local: local,
        sharedSnapshot: snap,
        localDeviceId: 'pc',
      );
      expect(display.kind, LocalStatusKind.multipleHolders);
      expect(display.severity, StatusSeverity.amber);
      expect(display.detail, contains('Studio PC and iPad'));
    });

    test('shows Free when another LAN device sees adverts', () {
      final local = makeLocal(LocalStatusKind.takenByOtherOrOff);
      final snap = SnapshotMessage(
        devices: [
          DeviceSyncSnapshot(
            deviceId: 'phone',
            name: 'Pixel',
            platform: 'android',
            appVersion: '1.0.0',
            link: DeviceLinkKind.none,
            budproActive: false,
            uhostAdvertSeenAt: now,
            btState: 'on',
            lastSeenAt: now,
            stale: false,
          ),
        ],
        holder: null,
        holders: const [],
        derivedState: SharedDerivedState.free,
        at: now,
      );

      final display = deriveDisplayStatus(
        local: local,
        sharedSnapshot: snap,
        localDeviceId: 'pc',
      );
      expect(display.kind, LocalStatusKind.free);
      expect(display.severity, StatusSeverity.grey);
      expect(display.detail, contains('Seen advertising by Pixel'));
    });
  });

  group('SyncCoordinator.parseManualHostUri', () {
    test('parses host, host:port, and ws:// URIs', () {
      expect(
        SyncCoordinator.parseManualHostUri('192.168.1.42')?.toString(),
        'ws://192.168.1.42:47821/ws',
      );
      expect(
        SyncCoordinator.parseManualHostUri('192.168.1.42:50000')?.toString(),
        'ws://192.168.1.42:50000/ws',
      );
      expect(
        SyncCoordinator.parseManualHostUri('ws://studio.local:47821/ws')?.toString(),
        'ws://studio.local:47821/ws',
      );
      expect(SyncCoordinator.parseManualHostUri('   '), isNull);
    });
  });
}
