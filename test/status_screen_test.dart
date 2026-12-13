import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midibt_home/app/settings_store.dart';
import 'package:midibt_home/app/status_controller.dart';
import 'package:midibt_home/app/status_screen.dart';
import 'package:midibt_home/connect/fake_connection_manager.dart';
import 'package:midibt_home/core/app_settings.dart';
import 'package:midibt_home/detect/fake_detectors.dart';
import 'package:midibt_home/detect/midi_signals.dart';
import 'package:midibt_home/sync/discovery.dart';
import 'package:midibt_home/sync/sync_coordinator.dart';

void main() {
  testWidgets('StatusScreen renders derived states and switches fake scenarios', (
    tester,
  ) async {
    final now = DateTime(2026, 12, 12, 10, 0, 0);
    final rig = FakeHardwareRig(
      initialScenario: FakeScenario.uhostFree,
      clock: () => now,
    );
    final controller = StatusController(
      bleDetector: rig.ble,
      midiDetector: rig.midi,
      settingsStore: InMemorySettingsStore(
        const AppSettings(deviceName: 'Test Desk'),
      ),
      ignoreAdapterOff: false,
      clock: () => now,
      enablePeriodicTimers: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: StatusScreen(controller: controller, fakeRig: rig),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('MIDIBT Home'), findsOneWidget);
    expect(find.text('FAKE'), findsOneWidget);
    expect(find.text('Free'), findsOneWidget);
    expect(find.textContaining('This device: Test Desk'), findsOneWidget);

    Future<void> selectScenario(String label) async {
      final chip = find.text(label);
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();
    }

    await selectScenario('Uhost (Bluetooth)');
    expect(find.text('This device has it (Bluetooth)'), findsOneWidget);
    expect(find.text('Test Desk'), findsOneWidget);
    expect(find.text('How to free it'), findsOneWidget);

    await selectScenario('Bud Pro (active)');
    expect(find.text('This device has it (Bud Pro)'), findsOneWidget);
    expect(find.text('Test Desk'), findsOneWidget);

    await selectScenario('Taken / off');
    expect(find.text('Taken by an unknown device, or off'), findsOneWidget);
    expect(find.text('Test Desk'), findsNothing);

    await selectScenario('Bluetooth off');
    expect(find.text('Unknown'), findsOneWidget);
    expect(find.text('Bluetooth is turned off.'), findsOneWidget);
  });

  testWidgets('SettingsScreen updates device name and Uhost match', (
    tester,
  ) async {
    final now = DateTime(2026, 12, 12, 10, 0, 0);
    final rig = FakeHardwareRig(
      initialScenario: FakeScenario.uhostFree,
      clock: () => now,
    );
    final store = InMemorySettingsStore(
      const AppSettings(deviceName: 'Old Name'),
    );
    final controller = StatusController(
      bleDetector: rig.ble,
      midiDetector: rig.midi,
      settingsStore: store,
      ignoreAdapterOff: false,
      clock: () => now,
      enablePeriodicTimers: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: StatusScreen(controller: controller, fakeRig: rig),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();

    expect(find.text('Settings'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, 'Device name'),
      'Studio Laptop',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(find.textContaining('This device: Studio Laptop'), findsOneWidget);
    final saved = await store.load();
    expect(saved.deviceName, 'Studio Laptop');
    expect(saved.budProNameMatch, kDefaultBudProName);
    expect(rig.midi.current.budProNameMatch, kDefaultBudProName);

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Bud Pro name match'),
      'Acme Dongle',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect((await store.load()).budProNameMatch, 'Acme Dongle');
    expect(rig.midi.current.budProNameMatch, 'Acme Dongle');
  });

  testWidgets('Opening and closing Raw signals keeps detectors alive', (
    tester,
  ) async {
    final now = DateTime(2026, 12, 12, 10, 0, 0);
    final rig = FakeHardwareRig(
      initialScenario: FakeScenario.uhostConnectedHere,
      clock: () => now,
    );
    final controller = StatusController(
      bleDetector: rig.ble,
      midiDetector: rig.midi,
      settingsStore: InMemorySettingsStore(),
      ignoreAdapterOff: false,
      clock: () => now,
      enablePeriodicTimers: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: StatusScreen(controller: controller, fakeRig: rig),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Raw signals'));
    await tester.pumpAndSettle();
    expect(find.text('MIDIBT Home — Phase 1 Spike'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('This device has it (Bluetooth)'), findsOneWidget);

    // Detectors should still work after popping SpikeScreen.
    rig.applyScenario(FakeScenario.uhostFree);
    await tester.pumpAndSettle();
    expect(find.text('Free'), findsOneWidget);
  });

  testWidgets('StatusScreen shows Shared status unavailable when offline', (
    tester,
  ) async {
    final now = DateTime(2026, 12, 12, 10, 0, 0);
    final rig = FakeHardwareRig(
      initialScenario: FakeScenario.uhostFree,
      clock: () => now,
    );
    final sync = SyncCoordinator(
      announcer: NoopSyncAnnouncer(),
      discovery: NoopSyncDiscovery(),
      clock: () => now,
    );
    final controller = StatusController(
      bleDetector: rig.ble,
      midiDetector: rig.midi,
      settingsStore: InMemorySettingsStore(
        const AppSettings(
          deviceId: 'client-1',
          deviceName: 'Test Tablet',
          syncEnabled: true,
          hostMode: false,
        ),
      ),
      syncCoordinator: sync,
      ignoreAdapterOff: false,
      clock: () => now,
      enablePeriodicTimers: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: StatusScreen(controller: controller, fakeRig: rig),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Free'), findsOneWidget);
    expect(find.text('Devices on LAN'), findsOneWidget);
    expect(find.textContaining('Shared status unavailable'), findsOneWidget);
  });

  testWidgets('Connect and Release buttons hand the Uhost over on a tap', (
    tester,
  ) async {
    final now = DateTime(2026, 12, 12, 10, 0, 0);
    final rig = FakeHardwareRig(
      initialScenario: FakeScenario.uhostFree,
      clock: () => now,
    );
    final manager = FakeConnectionManager(rig: rig, delay: Duration.zero);
    final controller = StatusController(
      bleDetector: rig.ble,
      midiDetector: rig.midi,
      settingsStore: InMemorySettingsStore(
        const AppSettings(deviceName: 'Test Desk'),
      ),
      connectionManager: manager,
      ignoreAdapterOff: false,
      clock: () => now,
      enablePeriodicTimers: false,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: StatusScreen(controller: controller, fakeRig: rig),
      ),
    );
    await tester.pumpAndSettle();
    expect(manager.calls, isEmpty, reason: 'nothing connects on start');

    final connect = find.byKey(const ValueKey('connection-connect'));
    expect(connect, findsOneWidget);
    // The wording depends on the host OS the test runs on.
    expect(find.textContaining('Tap Connect'), findsOneWidget);
    expect(find.byKey(const ValueKey('connection-release')), findsNothing);
    await tester.tap(connect);
    await tester.pumpAndSettle();
    expect(find.text('This device has it (Bluetooth)'), findsOneWidget);

    final release = find.byKey(const ValueKey('connection-release'));
    expect(release, findsOneWidget);
    expect(find.textContaining('Tap Release so another'), findsOneWidget);
    expect(connect, findsNothing);
    await tester.tap(release);
    await tester.pumpAndSettle();
    expect(find.text('Free'), findsOneWidget);

    // Forget asks first; Cancel leaves it alone.
    final forget = find.byKey(const ValueKey('connection-forget'));
    await tester.ensureVisible(forget);
    await tester.tap(forget);
    await tester.pumpAndSettle();
    expect(find.text('Forget WIDI Uhost?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(manager.calls, ['connect', 'release']);
  });
}
