import '../detect/ble_signals.dart';

/// User-configurable local settings for Phase 2 (and device identity for Phase 3).
class AppSettings {
  const AppSettings({
    this.deviceName = 'This device',
    this.uhostNameMatch = kDefaultUhostName,
    this.rememberedUhostRemoteId,
    this.listenToBudPro = true,
  });

  final String deviceName;
  final String uhostNameMatch;
  final String? rememberedUhostRemoteId;
  final bool listenToBudPro;

  AppSettings copyWith({
    String? deviceName,
    String? uhostNameMatch,
    String? rememberedUhostRemoteId,
    bool clearRememberedUhostRemoteId = false,
    bool? listenToBudPro,
  }) {
    return AppSettings(
      deviceName: deviceName ?? this.deviceName,
      uhostNameMatch: uhostNameMatch ?? this.uhostNameMatch,
      rememberedUhostRemoteId: clearRememberedUhostRemoteId
          ? null
          : (rememberedUhostRemoteId ?? this.rememberedUhostRemoteId),
      listenToBudPro: listenToBudPro ?? this.listenToBudPro,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is AppSettings &&
        other.deviceName == deviceName &&
        other.uhostNameMatch == uhostNameMatch &&
        other.rememberedUhostRemoteId == rememberedUhostRemoteId &&
        other.listenToBudPro == listenToBudPro;
  }

  @override
  int get hashCode => Object.hash(
    deviceName,
    uhostNameMatch,
    rememberedUhostRemoteId,
    listenToBudPro,
  );
}
