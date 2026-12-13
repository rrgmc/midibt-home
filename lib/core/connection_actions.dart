import 'status_model.dart';

/// How long a Connect attempt may run before it is cancelled. Apple's
/// `connect` never times out, and a pending connect would grab the Uhost
/// later from the device the user meant to give it to.
const Duration kConnectTimeout = Duration(seconds: 15);

/// Something the user can tap to change this device's Bluetooth link to the
/// Uhost. Every action runs only from a tap on this device (see the connection
/// rule in `docs/plan.md`).
enum ConnectionAction {
  /// Open this device's link to a free Uhost and hand it to the OS MIDI stack.
  connect,

  /// Drop this device's link to the Uhost.
  release,

  /// Add the Uhost to this device's paired devices.
  pair,

  /// Remove the Uhost from this device's paired devices (also drops the link).
  forget,

  /// Open the OS screen where the user can disconnect or forget the Uhost.
  openBluetoothSettings,

  /// Open the OS MIDI setup (Audio MIDI Setup on macOS).
  openMidiSetup,
}

/// What a platform can do right now, as its connection manager reports it.
class ConnectionSupport {
  const ConnectionSupport({
    this.actions = const {},
    this.needTarget = const {},
  });

  /// No action at all (tests, unsupported platforms).
  static const ConnectionSupport none = ConnectionSupport();

  /// Actions the OS allows on this device now.
  final Set<ConnectionAction> actions;

  /// Actions that need the Uhost's remote ID (seen in an advert or in the
  /// system devices), not only a picker shown by the OS.
  final Set<ConnectionAction> needTarget;

  bool supports(ConnectionAction action) => actions.contains(action);
}

/// The actions to show for the current status, in display order.
///
/// [localKind] is this device's own status; [displayKind] also uses the
/// host's shared snapshot (another device may have seen the Uhost free).
/// [hasTarget] says whether the Uhost's remote ID is known.
List<ConnectionAction> availableConnectionActions({
  required ConnectionSupport support,
  required LocalStatusKind localKind,
  required LocalStatusKind displayKind,
  required bool hasTarget,
}) {
  bool can(ConnectionAction action) =>
      support.supports(action) &&
      (hasTarget || !support.needTarget.contains(action));

  final heldHereBle = localKind == LocalStatusKind.heldByThisDeviceBle;
  final heldHereBudPro = localKind == LocalStatusKind.heldByThisDeviceBudPro;
  final free = displayKind == LocalStatusKind.free && !heldHereBle;

  return [
    // Connect only while the Uhost advertises: it accepts one host at a time.
    if (free && can(ConnectionAction.connect)) ConnectionAction.connect,
    if (heldHereBle && can(ConnectionAction.release)) ConnectionAction.release,
    // Pairing needs the Uhost advertising, like Connect.
    if (free && can(ConnectionAction.pair)) ConnectionAction.pair,
    if (!heldHereBudPro &&
        localKind != LocalStatusKind.unknown &&
        can(ConnectionAction.forget))
      ConnectionAction.forget,
    if (can(ConnectionAction.openBluetoothSettings))
      ConnectionAction.openBluetoothSettings,
    if (can(ConnectionAction.openMidiSetup)) ConnectionAction.openMidiSetup,
  ];
}

/// Button label for [action].
String connectionActionLabel(ConnectionAction action) {
  switch (action) {
    case ConnectionAction.connect:
      return 'Connect';
    case ConnectionAction.release:
      return 'Release';
    case ConnectionAction.pair:
      return 'Pair';
    case ConnectionAction.forget:
      return 'Forget';
    case ConnectionAction.openBluetoothSettings:
      return 'Bluetooth settings';
    case ConnectionAction.openMidiSetup:
      return 'Audio MIDI Setup';
  }
}

/// Whether [action] changes the link itself (shown as a main button) rather
/// than pairing or opening an OS screen (shown as a secondary button).
bool isPrimaryConnectionAction(ConnectionAction action) =>
    action == ConnectionAction.connect || action == ConnectionAction.release;

