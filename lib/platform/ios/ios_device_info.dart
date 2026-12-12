import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';

/// iOS platform channel for reading `UIDevice.current.name` (e.g. "iPad" or
/// "iPhone") when `Platform.localHostname` returns `"localhost"`.
class IosDeviceInfo {
  static const MethodChannel _channel = MethodChannel(
    'midibt_home/ios_device_info',
  );

  static Future<String?> getDeviceName() async {
    if (kIsWeb || !Platform.isIOS) return null;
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
