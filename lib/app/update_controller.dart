import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:update_check/update_check.dart';

/// The release manifest this app reads (personal-ai-rules attaches it to each release).
final String kUpdateManifestUrl = manifestUrl('rrgmc', 'midibt-home');

/// Persists the update check's state between runs.
abstract class UpdateStateStore {
  Future<UpdateCheckState> load();
  Future<void> save(UpdateCheckState state);
}

/// In-memory [UpdateStateStore] for tests and `--fake` runs.
class InMemoryUpdateStateStore implements UpdateStateStore {
  InMemoryUpdateStateStore([this._state = const UpdateCheckState()]);

  UpdateCheckState _state;

  @override
  Future<UpdateCheckState> load() async => _state;

  @override
  Future<void> save(UpdateCheckState state) async => _state = state;
}

/// [UpdateStateStore] backed by `shared_preferences`.
class SharedPreferencesUpdateStateStore implements UpdateStateStore {
  static const _kEnabled = 'midibt.update.enabled';
  static const _kLastCheck = 'midibt.update.last_check';
  static const _kSkippedVersion = 'midibt.update.skipped_version';

  @override
  Future<UpdateCheckState> load() async {
    final prefs = await SharedPreferences.getInstance();
    final last = prefs.getString(_kLastCheck);
    final skipped = prefs.getString(_kSkippedVersion);
    return UpdateCheckState(
      enabled: prefs.getBool(_kEnabled) ?? true,
      lastCheck: last == null ? null : DateTime.tryParse(last),
      skippedVersion: (skipped == null || skipped.isEmpty) ? null : skipped,
    );
  }

  @override
  Future<void> save(UpdateCheckState state) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kEnabled, state.enabled);
    final last = state.lastCheck;
    if (last == null) {
      await prefs.remove(_kLastCheck);
    } else {
      await prefs.setString(_kLastCheck, last.toUtc().toIso8601String());
    }
    final skipped = state.skippedVersion;
    if (skipped == null || skipped.isEmpty) {
      await prefs.remove(_kSkippedVersion);
    } else {
      await prefs.setString(_kSkippedVersion, skipped);
    }
  }
}

/// How a check the user asked for ended, for the settings screen.
enum ManualCheckResult { updateAvailable, upToDate, failed }

/// Signature of `check` from `package:update_check`, replaceable in tests.
typedef UpdateCheckRunner = Future<CheckResult> Function(
  UpdateCheckOptions options,
  UpdateCheckState state,
  Trigger trigger,
);

Future<CheckResult> _defaultRunner(
  UpdateCheckOptions options,
  UpdateCheckState state,
  Trigger trigger,
) => check(options, state, trigger);

Future<String> _platformVersion() async =>
    (await PackageInfo.fromPlatform()).version;

/// Checks for a newer release of this app at start-up (at most once a day) and on request.
/// Notify-only: it never downloads anything; the status screen offers the download link.
class UpdateController extends ChangeNotifier {
  UpdateController({
    required this._store,
    this.autoCheck = true,
    String? manifestUrl,
    Future<String> Function()? currentVersion,
    UpdateCheckRunner? runner,
  }) : _manifestUrl = manifestUrl ?? kUpdateManifestUrl,
       _currentVersion = currentVersion ?? _platformVersion,
       _runner = runner ?? _defaultRunner;

  final UpdateStateStore _store;
  final String _manifestUrl;
  final Future<String> Function() _currentVersion;
  final UpdateCheckRunner _runner;

  /// Runs the automatic check from [start]; off for `--fake` runs.
  final bool autoCheck;

  UpdateCheckState _state = const UpdateCheckState();
  String? _version;
  Update? _available;
  bool _checking = false;
  Future<void>? _started;

  /// Whether automatic checks are on (a setting; manual checks always run).
  bool get enabled => _state.enabled;

  /// This app's version, once [start] has read it.
  String? get version => _version;

  /// A newer release to tell the user about, until they skip it or say later.
  Update? get available => _available;

  /// Whether a check is running.
  bool get checking => _checking;

  /// Loads the state and runs the automatic check (once).
  Future<void> start() => _started ??= _start();

  Future<void> _start() async {
    try {
      _state = await _store.load();
      _version = await _currentVersion();
    } catch (e) {
      developer.log('update check setup failed: $e', name: 'midibt.update');
      return;
    }
    notifyListeners();
    if (autoCheck) await _run(Trigger.automatic);
  }

  /// A check the user asked for: ignores the daily limit, the off switch and a skipped version.
  Future<ManualCheckResult> checkNow() async {
    await start();
    final outcome = await _run(Trigger.manual);
    return switch (outcome) {
      UpdateAvailable() => ManualCheckResult.updateAvailable,
      UpToDate() => ManualCheckResult.upToDate,
      _ => ManualCheckResult.failed,
    };
  }

  /// Turns automatic checks on or off.
  Future<void> setEnabled(bool enabled) async {
    await start();
    if (enabled == _state.enabled) return;
    _state = UpdateCheckState(
      enabled: enabled,
      lastCheck: _state.lastCheck,
      skippedVersion: _state.skippedVersion,
    );
    notifyListeners();
    await _save();
  }

  /// Hides the notice until a version newer than the one shown is out.
  Future<void> skip() async {
    final update = _available;
    if (update == null) return;
    _available = null;
    _state = _state.copyWith(skippedVersion: update.version);
    notifyListeners();
    await _save();
  }

  /// Hides the notice until the next start.
  void later() {
    if (_available == null) return;
    _available = null;
    notifyListeners();
  }

  Future<Outcome?> _run(Trigger trigger) async {
    final version = _version;
    if (version == null || _checking) return null;
    _checking = true;
    notifyListeners();
    try {
      final result = await _runner(
        UpdateCheckOptions(
          appName: 'midibt-home',
          currentVersion: version,
          manifestUrl: _manifestUrl,
        ),
        _state,
        trigger,
      );
      if (result.state != _state) {
        _state = result.state;
        await _save();
      }
      final outcome = result.outcome;
      switch (outcome) {
        case UpdateAvailable(:final update):
          _available = update;
        case UpToDate():
          if (trigger == Trigger.manual) _available = null;
        case NotDue() || Failed():
          break;
      }
      return outcome;
    } finally {
      _checking = false;
      notifyListeners();
    }
  }

  Future<void> _save() async {
    try {
      await _store.save(_state);
    } catch (e) {
      developer.log(
        'saving the update state failed: $e',
        name: 'midibt.update',
      );
    }
  }
}
