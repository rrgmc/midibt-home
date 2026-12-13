import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midibt_home/app/host_shell.dart';
import 'package:midibt_home/app/settings_store.dart';
import 'package:midibt_home/app/status_controller.dart';
import 'package:midibt_home/app/status_screen.dart';
import 'package:midibt_home/core/app_settings.dart';
import 'package:midibt_home/core/handover.dart';
import 'package:midibt_home/detect/fake_detectors.dart';
import 'package:midibt_home/sync/discovery.dart';
import 'package:midibt_home/sync/host_client.dart';
import 'package:midibt_home/sync/protocol.dart';
import 'package:midibt_home/sync/sync_coordinator.dart';

Future<void> _waitUntil(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('Condition not met within $timeout');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

DeviceSyncSnapshot _device(String name, DeviceLinkKind link) =>
    DeviceSyncSnapshot(
      deviceId: name.toLowerCase(),
      name: name,
      platform: 'ios',
      appVersion: '1.0.0',
      link: link,
      budproActive: false,
      btState: 'on',
      lastSeenAt: DateTime.utc(2026, 12, 12),
      stale: false,
    );

void main() {
  group('handover steps', () {
    test('Bud Pro holder is told to unplug it, on every platform', () {
      for (final platform in ['windows', 'android', 'ios', 'macos']) {
        final steps = holderReleaseSteps(
          link: DeviceLinkKind.budpro,
          platform: platform,
        );
        expect(steps.first, contains('Unplug the WIDI Bud Pro'));
      }
    });

    test('Bluetooth holder steps follow the platform', () {
      expect(
        holderReleaseSteps(link: DeviceLinkKind.ble, platform: 'windows').first,
        contains('Win + A'),
      );
      expect(
        holderReleaseSteps(link: DeviceLinkKind.ble, platform: 'macos'),
        contains(contains('Audio MIDI Setup')),
      );
      expect(
        holderReleaseSteps(link: DeviceLinkKind.ble, platform: 'ios'),
        contains(contains('reconnects automatically')),
      );
      expect(
        holderReleaseSteps(link: DeviceLinkKind.ble, platform: 'linux').first,
        'Turn off Bluetooth on this device.',
      );
    });

    test('a holder with the Release button is told to tap it first', () {
      for (final platform in ['android', 'ios', 'macos']) {
        expect(
          holderReleaseSteps(
            link: DeviceLinkKind.ble,
            platform: platform,
            canRelease: true,
          ).first,
          'Tap Release.',
        );
      }
      // Release never frees a Bud Pro link: unplugging does.
      expect(
        holderReleaseSteps(
          link: DeviceLinkKind.budpro,
          platform: 'android',
          canRelease: true,
        ).first,
        contains('Unplug the WIDI Bud Pro'),
      );
    });

    test('a holder with Forget but no Release is told to tap Forget', () {
      expect(
        holderReleaseSteps(
          link: DeviceLinkKind.ble,
          platform: 'windows',
          canForget: true,
        ).first,
        startsWith('Tap Forget'),
      );
      expect(
        holderReleaseSteps(
          link: DeviceLinkKind.ble,
          platform: 'android',
          canRelease: true,
          canForget: true,
        ).first,
        'Tap Release.',
      );
    });

    test('requester steps say to tap Connect when this device can', () {
      expect(
        requesterSteps(
          holder: _device('PC', DeviceLinkKind.ble),
          canConnect: true,
        ).last,
        contains('tap Connect'),
      );
    });

    test('requester steps name the holder and its link', () {
      expect(
        requesterSteps(holder: _device('iPad', DeviceLinkKind.ble)).first,
        'Ask iPad to turn off Bluetooth or disconnect in its music app.',
      );
      expect(
        requesterSteps(holder: _device('Phone', DeviceLinkKind.budpro)).first,
        'Ask Phone to unplug its WIDI Bud Pro.',
      );
      expect(
        requesterSteps(holder: null).first,
        'Ask the device that holds it to release the WIDI Uhost.',
      );
    });
  });

  group('StatusController handover over LAN sync', () {
    late FakeHardwareRig rig;
    late SyncCoordinator sync;
    late NoopHostShell shell;
    late StatusController controller;
    late SyncHostClient peer;

    Future<void> startHostWithPeer(FakeScenario localScenario) async {
      rig = FakeHardwareRig(initialScenario: localScenario);
      sync = SyncCoordinator(
        announcer: NoopSyncAnnouncer(),
        discovery: NoopSyncDiscovery(),
        hostBindAddress: InternetAddress.loopbackIPv4,
        forceEphemeralHostPort: true,
      );
      shell = NoopHostShell();
      controller = StatusController(
        bleDetector: rig.ble,
        midiDetector: rig.midi,
        settingsStore: InMemorySettingsStore(
          const AppSettings(
            deviceId: 'pc',
            deviceName: 'Studio PC',
            syncEnabled: true,
            hostMode: true,
          ),
        ),
        syncCoordinator: sync,
        hostShell: shell,
        ignoreAdapterOff: false,
        enablePeriodicTimers: false,
      );
      await controller.start();

      peer = SyncHostClient(initialReconnectDelay: const Duration(milliseconds: 50));
      peer.updateIdentity(
        const HelloMessage(
          deviceId: 'ipad',
          name: 'iPad',
          platform: 'ios',
          appVersion: '1.0.0',
        ),
      );
      await peer.setTarget(
        Uri(
          scheme: 'ws',
          host: '127.0.0.1',
          port: sync.state.hostPort,
          path: '/ws',
        ),
      );
      await _waitUntil(() => controller.syncDevices.length == 2);
    }

    tearDown(() async {
      await peer.dispose();
      controller.dispose();
      rig.dispose();
    });

    test('holder gets the request, a notification, and loses it on release', () async {
      await startHostWithPeer(FakeScenario.uhostConnectedHere);
      await _waitUntil(
        () => sync.state.latestSnapshot?.holder == 'pc',
      );

      peer.sendRequestKeyboard();
      await _waitUntil(() => controller.incomingRequest != null);

      expect(controller.incomingRequest!.fromDeviceName, 'iPad');
      expect(shell.notifications, hasLength(1));
      expect(shell.notifications.single.title, 'iPad wants the keyboard');
      expect(shell.notifications.single.body, isNotEmpty);

      // Releasing the Uhost answers the request.
      rig.applyScenario(FakeScenario.uhostFree);
      await _waitUntil(() => controller.incomingRequest == null);
    });

    test('requester sends to the holder and learns when it is free', () async {
      await startHostWithPeer(FakeScenario.takenOrOff);

      final peerRequests = <RequestKeyboardMessage>[];
      final sub = peer.keyboardRequests.listen(peerRequests.add);
      addTearDown(sub.cancel);

      expect(controller.canRequestKeyboard, isFalse);

      peer.updateLocalStatus(
        StatusMessage(
          deviceId: 'ipad',
          link: DeviceLinkKind.ble,
          budproActive: false,
          btState: 'on',
          at: DateTime.now().toUtc(),
        ),
      );
      await _waitUntil(() => controller.canRequestKeyboard);
      expect(controller.remoteHolders.single.name, 'iPad');

      expect(controller.requestKeyboard(), isTrue);
      expect(controller.outgoingRequest!.holderNames, ['iPad']);
      // A second tap inside the cooldown does not send again.
      expect(controller.requestKeyboard(), isFalse);

      await _waitUntil(() => peerRequests.isNotEmpty);
      expect(peerRequests.single.fromDeviceId, 'pc');
      expect(peerRequests.single.fromDeviceName, 'Studio PC');

      final outcome = controller.outgoingOutcomes.first;
      peer.updateLocalStatus(
        StatusMessage(
          deviceId: 'ipad',
          link: DeviceLinkKind.none,
          budproActive: false,
          uhostAdvertSeenAt: DateTime.now().toUtc(),
          btState: 'on',
          at: DateTime.now().toUtc(),
        ),
      );
      expect(
        await outcome.timeout(const Duration(seconds: 5)),
        OutgoingRequestOutcome.nowFree,
      );
      expect(controller.outgoingRequest, isNull);
    });
  });

  group('StatusScreen handover UI', () {
    Future<(StatusController, SyncHostClient)> pumpWithPeer(
      WidgetTester tester,
      FakeScenario localScenario,
    ) async {
      final rig = FakeHardwareRig(initialScenario: localScenario);
      final sync = SyncCoordinator(
        announcer: NoopSyncAnnouncer(),
        discovery: NoopSyncDiscovery(),
        hostBindAddress: InternetAddress.loopbackIPv4,
        forceEphemeralHostPort: true,
      );
      final controller = StatusController(
        bleDetector: rig.ble,
        midiDetector: rig.midi,
        settingsStore: InMemorySettingsStore(
          const AppSettings(
            deviceId: 'pc',
            deviceName: 'Studio PC',
            syncEnabled: true,
            hostMode: true,
          ),
        ),
        syncCoordinator: sync,
        hostShell: NoopHostShell(),
        ignoreAdapterOff: false,
        enablePeriodicTimers: false,
      );
      final peer = SyncHostClient(
        initialReconnectDelay: const Duration(milliseconds: 50),
      );
      addTearDown(() async {
        // Unmount with real timers: closing the host's sockets starts timers.
        await tester.runAsync(() async {
          await tester.pumpWidget(const SizedBox());
          await peer.dispose();
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        rig.dispose();
      });

      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(home: StatusScreen(controller: controller)),
        );
        await _waitUntil(() => sync.state.hostPort != null);
        peer.updateIdentity(
          const HelloMessage(
            deviceId: 'ipad',
            name: 'iPad',
            platform: 'ios',
            appVersion: '1.0.0',
          ),
        );
        await peer.setTarget(
          Uri(
            scheme: 'ws',
            host: '127.0.0.1',
            port: sync.state.hostPort,
            path: '/ws',
          ),
        );
        await _waitUntil(() => controller.syncDevices.length == 2);
      });
      await tester.pump();
      return (controller, peer);
    }

    testWidgets('holder sees the request card and can dismiss it', (
      tester,
    ) async {
      final (controller, peer) = await pumpWithPeer(
        tester,
        FakeScenario.uhostConnectedHere,
      );
      await tester.runAsync(() async {
        await _waitUntil(
          () => controller.syncState.latestSnapshot?.holder == 'pc',
        );
        peer.sendRequestKeyboard();
        await _waitUntil(() => controller.incomingRequest != null);
      });
      await tester.pump();

      expect(find.text('iPad wants the keyboard'), findsOneWidget);
      expect(find.textContaining('Force Peripheral'), findsWidgets);

      await tester.tap(find.text('Dismiss'));
      await tester.pump();
      expect(find.text('iPad wants the keyboard'), findsNothing);
    });

    testWidgets('requester taps Request keyboard and sees the steps', (
      tester,
    ) async {
      final (controller, peer) = await pumpWithPeer(
        tester,
        FakeScenario.takenOrOff,
      );
      await tester.runAsync(() async {
        peer.updateLocalStatus(
          StatusMessage(
            deviceId: 'ipad',
            link: DeviceLinkKind.ble,
            budproActive: false,
            btState: 'on',
            at: DateTime.now().toUtc(),
          ),
        );
        await _waitUntil(() => controller.canRequestKeyboard);
      });
      await tester.pump();

      expect(find.text('Taken by iPad'), findsOneWidget);
      await tester.tap(find.text('Request keyboard from iPad'));
      await tester.pump();

      expect(find.textContaining('Asked iPad at'), findsOneWidget);
      expect(
        find.text('Ask iPad to turn off Bluetooth or disconnect in its music app.'),
        findsOneWidget,
      );
      expect(find.text('Request sent'), findsOneWidget);
    });
  });
}
