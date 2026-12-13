import 'package:flutter_test/flutter_test.dart';
import 'package:midibt_home/sync/protocol.dart';

void main() {
  group('SyncMessage encode/decode', () {
    final ts = DateTime.utc(2026, 12, 12, 14, 30, 0);

    test('round-trips HelloMessage', () {
      const msg = HelloMessage(
        deviceId: 'dev-1',
        name: 'Studio PC',
        platform: 'windows',
        appVersion: '1.0.0',
      );
      final decoded = SyncMessage.decode(msg.encode());
      expect(decoded, isA<HelloMessage>());
      final hello = decoded as HelloMessage;
      expect(hello.version, kSyncProtocolVersion);
      expect(hello.deviceId, 'dev-1');
      expect(hello.name, 'Studio PC');
      expect(hello.platform, 'windows');
      expect(hello.appVersion, '1.0.0');
    });

    test('round-trips StatusMessage with and without advert timestamp', () {
      final msg = StatusMessage(
        deviceId: 'dev-2',
        link: DeviceLinkKind.budpro,
        budproActive: true,
        uhostAdvertSeenAt: ts,
        btState: 'on',
        at: ts,
      );
      final decoded = SyncMessage.decode(msg.encode()) as StatusMessage;
      expect(decoded.deviceId, 'dev-2');
      expect(decoded.link, DeviceLinkKind.budpro);
      expect(decoded.budproActive, isTrue);
      expect(decoded.uhostAdvertSeenAt, ts);
      expect(decoded.btState, 'on');
      expect(decoded.at, ts);

      final msgNoAdvert = StatusMessage(
        deviceId: 'dev-2',
        link: DeviceLinkKind.none,
        budproActive: false,
        btState: 'off',
        at: ts,
      );
      final decodedNoAdvert =
          SyncMessage.decode(msgNoAdvert.encode()) as StatusMessage;
      expect(decodedNoAdvert.uhostAdvertSeenAt, isNull);
    });

    test('round-trips SnapshotMessage', () {
      final snap = SnapshotMessage(
        devices: [
          DeviceSyncSnapshot(
            deviceId: 'dev-1',
            name: 'Studio PC',
            platform: 'windows',
            appVersion: '1.0.0',
            link: DeviceLinkKind.ble,
            budproActive: false,
            btState: 'on',
            lastSeenAt: ts,
            stale: false,
          ),
          DeviceSyncSnapshot(
            deviceId: 'dev-2',
            name: 'iPad',
            platform: 'ios',
            appVersion: '1.0.0',
            link: DeviceLinkKind.none,
            budproActive: false,
            uhostAdvertSeenAt: ts,
            btState: 'on',
            lastSeenAt: ts,
            stale: true,
          ),
        ],
        holder: 'dev-1',
        holders: const ['dev-1'],
        derivedState: SharedDerivedState.held,
        at: ts,
      );
      final decoded = SyncMessage.decode(snap.encode()) as SnapshotMessage;
      expect(decoded.derivedState, SharedDerivedState.held);
      expect(decoded.holder, 'dev-1');
      expect(decoded.holders, ['dev-1']);
      expect(decoded.devices.length, 2);
      expect(decoded.devices[0], snap.devices[0]);
      expect(decoded.devices[1], snap.devices[1]);
    });

    test('round-trips RequestKeyboardMessage, PingMessage, PongMessage', () {
      final req = RequestKeyboardMessage(
        fromDeviceId: 'dev-2',
        fromDeviceName: 'iPad',
        at: ts,
      );
      final decodedReq =
          SyncMessage.decode(req.encode()) as RequestKeyboardMessage;
      expect(decodedReq.fromDeviceId, 'dev-2');
      expect(decodedReq.fromDeviceName, 'iPad');
      expect(decodedReq.at, ts);

      final ping = PingMessage(at: ts);
      expect((SyncMessage.decode(ping.encode()) as PingMessage).at, ts);

      final pong = PongMessage(at: ts);
      expect((SyncMessage.decode(pong.encode()) as PongMessage).at, ts);
    });

    test('take and releaseOnTake are optional, false when absent', () {
      final take = RequestKeyboardMessage(fromDeviceId: 'dev-2', take: true);
      expect(take.toJson()['take'], isTrue);
      expect(
        (SyncMessage.decode(take.encode()) as RequestKeyboardMessage).take,
        isTrue,
      );
      final plain = RequestKeyboardMessage(fromDeviceId: 'dev-2');
      expect(plain.toJson().containsKey('take'), isFalse);
      expect(
        (SyncMessage.decode(plain.encode()) as RequestKeyboardMessage).take,
        isFalse,
      );

      final status = StatusMessage(
        deviceId: 'dev-1',
        link: DeviceLinkKind.ble,
        budproActive: false,
        btState: 'on',
        at: ts,
        releaseOnTake: true,
      );
      expect(
        (SyncMessage.decode(status.encode()) as StatusMessage).releaseOnTake,
        isTrue,
      );
      final device = DeviceSyncSnapshot(
        deviceId: 'dev-1',
        name: 'PC',
        platform: 'windows',
        appVersion: '1.0.0',
        link: DeviceLinkKind.ble,
        budproActive: false,
        btState: 'on',
        lastSeenAt: ts,
        stale: false,
        releaseOnTake: true,
      );
      expect(DeviceSyncSnapshot.fromJson(device.toJson()), device);
      expect(
        DeviceSyncSnapshot.fromJson(
          {...device.toJson()}..remove('releaseOnTake'),
        ).releaseOnTake,
        isFalse,
      );
    });

    test('rejects version mismatch with isVersionMismatch=true', () {
      expect(
        () => SyncMessage.decode('{"v": 99, "type": "ping", "at": "2026-12-12T14:30:00Z"}'),
        throwsA(
          isA<SyncProtocolException>().having(
            (e) => e.isVersionMismatch,
            'isVersionMismatch',
            isTrue,
          ),
        ),
      );
    });

    test('rejects malformed JSON, unknown type, and missing fields', () {
      expect(
        () => SyncMessage.decode('not json'),
        throwsA(isA<SyncProtocolException>()),
      );
      expect(
        () => SyncMessage.decode('[]'),
        throwsA(isA<SyncProtocolException>()),
      );
      expect(
        () => SyncMessage.decode('{"v": 1, "type": "unknown_msg"}'),
        throwsA(isA<SyncProtocolException>()),
      );
      expect(
        () => SyncMessage.decode('{"v": 1, "type": "hello", "deviceId": "a"}'),
        throwsA(isA<SyncProtocolException>()),
      );
      expect(
        () => SyncMessage.decode(
          '{"v": 1, "type": "status", "deviceId": "a", "link": "usb", "btState": "on", "at": "2026-12-12T14:30:00Z"}',
        ),
        throwsA(isA<SyncProtocolException>()),
      );
    });
  });
}
