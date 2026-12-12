/// High-level local keyboard/interface state derived from BLE and USB MIDI signals.
enum LocalStatusKind {
  /// The Uhost is connected to this device via Bluetooth LE (held by any app/OS).
  heldByThisDeviceBle,

  /// A WIDI Bud Pro USB MIDI dongle is plugged into this device and holding/linked.
  heldByThisDeviceBudPro,

  /// The Uhost was recently seen advertising the BLE MIDI service (not held).
  free,

  /// Another known device on the LAN reported holding the interface.
  takenByKnownDevice,

  /// Multiple devices on the LAN reported holding the interface at once.
  multipleHolders,

  /// Not connected here and not advertising: held by another device or powered off.
  takenByOtherOrOff,

  /// Cannot determine state (Bluetooth off, permission missing, error, or stale).
  unknown,
}

/// Visual color category for a [DerivedStatus], matching docs/plan.md.
enum StatusSeverity {
  /// This device holds the interface.
  green,

  /// Interface is free / advertising.
  grey,

  /// Taken by a known device on the LAN.
  red,

  /// Taken by an unknown device or powered off.
  redAmber,

  /// Unknown (Bluetooth off, permission missing, stale, or conflict).
  amber,
}

/// Detailed state of a locally attached WIDI Bud Pro USB dongle.
enum BudProLinkStatus {
  /// No WIDI Bud Pro USB MIDI device is present.
  absent,

  /// Plugged in and MIDI traffic arrived recently.
  active,

  /// Plugged in, no recent MIDI, and WIDI Bud Pro is advertising on BLE (unlinked).
  pluggedInNotLinked,

  /// Plugged in, no recent MIDI, and not advertising on BLE (linked/idle).
  pluggedInIdle,
}

/// Pure-Dart derived status shown in the UI and reported over LAN sync.
class DerivedStatus {
  const DerivedStatus({
    required this.kind,
    required this.severity,
    required this.title,
    required this.detail,
    required this.helpText,
    required this.budProStatus,
    required this.derivedAt,
    this.matchedUhostRemoteId,
    this.uhostAdvertSeenAt,
    this.uhostAdvertRssi,
    this.holderDeviceId,
    this.holderDeviceName,
  });

  final LocalStatusKind kind;
  final StatusSeverity severity;
  final String title;
  final String detail;
  final String helpText;
  final BudProLinkStatus budProStatus;
  final DateTime derivedAt;
  final String? matchedUhostRemoteId;
  final DateTime? uhostAdvertSeenAt;
  final int? uhostAdvertRssi;
  final String? holderDeviceId;
  final String? holderDeviceName;
}
