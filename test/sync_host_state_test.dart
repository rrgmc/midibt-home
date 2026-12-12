import 'package:flutter_test/flutter_test.dart';
import 'package:midibt_home/sync/host_state.dart';
import 'package:midibt_home/sync/protocol.dart';

void main() {
  group('SyncHostState', () {
    late DateTime now;
    late SyncHostState host;

    setUp(() {
      now = DateTime.utc(2026, 12, 12, 12, 0, 0);
      host = SyncHostState(clock: () => now);
    });

    void register(String id, String name, {String platform = 'windows'}) {
      host.onHello(
        HelloMessage(
          deviceId: id,
          name: name,
          platform: platform,
          appVersion: '1.0.0',
        ),
      );
    }

    test('empty host reports unknownHolderOrOff', () {
      final snap = host.buildSnapshot();
      expect(snap.devices, isEmpty);
      expect(snap.holder, isNull);
      expect(snap.holders, isEmpty);
      expect(snap.derivedState, SharedDerivedState.unknownHolderOrOff);
    });

    test('single BLE or Bud Pro holder wins over free adverts', () {
      register('pc', 'Studio PC');
      register('ipad', 'iPad', platform: 'ios');

      host.onStatus(
        StatusMessage(
          deviceId: 'pc',
          link: DeviceLinkKind.ble,
          budproActive: false,
          btState: 'on',
          at: now,
        ),
      );
      host.onStatus(
        StatusMessage(
          deviceId: 'ipad',
          link: DeviceLinkKind.none,
          budproActive: false,
          uhostAdvertSeenAt: now,
          btState: 'on',
          at: now,
        ),
      );

      final snap = host.buildSnapshot();
      expect(snap.derivedState, SharedDerivedState.held);
      expect(snap.holder, 'pc');
      expect(snap.holders, ['pc']);
    });

    test('two active holders produce multipleHolders conflict', () {
      register('pc', 'Studio PC');
      register('ipad', 'iPad', platform: 'ios');

      host.onStatus(
        StatusMessage(
          deviceId: 'pc',
          link: DeviceLinkKind.budpro,
          budproActive: true,
          btState: 'on',
          at: now,
        ),
      );
      host.onStatus(
        StatusMessage(
          deviceId: 'ipad',
          link: DeviceLinkKind.ble,
          budproActive: false,
          btState: 'on',
          at: now,
        ),
      );

      final snap = host.buildSnapshot();
      expect(snap.derivedState, SharedDerivedState.multipleHolders);
      expect(snap.holder, isNull);
      expect(snap.holders, containsAll(['pc', 'ipad']));
    });

    test('any fresh advert with no holder produces free', () {
      register('pc', 'Studio PC');
      register('phone', 'Pixel', platform: 'android');

      host.onStatus(
        StatusMessage(
          deviceId: 'pc',
          link: DeviceLinkKind.none,
          budproActive: false,
          btState: 'on',
          at: now,
        ),
      );
      host.onStatus(
        StatusMessage(
          deviceId: 'phone',
          link: DeviceLinkKind.none,
          budproActive: false,
          uhostAdvertSeenAt: now.subtract(const Duration(seconds: 5)),
          btState: 'on',
          at: now,
        ),
      );

      final snap = host.buildSnapshot();
      expect(snap.derivedState, SharedDerivedState.free);
      expect(snap.holder, isNull);
    });

    test('expired advert with no holder falls back to unknownHolderOrOff', () {
      register('phone', 'Pixel', platform: 'android');
      host.onStatus(
        StatusMessage(
          deviceId: 'phone',
          link: DeviceLinkKind.none,
          budproActive: false,
          uhostAdvertSeenAt: now,
          btState: 'on',
          at: now,
        ),
      );

      // Advance 16s with a heartbeat so phone is still fresh, but advert is expired.
      now = now.add(const Duration(seconds: 10));
      host.onHeartbeat('phone');
      now = now.add(const Duration(seconds: 6));

      final snap = host.buildSnapshot();
      expect(snap.deviceById('phone')!.stale, isFalse);
      expect(snap.derivedState, SharedDerivedState.unknownHolderOrOff);
    });

    test('device becomes stale after 15s without heartbeat and stops holding', () {
      register('ipad', 'iPad', platform: 'ios');
      host.onStatus(
        StatusMessage(
          deviceId: 'ipad',
          link: DeviceLinkKind.ble,
          budproActive: false,
          btState: 'on',
          at: now,
        ),
      );

      // At exactly 15s, still fresh.
      now = now.add(const Duration(seconds: 15));
      var snap = host.buildSnapshot();
      expect(snap.deviceById('ipad')!.stale, isFalse);
      expect(snap.derivedState, SharedDerivedState.held);

      // At 16s, stale -> no longer considered active holder.
      now = now.add(const Duration(seconds: 1));
      snap = host.buildSnapshot();
      expect(snap.deviceById('ipad')!.stale, isTrue);
      expect(snap.derivedState, SharedDerivedState.unknownHolderOrOff);
      expect(snap.holder, isNull);

      // Heartbeat revives the device immediately.
      host.onHeartbeat('ipad');
      snap = host.buildSnapshot();
      expect(snap.deviceById('ipad')!.stale, isFalse);
      expect(snap.derivedState, SharedDerivedState.held);
    });
  });
}
