import 'package:flutter_test/flutter_test.dart';
import 'package:midibt_home/app/update_controller.dart';
import 'package:midibt_home/app/update_notice.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:update_check/update_check.dart';

const _update = Update(version: '9.0.0', url: 'https://e.com/r/v9.0.0');

/// A runner that answers [outcome] like `check` would, and records each call.
class _FakeRunner {
  _FakeRunner(this.outcome);

  Outcome outcome;
  final calls = <(Trigger, UpdateCheckState, String)>[];

  Future<CheckResult> call(
    UpdateCheckOptions options,
    UpdateCheckState state,
    Trigger trigger,
  ) async {
    calls.add((trigger, state, options.currentVersion));
    if (!isDue(state, DateTime.utc(2026, 12, 13), trigger)) {
      return CheckResult(const NotDue(), state);
    }
    final next = outcome is Failed
        ? state
        : state.copyWith(lastCheck: DateTime.utc(2026, 12, 13));
    return CheckResult(outcome, next);
  }
}

UpdateController _controller(
  _FakeRunner runner, {
  UpdateStateStore? store,
  bool autoCheck = true,
}) => UpdateController(
  store: store ?? InMemoryUpdateStateStore(),
  autoCheck: autoCheck,
  currentVersion: () async => '1.1.0',
  runner: runner.call,
);

void main() {
  test('the start-up check shows an update and saves last_check', () async {
    final store = InMemoryUpdateStateStore();
    final runner = _FakeRunner(const UpdateAvailable(_update));
    final c = _controller(runner, store: store);
    await c.start();
    expect(runner.calls.single.$1, Trigger.automatic);
    expect(runner.calls.single.$3, '1.1.0');
    expect(c.version, '1.1.0');
    expect(c.available?.version, '9.0.0');
    expect((await store.load()).lastCheck, isNotNull);
  });

  test('start runs the automatic check once', () async {
    final runner = _FakeRunner(const UpToDate());
    final c = _controller(runner);
    await Future.wait([c.start(), c.start()]);
    expect(runner.calls, hasLength(1));
  });

  test('no automatic check when autoCheck is off', () async {
    final runner = _FakeRunner(const UpdateAvailable(_update));
    final c = _controller(runner, autoCheck: false);
    await c.start();
    expect(runner.calls, isEmpty);
    expect(await c.checkNow(), ManualCheckResult.updateAvailable);
    expect(runner.calls.single.$1, Trigger.manual);
  });

  test('skip stores the version and hides the notice', () async {
    final store = InMemoryUpdateStateStore();
    final c = _controller(
      _FakeRunner(const UpdateAvailable(_update)),
      store: store,
    );
    await c.start();
    await c.skip();
    expect(c.available, isNull);
    expect((await store.load()).skippedVersion, '9.0.0');
  });

  test('later hides the notice without storing a skip', () async {
    final store = InMemoryUpdateStateStore();
    final c = _controller(
      _FakeRunner(const UpdateAvailable(_update)),
      store: store,
    );
    await c.start();
    c.later();
    expect(c.available, isNull);
    expect((await store.load()).skippedVersion, isNull);
  });

  test('a failed manual check reports failure and keeps the state', () async {
    final store = InMemoryUpdateStateStore();
    final c = _controller(
      _FakeRunner(const Failed(FetchError('offline'))),
      store: store,
      autoCheck: false,
    );
    expect(await c.checkNow(), ManualCheckResult.failed);
    expect((await store.load()).lastCheck, isNull);
  });

  test('turning checks off is saved and stops the automatic check', () async {
    final store = InMemoryUpdateStateStore();
    final runner = _FakeRunner(const UpToDate());
    await _controller(runner, store: store, autoCheck: false).setEnabled(false);
    expect((await store.load()).enabled, isFalse);
    await _controller(runner, store: store).start();
    expect(runner.calls.single.$2.enabled, isFalse);
  });

  test('shared preferences keep the state', () async {
    SharedPreferences.setMockInitialValues({});
    final store = SharedPreferencesUpdateStateStore();
    expect(await store.load(), const UpdateCheckState());
    final state = UpdateCheckState(
      enabled: false,
      lastCheck: DateTime.utc(2026, 12, 13, 10, 30),
      skippedVersion: '1.2.0',
    );
    await store.save(state);
    expect(await store.load(), state);
    await store.save(const UpdateCheckState());
    expect(await store.load(), const UpdateCheckState());
  });

  test('plain notes drop headings and turn list markers into bullets', () {
    expect(
      plainNotes('### Added\n\n- One.\n* Two.\nText'),
      '• One.\n• Two.\nText',
    );
  });

  test('the manifest URL is the release asset of this repository', () {
    expect(
      kUpdateManifestUrl,
      'https://github.com/rrgmc/midibt-home/releases/latest/download/update.json',
    );
  });
}
