import '../detect/ble_signals.dart';
import '../detect/midi_signals.dart';
import '../sync/protocol.dart';
import 'status_model.dart';

/// Default window during which a Uhost BLE advert counts as "Free".
const Duration kDefaultAdvertFreshnessWindow = Duration(seconds: 15);

/// Default window during which incoming Bud Pro MIDI counts as "active".
const Duration kDefaultBudProActiveWindow = Duration(seconds: 10);

/// Default window after which an unrefreshed system-device check is stale.
const Duration kDefaultSystemDevicesStaleWindow = Duration(seconds: 30);

/// Pure-Dart derivation of the local Uhost / Bud Pro status from raw signals.
DerivedStatus deriveLocalStatus({
  required BleSnapshot ble,
  required MidiSnapshot midi,
  required DateTime now,
  String uhostNameMatch = kDefaultUhostName,
  String budProNameMatch = kDefaultBudProName,
  String? rememberedUhostRemoteId,
  bool ignoreAdapterOff = false,
  Duration advertFreshnessWindow = kDefaultAdvertFreshnessWindow,
  Duration budProActiveWindow = kDefaultBudProActiveWindow,
  Duration systemDevicesStaleWindow = kDefaultSystemDevicesStaleWindow,
}) {
  final normalizedPattern = uhostNameMatch.trim().toLowerCase();
  final normalizedRememberedId = rememberedUhostRemoteId?.trim().toLowerCase();

  bool matchesUhostName(String candidate) {
    if (normalizedPattern.isEmpty) return false;
    return candidate.toLowerCase().contains(normalizedPattern);
  }

  bool matchesRememberedId(String remoteId) {
    if (normalizedRememberedId == null || normalizedRememberedId.isEmpty) {
      return false;
    }
    return remoteId.toLowerCase() == normalizedRememberedId;
  }

  bool isBudProName(String candidate) =>
      nameMatches(candidate, budProNameMatch);

  bool isFresh(DateTime timestamp, Duration window) {
    final age = now.difference(timestamp);
    return !age.isNegative && age <= window;
  }

  // 1. Check connected BLE system devices for a matching Uhost.
  BleSystemDevice? matchedSystemUhost;
  for (final device in ble.systemMidiDevices) {
    final byId = matchesRememberedId(device.remoteId);
    final byName =
        !isBudProName(device.displayName) &&
        (matchesUhostName(device.platformName) ||
            matchesUhostName(device.name));
    if (byId || byName) {
      matchedSystemUhost = device;
      break;
    }
  }

  // 2. Check recent BLE MIDI adverts for a free Uhost or an unlinked Bud Pro.
  BleAdvert? matchedUhostAdvert;
  var budProAdvertising = false;

  for (final advert in ble.adverts) {
    if (!advert.advertisesMidiService) continue;
    if (!isFresh(advert.lastSeen, advertFreshnessWindow)) continue;

    final advertIsBudPro =
        isBudProName(advert.advName) || isBudProName(advert.platformName);
    if (advertIsBudPro) {
      budProAdvertising = true;
      continue;
    }

    final byId = matchesRememberedId(advert.remoteId);
    final byName =
        matchesUhostName(advert.advName) ||
        matchesUhostName(advert.platformName);
    if (byId || byName) {
      if (matchedUhostAdvert == null ||
          advert.lastSeen.isAfter(matchedUhostAdvert.lastSeen)) {
        matchedUhostAdvert = advert;
      }
    }
  }

  // 3. Evaluate local WIDI Bud Pro USB MIDI state.
  final budProDevices = midi.budProDevices(budProNameMatch);
  final hasBudPro = budProDevices.isNotEmpty;
  final budProActive =
      hasBudPro &&
      midi.lastMessageAt != null &&
      isFresh(midi.lastMessageAt!, budProActiveWindow);

  final BudProLinkStatus budProStatus;
  if (!hasBudPro) {
    budProStatus = BudProLinkStatus.absent;
  } else if (budProActive) {
    budProStatus = BudProLinkStatus.active;
  } else if (budProAdvertising) {
    budProStatus = BudProLinkStatus.pluggedInNotLinked;
  } else {
    budProStatus = BudProLinkStatus.pluggedInIdle;
  }

  // Precedence 1: Uhost connected to this device via Bluetooth LE.
  if (matchedSystemUhost != null) {
    return DerivedStatus(
      kind: LocalStatusKind.heldByThisDeviceBle,
      severity: StatusSeverity.green,
      title: 'This device has it (Bluetooth)',
      detail: 'Connected via Bluetooth (${matchedSystemUhost.displayName}).',
      helpText:
          'Turn off Bluetooth on this device or disconnect in your music app. '
          'Fallback: hold the Uhost button for 3 s (Force Peripheral).',
      budProStatus: budProStatus,
      matchedUhostRemoteId: matchedSystemUhost.remoteId,
      derivedAt: now,
    );
  }

  // Precedence 2: WIDI Bud Pro plugged in and actively receiving MIDI.
  if (budProStatus == BudProLinkStatus.active) {
    final age = _formatAge(now.difference(midi.lastMessageAt!));
    return DerivedStatus(
      kind: LocalStatusKind.heldByThisDeviceBudPro,
      severity: StatusSeverity.green,
      title: 'This device has it (Bud Pro)',
      detail: 'Active — MIDI received $age.',
      helpText:
          'Unplug the WIDI Bud Pro dongle from this device. '
          'Fallback: hold the Uhost button for 3 s (Force Peripheral).',
      budProStatus: budProStatus,
      derivedAt: now,
    );
  }

  // Precedence 3: Uhost seen advertising recently -> Free.
  if (matchedUhostAdvert != null) {
    final age = _formatAge(now.difference(matchedUhostAdvert.lastSeen));
    final budProNote = hasBudPro ? ' Bud Pro is plugged in, not linked.' : '';
    return DerivedStatus(
      kind: LocalStatusKind.free,
      severity: StatusSeverity.grey,
      title: 'Free',
      detail:
          '${matchedUhostAdvert.displayName} seen advertising $age '
          '(${matchedUhostAdvert.rssi} dBm).$budProNote',
      helpText:
          'Ready to connect from any device’s Bluetooth MIDI or music app settings.',
      budProStatus: budProStatus,
      matchedUhostRemoteId: matchedUhostAdvert.remoteId,
      uhostAdvertSeenAt: matchedUhostAdvert.lastSeen,
      uhostAdvertRssi: matchedUhostAdvert.rssi,
      derivedAt: now,
    );
  }

  // Precedence 4: WIDI Bud Pro plugged in and not advertising (idle / silent link).
  if (budProStatus == BudProLinkStatus.pluggedInIdle) {
    return DerivedStatus(
      kind: LocalStatusKind.heldByThisDeviceBudPro,
      severity: StatusSeverity.green,
      title: 'This device has it (Bud Pro)',
      detail: '${budProDevices.first.name} is plugged in (no recent MIDI).',
      helpText:
          'Unplug the WIDI Bud Pro dongle from this device. '
          'Fallback: hold the Uhost button for 3 s (Force Peripheral).',
      budProStatus: budProStatus,
      derivedAt: now,
    );
  }

  // Precedence 5: Unknown when Bluetooth is unavailable/off/errored or stale.
  final adapter = ble.adapterState.toLowerCase();
  if (adapter == 'unauthorized') {
    return DerivedStatus(
      kind: LocalStatusKind.unknown,
      severity: StatusSeverity.amber,
      title: 'Unknown',
      detail: 'Bluetooth permission is missing.',
      helpText: 'Grant Bluetooth permission in system settings, then refresh.',
      budProStatus: budProStatus,
      derivedAt: now,
    );
  }
  if (adapter == 'unavailable') {
    return DerivedStatus(
      kind: LocalStatusKind.unknown,
      severity: StatusSeverity.amber,
      title: 'Unknown',
      detail: 'Bluetooth is not available on this device.',
      helpText:
          'This device has no usable Bluetooth radio. Plug in a WIDI Bud Pro or check another device.',
      budProStatus: budProStatus,
      derivedAt: now,
    );
  }
  if (adapter == 'off' && !ignoreAdapterOff) {
    return DerivedStatus(
      kind: LocalStatusKind.unknown,
      severity: StatusSeverity.amber,
      title: 'Unknown',
      detail: 'Bluetooth is turned off.',
      helpText: 'Turn on Bluetooth to detect the WIDI Uhost.',
      budProStatus: budProStatus,
      derivedAt: now,
    );
  }
  if (adapter.startsWith('error:')) {
    return DerivedStatus(
      kind: LocalStatusKind.unknown,
      severity: StatusSeverity.amber,
      title: 'Unknown',
      detail: 'Bluetooth adapter error (${ble.adapterState}).',
      helpText: 'Check Bluetooth settings and try refreshing.',
      budProStatus: budProStatus,
      derivedAt: now,
    );
  }
  if (ble.systemDevicesError != null) {
    return DerivedStatus(
      kind: LocalStatusKind.unknown,
      severity: StatusSeverity.amber,
      title: 'Unknown',
      detail: 'Could not check connected Bluetooth devices.',
      helpText:
          'Verify Bluetooth permissions are granted, then tap Scan now.',
      budProStatus: budProStatus,
      derivedAt: now,
    );
  }
  if (ble.scanError != null) {
    return DerivedStatus(
      kind: LocalStatusKind.unknown,
      severity: StatusSeverity.amber,
      title: 'Unknown',
      detail: 'Bluetooth scan failed.',
      helpText:
          'Verify Bluetooth is enabled and permissions are granted, then tap Scan now.',
      budProStatus: budProStatus,
      derivedAt: now,
    );
  }
  if (ble.systemDevicesCheckedAt == null) {
    return DerivedStatus(
      kind: LocalStatusKind.unknown,
      severity: StatusSeverity.amber,
      title: 'Unknown',
      detail: 'Waiting for initial Bluetooth check…',
      helpText: 'Hold on while the app checks Bluetooth and MIDI devices.',
      budProStatus: budProStatus,
      derivedAt: now,
    );
  }
  if (!isFresh(ble.systemDevicesCheckedAt!, systemDevicesStaleWindow)) {
    final age = _formatAge(now.difference(ble.systemDevicesCheckedAt!));
    return DerivedStatus(
      kind: LocalStatusKind.unknown,
      severity: StatusSeverity.amber,
      title: 'Unknown',
      detail: 'Bluetooth status is stale (last checked $age).',
      helpText: 'Tap Scan now to refresh local Bluetooth status.',
      budProStatus: budProStatus,
      derivedAt: now,
    );
  }

  // Precedence 6: Not held here and not advertising -> taken elsewhere or off.
  final detail = budProStatus == BudProLinkStatus.pluggedInNotLinked
      ? 'Bud Pro is plugged in, not linked. Uhost is held by another device or powered off.'
      : 'Not advertising and not connected to this device.';
  return DerivedStatus(
    kind: LocalStatusKind.takenByOtherOrOff,
    severity: StatusSeverity.redAmber,
    title: 'Taken by an unknown device, or off',
    detail: detail,
    helpText:
        'Turn off Bluetooth on the device holding it, unplug any WIDI Bud Pro, '
        'check Uhost power, or hold the Uhost button for 3 s (Force Peripheral).',
    budProStatus: budProStatus,
    derivedAt: now,
  );
}

