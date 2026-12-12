import 'package:flutter/services.dart';

import '../../app/host_shell.dart';

/// [HostShell] backed by the runner's `TrayShell`
/// (`windows/runner/tray_shell.cpp`): tray icon, close-to-tray, balloon
/// notifications, and start at sign-in through the HKCU Run key.
class WindowsHostShell implements HostShell {
  WindowsHostShell({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('midibt_home/windows_shell');

  final MethodChannel _channel;

  @override
  bool get supportsTray => true;

  @override
  Future<void> configure({
    required bool closeToTray,
    required String tooltip,
  }) {
    return _channel.invokeMethod<void>('configure', <String, Object>{
      'closeToTray': closeToTray,
      'tooltip': tooltip,
    });
  }

  @override
  Future<void> notify({required String title, required String body}) {
    return _channel.invokeMethod<void>('notify', <String, Object>{
      'title': title,
      'body': body,
    });
  }

  @override
  Future<bool> getStartAtLogin() async {
    return await _channel.invokeMethod<bool>('getStartAtLogin') ?? false;
  }

  @override
  Future<void> setStartAtLogin(bool enabled) {
    return _channel.invokeMethod<void>('setStartAtLogin', <String, Object>{
      'enabled': enabled,
    });
  }
}
