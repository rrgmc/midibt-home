import '../detect/ble_signals.dart';
import '../detect/midi_signals.dart';
import '../sync/protocol.dart';

/// User-configurable local and LAN sync settings.
class AppSettings {
  const AppSettings({
    this.deviceId = '',
    this.deviceName = 'This device',
    this.uhostNameMatch = kDefaultUhostName,
    this.budProNameMatch = kDefaultBudProName,
    this.rememberedUhostRemoteId,
    this.listenToBudPro = true,
    this.syncEnabled = true,
    this.hostMode = false,
    this.syncPort = kDefaultSyncPort,
    this.manualHostAddress,
    this.closeToTray = true,
    this.releaseOnTake = false,
  });

  final String deviceId;
  final String deviceName;
  final String uhostNameMatch;

  /// Case-insensitive substring that picks the USB MIDI dongle linked to the
  /// interface (default: WIDI Bud Pro).
  final String budProNameMatch;
  final String? rememberedUhostRemoteId;
  final bool listenToBudPro;
  final bool syncEnabled;
  final bool hostMode;
  final int syncPort;
  final String? manualHostAddress;

  /// Windows only: closing the window hides it to the tray icon, so the host
  /// and the request prompts keep running.
  final bool closeToTray;

  /// When another device taps Take keyboard, this device releases the Uhost
  /// without asking, where it can release it (Windows with Windows MIDI
  /// Services, Android for a link this app opened). Off by default: it lets a
  /// LAN message drop this device's link.
  final bool releaseOnTake;

  AppSettings copyWith({
    String? deviceId,
    String? deviceName,
    String? uhostNameMatch,
    String? budProNameMatch,
    String? rememberedUhostRemoteId,
    bool clearRememberedUhostRemoteId = false,
    bool? listenToBudPro,
    bool? syncEnabled,
    bool? hostMode,
    int? syncPort,
    String? manualHostAddress,
    bool clearManualHostAddress = false,
    bool? closeToTray,
    bool? releaseOnTake,
  }) {
    return AppSettings(
      deviceId: deviceId ?? this.deviceId,
      deviceName: deviceName ?? this.deviceName,
      uhostNameMatch: uhostNameMatch ?? this.uhostNameMatch,
      budProNameMatch: budProNameMatch ?? this.budProNameMatch,
      rememberedUhostRemoteId: clearRememberedUhostRemoteId
          ? null
          : (rememberedUhostRemoteId ?? this.rememberedUhostRemoteId),
      listenToBudPro: listenToBudPro ?? this.listenToBudPro,
      syncEnabled: syncEnabled ?? this.syncEnabled,
      hostMode: hostMode ?? this.hostMode,
      syncPort: syncPort ?? this.syncPort,
      manualHostAddress: clearManualHostAddress
          ? null
          : (manualHostAddress ?? this.manualHostAddress),
      closeToTray: closeToTray ?? this.closeToTray,
      releaseOnTake: releaseOnTake ?? this.releaseOnTake,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AppSettings &&
        other.deviceId == deviceId &&
        other.deviceName == deviceName &&
        other.uhostNameMatch == uhostNameMatch &&
        other.budProNameMatch == budProNameMatch &&
        other.rememberedUhostRemoteId == rememberedUhostRemoteId &&
        other.listenToBudPro == listenToBudPro &&
        other.syncEnabled == syncEnabled &&
        other.hostMode == hostMode &&
        other.syncPort == syncPort &&
        other.manualHostAddress == manualHostAddress &&
        other.closeToTray == closeToTray &&
        other.releaseOnTake == releaseOnTake;
  }

  @override
  int get hashCode => Object.hash(
    deviceId,
    deviceName,
    uhostNameMatch,
    budProNameMatch,
    rememberedUhostRemoteId,
    listenToBudPro,
    syncEnabled,
    hostMode,
    syncPort,
    manualHostAddress,
    closeToTray,
    releaseOnTake,
  );
}
