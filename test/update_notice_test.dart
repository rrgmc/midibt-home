import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midibt_home/app/settings_store.dart';
import 'package:midibt_home/app/status_controller.dart';
import 'package:midibt_home/app/status_screen.dart';
import 'package:midibt_home/app/update_controller.dart';
import 'package:midibt_home/core/app_settings.dart';
import 'package:midibt_home/detect/fake_detectors.dart';
import 'package:update_check/update_check.dart';

void main() {
  testWidgets(
    'an update shows a notice that Skip hides, and Settings checks now',
    (tester) async {
      final now = DateTime(2026, 12, 13, 10);
      final rig = FakeHardwareRig(
        initialScenario: FakeScenario.uhostFree,
        clock: () => now,
      );
      final controller = StatusController(
        bleDetector: rig.ble,
        midiDetector: rig.midi,
        settingsStore: InMemorySettingsStore(const AppSettings()),
        ignoreAdapterOff: false,
        clock: () => now,
        enablePeriodicTimers: false,
      );
      var outcome = const UpdateAvailable(
        Update(
          version: '9.0.0',
          url: 'https://e.com/r/v9.0.0',
          notes: '### Added\n- Something new.',
        ),
      ) as Outcome;
      final store = InMemoryUpdateStateStore();
      final updates = UpdateController(
        store: store,
        currentVersion: () async => '1.1.0',
        runner: (options, state, trigger) async => CheckResult(outcome, state),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: StatusScreen(
            controller: controller,
            updateController: updates,
            fakeRig: rig,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('MIDIBT Home 9.0.0 is available'), findsOneWidget);
      expect(find.text('• Something new.'), findsOneWidget);
      await tester.tap(find.text('Skip this version'));
      await tester.pumpAndSettle();
      expect(find.text('MIDIBT Home 9.0.0 is available'), findsNothing);
      expect((await store.load()).skippedVersion, '9.0.0');

      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.dragUntilVisible(
        find.text('Check now'),
        find.byType(ListView),
        const Offset(0, -300),
      );
      await tester.ensureVisible(find.text('Check now'));
    await tester.pumpAndSettle();
    expect(find.text('Version 1.1.0'), findsOneWidget);
      outcome = const UpToDate();
      await tester.tap(find.text('Check now'));
      await tester.pumpAndSettle();
      expect(find.text('You have the latest version.'), findsOneWidget);
    },
  );
}
