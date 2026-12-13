import 'dart:io' show Platform;
import 'dart:math';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_settings.dart';
import '../detect/ble_signals.dart';
import '../detect/midi_signals.dart';
import '../platform/android/android_device_info.dart';
import '../platform/ios/ios_device_info.dart';
import '../sync/protocol.dart';

/// Persistence interface for [AppSettings].
abstract class SettingsStore {
  Future<AppSettings> load();
  Future<void> save(AppSettings settings);
}

/// Generates a compact random device identifier (16 lowercase hex characters).
String generateDeviceId() {
  final rng = Random.secure();
  final buffer = StringBuffer();
  for (var i = 0; i < 16; i++) {
    buffer.write(rng.nextInt(16).toRadixString(16));
  }
  return buffer.toString();
}

/// In-memory [SettingsStore] for tests and ephemeral runs.
class InMemorySettingsStore implements SettingsStore {
  InMemorySettingsStore([AppSettings settings = const AppSettings()])
    : _settings = settings.deviceId.isEmpty
          ? settings.copyWith(deviceId: 'local-test-device')
          : settings;

  AppSettings _settings;

  @override
  Future<AppSettings> load() async => _settings;

  @override
  Future<void> save(AppSettings settings) async {
    _settings = settings;
  }
}

/// Normalizes `Platform.localHostname` for use as a default device name.
///
/// Strips trailing `.local` (common on macOS) and returns `null` for loopback
/// placeholders such as `"localhost"` (which Android and iOS return).
@visibleForTesting
String? sanitizeDefaultHostname(String? raw) {
  if (raw == null) return null;
  var name = raw.trim();
  if (name.isEmpty) return null;
  if (name.toLowerCase().endsWith('.local')) {
    name = name.substring(0, name.length - '.local'.length).trim();
  }
  if (name.isEmpty) return null;
  final lower = name.toLowerCase();
  if (lower == 'localhost' ||
      lower == 'localhost.localdomain' ||
      lower == '127.0.0.1' ||
      lower == '::1') {
    return null;
  }
  return name;
}

/// Cross-platform [SettingsStore] backed by `shared_preferences`.
class SharedPreferencesSettingsStore implements SettingsStore {
  static const _kDeviceId = 'midibt.device_id';
  static const _kDeviceName = 'midibt.device_name';
  static const _kUhostNameMatch = 'midibt.uhost_name_match';
  static const _kBudProNameMatch = 'midibt.budpro_name_match';
  static const _kRememberedUhostId = 'midibt.remembered_uhost_remote_id';
  static const _kListenToBudPro = 'midibt.listen_to_budpro';
  static const _kSyncEnabled = 'midibt.sync_enabled';
  static const _kHostMode = 'midibt.host_mode';
  static const _kSyncPort = 'midibt.sync_port';
  static const _kManualHostAddress = 'midibt.manual_host_address';
  static const _kCloseToTray = 'midibt.close_to_tray';
  static const _kReleaseOnTake = 'midibt.release_on_take';

  Future<String> _defaultDeviceName() async {
    if (kIsWeb) return 'Web browser';
    if (Platform.isAndroid) {
      final androidName = sanitizeDefaultHostname(
        await AndroidDeviceInfo.getDeviceName(),
      );
      if (androidName != null) return androidName;
    }
    if (Platform.isIOS) {
      final iosName = sanitizeDefaultHostname(
        await IosDeviceInfo.getDeviceName(),
      );
      if (iosName != null) return iosName;
    }
    try {
      final host = sanitizeDefaultHostname(Platform.localHostname);
      if (host != null) return host;
    } catch (_) {}
    if (Platform.isAndroid) return 'Android';
    if (Platform.isIOS) return 'iOS';
    if (Platform.isMacOS) return 'macOS';
    if (Platform.isWindows) return 'Windows';
    if (Platform.isLinux) return 'Linux';
    return Platform.operatingSystem;
  }

  bool _defaultHostMode() {
    if (kIsWeb) return false;
    return Platform.isWindows;
  }

  @override
  Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    var deviceId = prefs.getString(_kDeviceId)?.trim();
    if (deviceId == null || deviceId.isEmpty) {
      deviceId = generateDeviceId();
      await prefs.setString(_kDeviceId, deviceId);
    }

    final storedName = prefs.getString(_kDeviceName);
    final storedMatch = prefs.getString(_kUhostNameMatch);
    final storedBudProMatch = prefs.getString(_kBudProNameMatch);
    final rememberedId = prefs.getString(_kRememberedUhostId);
    final listenToBudPro = prefs.getBool(_kListenToBudPro);
    final syncEnabled = prefs.getBool(_kSyncEnabled);
    final hostMode = prefs.getBool(_kHostMode);
    final syncPort = prefs.getInt(_kSyncPort);
    final manualHost = prefs.getString(_kManualHostAddress);
    final closeToTray = prefs.getBool(_kCloseToTray);
    final releaseOnTake = prefs.getBool(_kReleaseOnTake);

    final resolvedName =
        sanitizeDefaultHostname(storedName) ?? await _defaultDeviceName();

    return AppSettings(
      deviceId: deviceId,
      deviceName: resolvedName,
      uhostNameMatch: (storedMatch != null && storedMatch.trim().isNotEmpty)
          ? storedMatch
          : kDefaultUhostName,
      budProNameMatch:
          (storedBudProMatch != null && storedBudProMatch.trim().isNotEmpty)
          ? storedBudProMatch
          : kDefaultBudProName,
      rememberedUhostRemoteId:
          (rememberedId != null && rememberedId.trim().isNotEmpty)
          ? rememberedId
          : null,
      listenToBudPro: listenToBudPro ?? true,
      syncEnabled: syncEnabled ?? true,
      hostMode: hostMode ?? _defaultHostMode(),
      syncPort: (syncPort != null && syncPort > 0 && syncPort <= 65535)
          ? syncPort
          : kDefaultSyncPort,
      manualHostAddress: (manualHost != null && manualHost.trim().isNotEmpty)
          ? manualHost.trim()
          : null,
      closeToTray: closeToTray ?? true,
      releaseOnTake: releaseOnTake ?? false,
    );
  }

  @override
  Future<void> save(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    if (settings.deviceId.isNotEmpty) {
      await prefs.setString(_kDeviceId, settings.deviceId);
    }
    await prefs.setString(_kDeviceName, settings.deviceName);
    await prefs.setString(_kUhostNameMatch, settings.uhostNameMatch);
    await prefs.setString(_kBudProNameMatch, settings.budProNameMatch);
    if (settings.rememberedUhostRemoteId == null ||
        settings.rememberedUhostRemoteId!.isEmpty) {
      await prefs.remove(_kRememberedUhostId);
    } else {
      await prefs.setString(
        _kRememberedUhostId,
        settings.rememberedUhostRemoteId!,
      );
    }
    await prefs.setBool(_kListenToBudPro, settings.listenToBudPro);
    await prefs.setBool(_kSyncEnabled, settings.syncEnabled);
    await prefs.setBool(_kHostMode, settings.hostMode);
    await prefs.setInt(_kSyncPort, settings.syncPort);
    await prefs.setBool(_kCloseToTray, settings.closeToTray);
    await prefs.setBool(_kReleaseOnTake, settings.releaseOnTake);
    if (settings.manualHostAddress == null ||
        settings.manualHostAddress!.trim().isEmpty) {
      await prefs.remove(_kManualHostAddress);
    } else {
      await prefs.setString(
        _kManualHostAddress,
        settings.manualHostAddress!.trim(),
      );
    }
  }
}