String _formatAge(Duration age) {
  final seconds = age.inSeconds;
  if (seconds <= 1) return 'just now';
  if (seconds < 60) return '${seconds}s ago';
  final minutes = age.inMinutes;
  return '${minutes}m ago';
}

/// Combines the device's [local] derived status with the latest LAN sync
/// [sharedSnapshot] from the host (if connected).
///
/// When [sharedSnapshot] is null (host offline or sync disabled), this falls
/// back directly to [local].
DerivedStatus deriveDisplayStatus({
  required DerivedStatus local,
  required SnapshotMessage? sharedSnapshot,
  required String localDeviceId,
}) {
  if (sharedSnapshot == null) return local;

  final localHolds =
      local.kind == LocalStatusKind.heldByThisDeviceBle ||
      local.kind == LocalStatusKind.heldByThisDeviceBudPro;

  if (sharedSnapshot.derivedState == SharedDerivedState.multipleHolders) {
    final holderNames = sharedSnapshot.holders.map((id) {
      final dev = sharedSnapshot.deviceById(id);
      return dev?.name ?? id;
    }).toList();
    return DerivedStatus(
      kind: LocalStatusKind.multipleHolders,
      severity: StatusSeverity.amber,
      title: 'Conflict: multiple holders',
      detail:
          'Reported held by ${holderNames.join(' and ')} at the same time.',
      helpText:
          'Check those devices, or hold the Uhost button for 3 s (Force Peripheral) to reset all links.',
      budProStatus: local.budProStatus,
      derivedAt: local.derivedAt,
      matchedUhostRemoteId: local.matchedUhostRemoteId,
      uhostAdvertSeenAt: local.uhostAdvertSeenAt,
      uhostAdvertRssi: local.uhostAdvertRssi,
    );
  }

  if (localHolds) {
    return local;
  }

  switch (sharedSnapshot.derivedState) {
    case SharedDerivedState.held:
      final holderId = sharedSnapshot.holder;
      if (holderId == null || holderId == localDeviceId) {
        return local;
      }
      final holderDevice = sharedSnapshot.deviceById(holderId);
      final holderName = holderDevice?.name ?? holderId;
      final isBudPro = holderDevice?.link == DeviceLinkKind.budpro;
      final detail = isBudPro
          ? (holderDevice!.budproActive
                ? 'Held by $holderName via WIDI Bud Pro (active).'
                : 'Held by $holderName via WIDI Bud Pro.')
          : 'Held by $holderName via Bluetooth.';
      final helpText = isBudPro
          ? 'Unplug the WIDI Bud Pro dongle from $holderName. '
                'Fallback: hold the Uhost button for 3 s (Force Peripheral).'
          : 'Turn off Bluetooth on $holderName or disconnect in its music app. '
                'Fallback: hold the Uhost button for 3 s (Force Peripheral).';
      return DerivedStatus(
        kind: LocalStatusKind.takenByKnownDevice,
        severity: StatusSeverity.red,
        title: 'Taken by $holderName',
        detail: detail,
        helpText: helpText,
        budProStatus: local.budProStatus,
        derivedAt: local.derivedAt,
        holderDeviceId: holderId,
        holderDeviceName: holderName,
      );

    case SharedDerivedState.free:
      if (local.kind == LocalStatusKind.free) {
        return local;
      }
      DeviceSyncSnapshot? reporter;
      for (final device in sharedSnapshot.devices) {
        if (!device.stale && device.uhostAdvertSeenAt != null) {
          reporter = device;
          break;
        }
      }
      final reporterLabel = reporter != null
          ? 'Seen advertising by ${reporter.name} on the LAN.'
          : 'Seen advertising by another device on the LAN.';
      return DerivedStatus(
        kind: LocalStatusKind.free,
        severity: StatusSeverity.grey,
        title: 'Free',
        detail: reporterLabel,
        helpText:
            'Ready to connect from any device’s Bluetooth MIDI or music app settings.',
        budProStatus: local.budProStatus,
        derivedAt: local.derivedAt,
      );

    case SharedDerivedState.unknownHolderOrOff:
      return local;

    case SharedDerivedState.multipleHolders:
      // Handled above.
      return local;
  }
}
