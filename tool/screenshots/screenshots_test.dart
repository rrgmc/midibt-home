// Renders the README screenshots into docs/screenshots/ from fake hardware
// and a loopback LAN peer, so they show no real device names or addresses.
//
//   flutter test --update-goldens tool/screenshots
//
// Not under test/, so `flutter test` and CI do not run it.
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midibt_home/app/app_theme.dart';
import 'package:midibt_home/app/host_shell.dart';
import 'package:midibt_home/app/settings_store.dart';
import 'package:midibt_home/app/status_controller.dart';
import 'package:midibt_home/app/status_screen.dart';
import 'package:midibt_home/connect/fake_connection_manager.dart';
import 'package:midibt_home/core/app_settings.dart';
import 'package:midibt_home/detect/fake_detectors.dart';
import 'package:midibt_home/sync/discovery.dart';
import 'package:midibt_home/sync/host_client.dart';
import 'package:midibt_home/sync/protocol.dart';
import 'package:midibt_home/sync/sync_coordinator.dart';

const _logicalSize = Size(440, 900);
const _pixelRatio = 2.0;

/// Roboto and Material Icons ship with the Flutter SDK; tests otherwise draw
/// every glyph as a box.
Future<void> _loadFonts() async {
  final root =
      Platform.environment['FLUTTER_ROOT'] ??
      File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path;
  final dir = '$root/bin/cache/artifacts/material_fonts';
  Future<ByteData> read(String name) async =>
      ByteData.sublistView(await File('$dir/$name').readAsBytes());

  final roboto = FontLoader('Roboto');
  for (final weight in ['regular', 'medium', 'bold']) {
    roboto.addFont(read('roboto-$weight.ttf'));
  }
  await roboto.load();
  await (FontLoader('MaterialIcons')..addFont(read('materialicons-regular.otf'))).load();
}

Future<void> _waitUntil(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('screenshot state not reached');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

/// This device ("Studio PC") hosts LAN sync; "Phone" joins it over loopback.
/// The help text follows the OS that runs the script, so run it on Windows.
Future<(StatusController, SyncHostClient)> _pumpWithPeer(
  WidgetTester tester,
  FakeScenario localScenario, {
  bool releaseOnTake = false,
}) async {
  tester.view.physicalSize = _logicalSize * _pixelRatio;
  tester.view.devicePixelRatio = _pixelRatio;
  addTearDown(tester.view.reset);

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
      AppSettings(
        deviceId: 'pc',
        deviceName: 'Studio PC',
        syncEnabled: true,
        hostMode: true,
        releaseOnTake: releaseOnTake,
      ),
    ),
    syncCoordinator: sync,
    hostShell: NoopHostShell(),
    connectionManager: FakeConnectionManager(rig: rig),
    ignoreAdapterOff: false,
    enablePeriodicTimers: false,
  );
  final peer = SyncHostClient(
    initialReconnectDelay: const Duration(milliseconds: 50),
  );
  addTearDown(() async {
    await tester.runAsync(() async {
      await tester.pumpWidget(const SizedBox());
      await peer.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    rig.dispose();
  });

  await tester.runAsync(() async {
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(),
        home: StatusScreen(controller: controller),
      ),
    );
    await _waitUntil(() => sync.state.hostPort != null);
    peer.updateIdentity(
      const HelloMessage(
        deviceId: 'phone',
        name: 'Phone',
        platform: 'android',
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
  return (controller, peer);
}

StatusMessage _peerStatus(DeviceLinkKind link, {bool releaseOnTake = false}) =>
    StatusMessage(
      deviceId: 'phone',
      link: link,
      budproActive: false,
      btState: 'on',
      at: DateTime.now().toUtc(),
      releaseOnTake: releaseOnTake,
    );

Future<void> _shoot(WidgetTester tester, String name) async {
  await tester.pump();
  debugDisableShadows = false;
  try {
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../../docs/screenshots/$name.png'),
    );
  } finally {
    debugDisableShadows = true;
  }
}

void main() {
  setUpAll(_loadFonts);

  testWidgets('free', (tester) async {
    final (_, peer) = await _pumpWithPeer(
      tester,
      FakeScenario.uhostFree,
    );
    await tester.runAsync(() async {
      peer.updateLocalStatus(_peerStatus(DeviceLinkKind.none));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await _shoot(tester, 'free');
  });

  testWidgets('held here', (tester) async {
    final (controller, peer) = await _pumpWithPeer(
      tester,
      FakeScenario.uhostConnectedHere,
    );
    await tester.runAsync(() async {
      peer.updateLocalStatus(_peerStatus(DeviceLinkKind.none));
      await _waitUntil(
        () => controller.syncState.latestSnapshot?.holder == 'pc',
      );
    });
    await _shoot(tester, 'held-here');
  });

  testWidgets('taken elsewhere', (tester) async {
    final (controller, peer) = await _pumpWithPeer(
      tester,
      FakeScenario.takenOrOff,
    );
    await tester.runAsync(() async {
      peer.updateLocalStatus(
        _peerStatus(DeviceLinkKind.ble, releaseOnTake: true),
      );
      await _waitUntil(() => controller.canTakeKeyboard);
    });
    await _shoot(tester, 'taken');
  });

  testWidgets('request received', (tester) async {
    final (controller, peer) = await _pumpWithPeer(
      tester,
      FakeScenario.uhostConnectedHere,
    );
    await tester.runAsync(() async {
      peer.updateLocalStatus(_peerStatus(DeviceLinkKind.none));
      await _waitUntil(
        () => controller.syncState.latestSnapshot?.holder == 'pc',
      );
      peer.sendRequestKeyboard();
      await _waitUntil(() => controller.incomingRequest != null);
    });
    await _shoot(tester, 'request');
  });
}
