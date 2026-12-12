import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

/// Platform-channel helper to read the user-visible Android device name
/// (`Settings.Global.DEVICE_NAME`, falling back to `Build.MODEL`).
class AndroidDeviceInfo {
  static const MethodChannel _channel = MethodChannel(
    'midibt_home/android_device_info',
  );

  /// Returns the Android device name, or `null` on non-Android platforms or if
  /// unavailable.
  static Future<String?> getDeviceName() async {
    if (kIsWeb || !Platform.isAndroid) return null;
    try {
      final name = await _channel.invokeMethod<String>('getDeviceName');
      final trimmed = name?.trim();
      if (trimmed == null || trimmed.isEmpty) return null;
      return trimmed;
    } catch (_) {
      return null;
    }
  }
}
