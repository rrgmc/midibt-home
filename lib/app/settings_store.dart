import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_settings.dart';
import '../detect/ble_signals.dart';

/// Persistence interface for [AppSettings].
abstract class SettingsStore {
  Future<AppSettings> load();
  Future<void> save(AppSettings settings);
}

/// In-memory [SettingsStore] for tests and ephemeral runs.
class InMemorySettingsStore implements SettingsStore {
  InMemorySettingsStore([this._settings = const AppSettings()]);

  AppSettings _settings;

  @override
  Future<AppSettings> load() async => _settings;

  @override
  Future<void> save(AppSettings settings) async {
    _settings = settings;
  }
}

/// Cross-platform [SettingsStore] backed by `shared_preferences`.
class SharedPreferencesSettingsStore implements SettingsStore {
  static const _kDeviceName = 'midibt.device_name';
  static const _kUhostNameMatch = 'midibt.uhost_name_match';
  static const _kRememberedUhostId = 'midibt.remembered_uhost_remote_id';
  static const _kListenToBudPro = 'midibt.listen_to_budpro';

  String _defaultDeviceName() {
    if (kIsWeb) return 'Web browser';
    try {
      final host = Platform.localHostname.trim();
      if (host.isNotEmpty) return host;
    } catch (_) {}
    return Platform.operatingSystem;
  }

  @override
  Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final storedName = prefs.getString(_kDeviceName);
    final storedMatch = prefs.getString(_kUhostNameMatch);
    final rememberedId = prefs.getString(_kRememberedUhostId);
    final listenToBudPro = prefs.getBool(_kListenToBudPro);

    return AppSettings(
      deviceName: (storedName != null && storedName.trim().isNotEmpty)
          ? storedName
          : _defaultDeviceName(),
      uhostNameMatch: (storedMatch != null && storedMatch.trim().isNotEmpty)
          ? storedMatch
          : kDefaultUhostName,
      rememberedUhostRemoteId:
          (rememberedId != null && rememberedId.trim().isNotEmpty)
          ? rememberedId
          : null,
      listenToBudPro: listenToBudPro ?? true,
    );
  }

  @override
  Future<void> save(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kDeviceName, settings.deviceName);
    await prefs.setString(_kUhostNameMatch, settings.uhostNameMatch);
    if (settings.rememberedUhostRemoteId == null ||
        settings.rememberedUhostRemoteId!.isEmpty) {
      await prefs.remove(_kRememberedUhostRemoteId);
    } else {
      await prefs.setString(
        _kRememberedUhostRemoteId,
        settings.rememberedUhostRemoteId!,
      );
    }
    await prefs.setBool(_kListenToBudPro, settings.listenToBudPro);
  }
}
