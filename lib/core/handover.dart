import '../sync/protocol.dart';

/// How long a received or sent keyboard request stays on screen if nothing
/// changes (the holder does not release, or the requester never sees it free).
const Duration kHandoverRequestTimeout = Duration(minutes: 5);

/// Minimum gap between two requests from the same device, so a double tap does
/// not ping the holder twice.
const Duration kHandoverResendCooldown = Duration(seconds: 10);

/// Fallback that always works: Force Peripheral on the Uhost drops every link.
const String kUhostButtonFallback =
    'If that does not work, hold the button on the WIDI Uhost for 3 seconds '
    '(Force Peripheral drops every connection).';

/// Steps the device that holds the interface should take to release it.
///
/// [link] is how this device holds it; [platform] is
/// `Platform.operatingSystem` of this device. With [canRelease], this device
/// shows the Release button, which comes first; else with [canForget], the
/// Forget button (Windows, where only unpairing frees the Uhost).
List<String> holderReleaseSteps({
  required DeviceLinkKind link,
  required String platform,
  bool canRelease = false,
  bool canForget = false,
}) {
  if (canRelease && link != DeviceLinkKind.budpro) {
    return const [
      'Tap Release.',
      'If the other device does not see the Uhost as free, turn off Bluetooth '
          'on this device.',
    ];
  }
  if (canForget && link != DeviceLinkKind.budpro) {
    return const [
      'Tap Forget: this device drops the link and the pairing, and stops '
          'taking the Uhost back.',
      'Or turn off Bluetooth on this device.',
    ];
  }
  switch (link) {
    case DeviceLinkKind.budpro:
      return const [
        'Unplug the WIDI Bud Pro from this device.',
        'Keep it unplugged until the other device has connected: the Bud Pro '
            'links to the Uhost again whenever it gets power.',
      ];
    case DeviceLinkKind.ble:
    case DeviceLinkKind.none:
      return _bleReleaseSteps(platform);
  }
}

List<String> _bleReleaseSteps(String platform) {
  switch (platform.toLowerCase()) {
    case 'ios':
      return const [
        'Turn off Bluetooth in Settings → Bluetooth.',
        'Or forget the WIDI Uhost in Settings → Bluetooth. Disconnecting in '
            'a music app is not enough.',
        'Keep Bluetooth off until the other device has connected: iPadOS '
            'reconnects automatically.',
      ];
    case 'macos':
      return const [
        'Turn off Bluetooth in Control Center.',
        'Or forget the WIDI Uhost in System Settings → Bluetooth. '
            'Disconnecting in Audio MIDI Setup is not enough.',
        'Keep Bluetooth off until the other device has connected: macOS '
            'reconnects automatically.',
      ];
    case 'windows':
      return const [
        'Turn off Bluetooth in Quick Settings (Win + A).',
        'Or close the music app or DAW that uses the WIDI Uhost.',
      ];
    case 'android':
      return const [
        'Turn off Bluetooth in Quick Settings.',
        'Or disconnect the WIDI Uhost in your music app.',
      ];
    default:
      return const [
        'Turn off Bluetooth on this device.',
        'Or disconnect the WIDI Uhost in your music app.',
      ];
  }
}

/// Steps shown to the device that asked for the keyboard.
///
/// [holder] is the holder's entry in the latest host snapshot, or null when
/// the holder is not known.
///
/// With [canConnect], this device can connect itself (the Connect button).
/// With [take], the holder releases by itself (a take request).
List<String> requesterSteps({
  required DeviceSyncSnapshot? holder,
  bool canConnect = false,
  bool take = false,
}) {
  final name = holder?.name ?? 'the device that holds it';
  final String ask;
  if (take) {
    ask =
        '${holder?.name ?? 'The device that holds it'} releases the WIDI '
        'Uhost by itself, without asking.';
  } else {
    switch (holder?.link) {
      case DeviceLinkKind.budpro:
        ask = 'Ask $name to unplug its WIDI Bud Pro.';
      case DeviceLinkKind.ble:
        ask = 'Ask $name to turn off Bluetooth or disconnect in its music app.';
      case DeviceLinkKind.none:
      case null:
        ask = 'Ask $name to release the WIDI Uhost.';
    }
  }
  return [
    ask,
    canConnect
        ? 'When this app shows “Free”, tap Connect.'
        : 'When this app shows “Free”, connect from your music app’s '
              'Bluetooth MIDI settings.',
  ];
}

/// A `request_keyboard` received from another device while this one holds it.
class IncomingKeyboardRequest {
  const IncomingKeyboardRequest({
    required this.fromDeviceId,
    required this.fromDeviceName,
    required this.receivedAt,
  });

  final String fromDeviceId;
  final String fromDeviceName;
  final DateTime receivedAt;
}

/// A `request_keyboard` this device sent, waiting for the holder to release.
class OutgoingKeyboardRequest {
  const OutgoingKeyboardRequest({
    required this.sentAt,
    required this.holderNames,
    this.take = false,
  });

  final DateTime sentAt;

  /// A take request: the holder releases without asking its user.
  final bool take;

  /// Names of the holder(s) the host forwards the request to.
  final List<String> holderNames;
}

/// What happened to an [OutgoingKeyboardRequest] when the status changed.
enum OutgoingRequestOutcome {
  /// Still waiting for the holder.
  pending,

  /// The interface is free now: connect from the music app.
  nowFree,

  /// This device holds it now.
  nowHeldHere,

  /// Nobody answered within [kHandoverRequestTimeout].
  expired,
}
