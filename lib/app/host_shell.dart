/// Desktop shell integration: tray icon, close-to-tray, start at login, and
/// system notifications. Only Windows has a real one (see
/// `lib/platform/windows/windows_shell.dart`); other platforms use
/// [NoopHostShell].
abstract class HostShell {
  /// Whether this platform has a tray icon and start-at-login support.
  bool get supportsTray;

  /// Shows or removes the tray icon. With [closeToTray], closing the window
  /// hides it to the tray so the host keeps running.
  Future<void> configure({required bool closeToTray, required String tooltip});

  /// Shows a system notification (and draws attention to the window).
  Future<void> notify({required String title, required String body});

  Future<bool> getStartAtLogin();

  /// Starts the app hidden in the tray when the user signs in.
  Future<void> setStartAtLogin(bool enabled);
}

/// [HostShell] for platforms without tray support, and for tests.
class NoopHostShell implements HostShell {
  NoopHostShell();

  final List<({String title, String body})> notifications = [];

  @override
  bool get supportsTray => false;

  @override
  Future<void> configure({
    required bool closeToTray,
    required String tooltip,
  }) async {}

  @override
  Future<void> notify({required String title, required String body}) async {
    notifications.add((title: title, body: body));
  }

  @override
  Future<bool> getStartAtLogin() async => false;

  @override
  Future<void> setStartAtLogin(bool enabled) async {}
}