const String _kForcePeripheralFallback =
    'Fallback: hold the Uhost button for 3 s (Force Peripheral).';

/// The status card's help text, naming the connection buttons in [actions]
/// when this device shows them; otherwise [status]'s own manual steps.
///
/// [platform] is `Platform.operatingSystem`. On iOS and macOS the Uhost asks
/// to pair when it connects, and the OS then takes a paired Uhost back
/// whenever it is free, until it is forgotten in Bluetooth settings. On
/// Windows, Connect pairs the Uhost and Windows MIDI Services then connects it.
/// With [releaseSupported] (MIDI Services' console is installed), Release
/// drops the link and the PC leaves the Uhost alone until the next Connect;
/// without it, the PC takes it back whenever it is free, until Forget.
String connectionHelpText(
  DerivedStatus status,
  List<ConnectionAction> actions, {
  String platform = '',
  bool releaseSupported = false,
}) {
  final os = platform.toLowerCase();
  final apple = os == 'ios' || os == 'macos';
  final windows = os == 'windows';
  switch (status.kind) {
    case LocalStatusKind.heldByThisDeviceBle:
      if (windows && actions.contains(ConnectionAction.release)) {
        return 'Tap Release so another device can connect: this PC drops the '
            'link and leaves the WIDI Uhost alone until you tap Connect. '
            '$_kForcePeripheralFallback';
      }
      if (actions.contains(ConnectionAction.release)) {
        return 'Tap Release so another device can connect. If the Uhost does '
            'not stay free, turn off Bluetooth on this device. '
            '$_kForcePeripheralFallback';
      }
      if (windows && actions.contains(ConnectionAction.forget)) {
        return 'Tap Forget so another device can connect: this PC drops the '
            'link and the pairing, and stops taking the Uhost back. Or turn '
            'off Bluetooth. $_kForcePeripheralFallback';
      }
      if (actions.contains(ConnectionAction.forget)) {
        return 'Tap Forget (this device drops the link and the pairing; pair '
            'again before the next Connect), turn off Bluetooth, or disconnect '
            'in your music app. $_kForcePeripheralFallback';
      }
      if (actions.contains(ConnectionAction.openBluetoothSettings)) {
        // iOS: a paired Uhost stays connected until it is forgotten there.
        return 'Tap Bluetooth settings and forget the WIDI Uhost there (the '
            'next Connect pairs it again), or turn off Bluetooth. '
            '$_kForcePeripheralFallback';
      }
      return status.helpText;
    case LocalStatusKind.free:
      if (apple && actions.contains(ConnectionAction.connect)) {
        return 'Tap Connect, pick the WIDI Uhost and accept the pairing '
            'request. This device then takes it back whenever it is free, '
            'until you forget it in Bluetooth settings.';
      }
      if (windows &&
          releaseSupported &&
          actions.contains(ConnectionAction.connect)) {
        return 'Tap Connect: this PC pairs the WIDI Uhost the first time '
            '(right after the other device lets go) and Windows MIDI Services '
            'connects it. The PC keeps it until you tap Release.';
      }
      if (windows && actions.contains(ConnectionAction.connect)) {
        return 'Tap Connect right after the other device lets go: this PC '
            'pairs the WIDI Uhost and Windows MIDI Services connects it. The '
            'PC then takes it back whenever it is free, until you tap Forget.';
      }
      if (actions.contains(ConnectionAction.connect)) {
        return 'Tap Connect to take it on this device, or connect from any '
            'device’s Bluetooth MIDI or music app settings.';
      }
      return status.helpText;
    case LocalStatusKind.heldByThisDeviceBudPro:
    case LocalStatusKind.takenByKnownDevice:
    case LocalStatusKind.multipleHolders:
    case LocalStatusKind.takenByOtherOrOff:
    case LocalStatusKind.unknown:
      return status.helpText;
  }
}
