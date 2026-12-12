import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:midibt_poc1/sync/host_client.dart';
import 'package:midibt_poc1/sync/host_server.dart';
import 'package:midibt_poc1/sync/protocol.dart';

Future<T> _waitFor<T>(
  Stream<T> stream,
  bool Function(T value) predicate, {
  Duration timeout = const Duration(seconds: 5),
}) {
  return stream.firstWhere(predicate).timeout(timeout);
}

void main() {
  group('LAN sync host/client integration', () {
    test('holder change propagates across clients and forwards request_keyboard', () async {
      final server = SyncHostServer(
        stalenessCheckInterval: const Duration(milliseconds: 100),
      );
      final port = await server.start(
        port: 0,
        address: InternetAddress.loopbackIPv4,
      );
      final uri = Uri(scheme: 'ws', host: '127.0.0.1', port: port, path: '/ws');

      final clientA = SyncHostClient(
        heartbeatInterval: const Duration(seconds: 10),
        initialReconnectDelay: const Duration(milliseconds: 50),
      );
      final clientB = SyncHostClient(
        heartbeatInterval: const Duration(seconds: 10),
        initialReconnectDelay: const Duration(milliseconds: 50),
      );

      addTearDown(() async {
        await clientA.dispose();
        await clientB.dispose();
        await server.dispose();
      });

      clientA.updateIdentity(
        const HelloMessage(
          deviceId: 'pc',
          name: 'Studio PC',
          platform: 'windows',
          appVersion: '1.0.0',
        ),
      );
      clientB.updateIdentity(
        const HelloMessage(
          deviceId: 'ipad',
          name: 'iPad',
          platform: 'ios',
          appVersion: '1.0.0',
        ),
      );

      await clientA.setTarget(uri);
      await clientB.setTarget(uri);

      await _waitFor(
        clientB.states,
        (s) => s.isConnected && s.latestSnapshot?.devices.length == 2,
      );

      // Client A acquires the Uhost over BLE -> Client B sees holder = 'pc'.
      final bSeesPcHolding = _waitFor(
        clientB.states,
        (s) =>
            s.latestSnapshot?.derivedState == SharedDerivedState.held &&
            s.latestSnapshot?.holder == 'pc',
      );
      clientA.updateLocalStatus(
        StatusMessage(
          deviceId: 'pc',
          link: DeviceLinkKind.ble,
          budproActive: false,
          btState: 'on',
          at: DateTime.now().toUtc(),
        ),
      );
      final snapOnB = (await bSeesPcHolding).latestSnapshot!;
      expect(snapOnB.holder, 'pc');
      expect(snapOnB.deviceById('pc')!.name, 'Studio PC');

      // Client B requests the keyboard -> Client A (current holder) receives it.
      final aGetsRequest = clientA.keyboardRequests.first.timeout(
        const Duration(seconds: 3),
      );
      clientB.sendRequestKeyboard();
      final req = await aGetsRequest;
      expect(req.fromDeviceId, 'ipad');
      expect(req.fromDeviceName, 'iPad');
    });

    test('killed client turns stale after timeout', () async {
      final server = SyncHostServer(
        staleTimeout: const Duration(milliseconds: 250),
        stalenessCheckInterval: const Duration(milliseconds: 50),
      );
      final port = await server.start(
        port: 0,
        address: InternetAddress.loopbackIPv4,
      );
      final uri = Uri(scheme: 'ws', host: '127.0.0.1', port: port, path: '/ws');

      final observer = SyncHostClient(
        heartbeatInterval: const Duration(milliseconds: 80),
        initialReconnectDelay: const Duration(milliseconds: 50),
      );
      final dyingClient = SyncHostClient(
        heartbeatInterval: const Duration(seconds: 10),
        initialReconnectDelay: const Duration(milliseconds: 50),
      );

      addTearDown(() async {
        await observer.dispose();
        await dyingClient.dispose();
        await server.dispose();
      });

      observer.updateIdentity(
        const HelloMessage(
          deviceId: 'pc',
          name: 'Studio PC',
          platform: 'windows',
          appVersion: '1.0.0',
        ),
      );
      dyingClient.updateIdentity(
        const HelloMessage(
          deviceId: 'phone',
          name: 'Phone',
          platform: 'android',
          appVersion: '1.0.0',
        ),
      );

      await observer.setTarget(uri);
      await dyingClient.setTarget(uri);

      final observerSeesPhoneHolding = _waitFor(
        observer.states,
        (s) => s.latestSnapshot?.holder == 'phone',
      );
      dyingClient.updateLocalStatus(
        StatusMessage(
          deviceId: 'phone',
          link: DeviceLinkKind.ble,
          budproActive: false,
          btState: 'on',
          at: DateTime.now().toUtc(),
        ),
      );
      await observerSeesPhoneHolding;

      // Kill dyingClient -> observer should see it become stale and release hold.
      final observerSeesStale = _waitFor(
        observer.states,
        (s) =>
            s.latestSnapshot?.deviceById('phone')?.stale == true &&
            s.latestSnapshot?.holder == null,
      );
      await dyingClient.dispose();

      final staleSnap = (await observerSeesStale).latestSnapshot!;
      expect(staleSnap.deviceById('phone')!.stale, isTrue);
      expect(staleSnap.derivedState, SharedDerivedState.unknownHolderOrOff);
    });

    test('client survives a host restart and re-syncs status', () async {
      final server = SyncHostServer(
        stalenessCheckInterval: const Duration(milliseconds: 100),
      );
      final port = await server.start(
        port: 0,
        address: InternetAddress.loopbackIPv4,
      );
      final uri = Uri(scheme: 'ws', host: '127.0.0.1', port: port, path: '/ws');

      final client = SyncHostClient(
        heartbeatInterval: const Duration(seconds: 10),
        initialReconnectDelay: const Duration(milliseconds: 50),
        maxReconnectDelay: const Duration(milliseconds: 100),
      );

      addTearDown(() async {
        await client.dispose();
        await server.dispose();
      });

      client.updateIdentity(
        const HelloMessage(
          deviceId: 'mac',
          name: 'MacBook',
          platform: 'macos',
          appVersion: '1.0.0',
        ),
      );
      client.updateLocalStatus(
        StatusMessage(
          deviceId: 'mac',
          link: DeviceLinkKind.budpro,
          budproActive: true,
          btState: 'on',
          at: DateTime.now().toUtc(),
        ),
      );

      final initialSync = _waitFor(
        client.states,
        (s) => s.isConnected && s.latestSnapshot?.holder == 'mac',
      );
      await client.setTarget(uri);
      await initialSync;

      // Stop host -> client disconnects and clears shared snapshot.
      final disconnected = _waitFor(
        client.states,
        (s) =>
            s.connectionState == SyncConnectionState.disconnected &&
            s.latestSnapshot == null,
      );
      await server.stop();
      await disconnected;

      // Restart host on same port -> client automatically reconnects & re-sends state.
      final reconnected = _waitFor(
        client.states,
        (s) => s.isConnected && s.latestSnapshot?.holder == 'mac',
      );
      await server.start(port: port, address: InternetAddress.loopbackIPv4);
      final state = await reconnected;
      expect(state.latestSnapshot?.deviceById('mac')?.budproActive, isTrue);
    });
  });
}
