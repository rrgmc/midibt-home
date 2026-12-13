import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../core/connection_actions.dart';
import '../core/device_candidates.dart';
import '../core/handover.dart';
import '../core/status_model.dart';
import '../detect/fake_detectors.dart';
import '../sync/host_client.dart';
import '../sync/protocol.dart';
import '../sync/sync_coordinator.dart';
import 'settings_screen.dart';
import 'spike_screen.dart';
import 'status_controller.dart';
import 'update_controller.dart';
import 'update_notice.dart';

/// Main app screen: derived status card, help text, LAN sync devices, and actions.
class StatusScreen extends StatefulWidget {
  const StatusScreen({
    super.key,
    required this.controller,
    this.updateController,
    this.fakeRig,
    this.fakePeersRig,
  });

  final StatusController controller;

  /// Checks for a newer release; null hides the notice and the settings section.
  final UpdateController? updateController;
  final FakeHardwareRig? fakeRig;
  final FakeLanPeersRig? fakePeersRig;

  @override
  State<StatusScreen> createState() => _StatusScreenState();
}

class _StatusScreenState extends State<StatusScreen>
    with WidgetsBindingObserver {
  StreamSubscription<OutgoingRequestOutcome>? _outcomeSub;
  StreamSubscription<String>? _noticeSub;
  List<String> _lastAskedHolders = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_onControllerChanged);
    widget.updateController?.addListener(_onControllerChanged);
    _outcomeSub = widget.controller.outgoingOutcomes.listen(_onOutcome);
    _noticeSub = widget.controller.notices.listen(_onNotice);
    unawaited(widget.controller.start());
    unawaited(widget.updateController?.start());
  }

  void _onOutcome(OutgoingRequestOutcome outcome) {
    if (!mounted) return;
    final String message;
    switch (outcome) {
      case OutgoingRequestOutcome.nowFree:
        message =
            widget.controller.connectionActions.contains(
              ConnectionAction.connect,
            )
            ? 'The keyboard is free. Tap Connect to take it.'
            : 'The keyboard is free. Connect from your music app’s Bluetooth MIDI settings.';
      case OutgoingRequestOutcome.nowHeldHere:
        message = 'This device has the keyboard now.';
      case OutgoingRequestOutcome.expired:
        final who = _lastAskedHolders.isEmpty
            ? 'the holder'
            : _lastAskedHolders.join(' and ');
        message =
            'No answer from $who. Hold the Uhost button for 3 s to free it.';
      case OutgoingRequestOutcome.pending:
        return;
    }
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 8)),
    );
  }

  void _onNotice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 8)),
    );
  }

  void _requestKeyboard() {
    if (widget.controller.requestKeyboard()) {
      _lastAskedHolders = widget.controller.outgoingRequest!.holderNames;
    }
  }

  void _takeKeyboard() {
    if (widget.controller.takeKeyboard()) {
      _lastAskedHolders = widget.controller.outgoingRequest!.holderNames;
    }
  }

  Future<void> _runConnectionAction(ConnectionAction action) async {
    if (action == ConnectionAction.forget && !await _confirmForget()) return;
    final result = await widget.controller.runConnectionAction(action);
    if (!mounted) return;
    final message = result.ok
        ? result.message
        : '${connectionActionLabel(action)} failed: '
              '${result.message ?? 'unknown error'}';
    if (message == null || message.isEmpty) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 6)),
    );
  }

  Future<bool> _confirmForget() async {
    final name = widget.controller.settings.uhostNameMatch;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Forget $name?'),
        content: const Text(
          'This device drops the link and removes the pairing. '
          'Pair it again before the next Connect.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Forget'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  IconData _connectionActionIcon(ConnectionAction action) {
    switch (action) {
      case ConnectionAction.connect:
        return Icons.bluetooth_connected;
      case ConnectionAction.release:
        return Icons.bluetooth_disabled;
      case ConnectionAction.pair:
        return Icons.link;
      case ConnectionAction.forget:
        return Icons.link_off;
      case ConnectionAction.openBluetoothSettings:
        return Icons.settings_bluetooth;
      case ConnectionAction.openMidiSetup:
        return Icons.piano;
    }
  }

  /// Connection buttons: Connect / Release as filled buttons, the rest as
  /// text buttons. With [primaryOnly], only Connect / Release, Forget where
  /// there is no Release (Windows), and the Bluetooth settings shortcut (for
  /// the holder's request card).
  Widget? _buildConnectionActions({Color? accent, bool primaryOnly = false}) {
    final controller = widget.controller;
    final running = controller.runningConnectionAction;
    final all = controller.connectionActions;
    final noRelease = !all.contains(ConnectionAction.release);
    final actions = all
        .where(
          (a) =>
              !primaryOnly ||
              isPrimaryConnectionAction(a) ||
              (noRelease && a == ConnectionAction.forget) ||
              a == ConnectionAction.openBluetoothSettings,
        )
        .toList();
    if (actions.isEmpty) return null;

    Widget icon(ConnectionAction action) => running == action
        ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Icon(_connectionActionIcon(action));

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final action in actions)
          if (isPrimaryConnectionAction(action))
            FilledButton.icon(
              key: ValueKey('connection-${action.name}'),
              style: accent == null
                  ? null
                  : FilledButton.styleFrom(backgroundColor: accent),
              onPressed: running == null
                  ? () => unawaited(_runConnectionAction(action))
                  : null,
              icon: icon(action),
              label: Text(connectionActionLabel(action)),
            )
          else
            TextButton.icon(
              key: ValueKey('connection-${action.name}'),
              onPressed: running == null
                  ? () => unawaited(_runConnectionAction(action))
                  : null,
              icon: icon(action),
              label: Text(connectionActionLabel(action)),
            ),
      ],
    );
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isDesktop =
        !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);
    final inForeground = isDesktop
        ? state != AppLifecycleState.detached
        : state == AppLifecycleState.resumed;
    widget.controller.setForeground(inForeground);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_onControllerChanged);
    widget.updateController?.removeListener(_onControllerChanged);
    unawaited(_outcomeSub?.cancel());
    unawaited(_noticeSub?.cancel());
    unawaited(widget.fakePeersRig?.dispose());
    widget.fakeRig?.dispose();
    widget.controller.dispose();
    super.dispose();
  }

  String _fmtTime(DateTime? dt) {
    if (dt == null) return '—';
    final local = dt.toLocal();
    final h = local.hour.toString().padLeft(2, '0');
    final m = local.minute.toString().padLeft(2, '0');
    final s = local.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  String _fmtHourMinute(DateTime dt) {
    final local = dt.toLocal();
    final h = local.hour.toString().padLeft(2, '0');
    final m = local.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  _StatusVisuals _visualsFor(DerivedStatus status) {
    switch (status.severity) {
      case StatusSeverity.green:
        return _StatusVisuals(
          accent: Colors.green.shade700,
          background: Colors.green.shade50,
          foreground: Colors.green.shade900,
          icon: status.kind == LocalStatusKind.heldByThisDeviceBudPro
              ? Icons.usb
              : Icons.bluetooth_connected,
        );
      case StatusSeverity.grey:
        return _StatusVisuals(
          accent: Colors.blueGrey.shade600,
          background: Colors.blueGrey.shade50,
          foreground: Colors.blueGrey.shade900,
          icon: Icons.check_circle_outline,
        );
      case StatusSeverity.red:
        return _StatusVisuals(
          accent: Colors.red.shade700,
          background: Colors.red.shade50,
          foreground: Colors.red.shade900,
          icon: Icons.devices_other,
        );
      case StatusSeverity.redAmber:
        return _StatusVisuals(
          accent: Colors.deepOrange.shade700,
          background: Colors.deepOrange.shade50,
          foreground: Colors.deepOrange.shade900,
          icon: Icons.lock_outline,
        );
      case StatusSeverity.amber:
        return _StatusVisuals(
          accent: Colors.amber.shade800,
          background: Colors.amber.shade50,
          foreground: Colors.amber.shade900,
          icon: Icons.warning_amber_rounded,
        );
    }
  }

  Future<void> _openSettings() async {
    final shell = widget.controller.hostShell;
    var startAtLogin = false;
    if (shell.supportsTray) {
      try {
        startAtLogin = await shell.getStartAtLogin();
      } catch (_) {}
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(
          initialSettings: widget.controller.settings,
          onSave: widget.controller.updateSettings,
          showTrayOptions: shell.supportsTray,
          initialStartAtLogin: startAtLogin,
          onStartAtLoginChanged: shell.setStartAtLogin,
          devicesChanged: widget.controller,
          uhostCandidates: () =>
              bleMidiCandidates(widget.controller.ble, now: DateTime.now()),
          budProCandidates: () => usbMidiCandidates(widget.controller.midi),
          updateController: widget.updateController,
        ),
      ),
    );
  }

  void _openRawSignals() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SpikeScreen(
          bleDetector: widget.controller.bleDetector,
          midiDetector: widget.controller.midiDetector,
          ownsDetectors: false,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = widget.controller.status;
    final visuals = _visualsFor(status);
    final isFake = widget.fakeRig != null;
    final hasSync = widget.controller.syncCoordinator != null;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('MIDIBT Home'),
            if (isFake) ...[
              const SizedBox(width: 8),
              Chip(
                label: const Text('FAKE'),
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
              ),
            ],
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Raw signals (debug)',
            icon: const Icon(Icons.bug_report_outlined),
            onPressed: _openRawSignals,
          ),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings_outlined),
            onPressed: _openSettings,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (widget.updateController?.available case final update?) ...[
                  UpdateNoticeCard(
                    update: update,
                    onSkip: widget.updateController!.skip,
                    onLater: widget.updateController!.later,
                  ),
                  const SizedBox(height: 16),
                ],
                if (widget.controller.incomingRequest != null) ...[
                  _buildIncomingRequestCard(
                    theme,
                    widget.controller.incomingRequest!,
                  ),
                  const SizedBox(height: 16),
                ],
                _buildStatusCard(theme, status, visuals),
                const SizedBox(height: 16),
                if (widget.controller.outgoingRequest != null)
                  _buildOutgoingRequestCard(
                    theme,
                    widget.controller.outgoingRequest!,
                  )
                else
                  _buildHelpCard(theme, status),
                if (hasSync) ...[
                  const SizedBox(height: 16),
                  _buildLanSyncCard(theme),
                ],
                const SizedBox(height: 16),
                _buildActionsRow(theme),
                if (widget.fakeRig != null) ...[
                  const SizedBox(height: 20),
                  _buildFakeScenarioCard(theme, widget.fakeRig!),
                ],
                if (widget.fakePeersRig != null) ...[
                  const SizedBox(height: 12),
                  _buildFakePeersCard(theme, widget.fakePeersRig!),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStatusCard(
    ThemeData theme,
    DerivedStatus status,
    _StatusVisuals visuals,
  ) {
    final checkedAt = widget.controller.ble.systemDevicesCheckedAt;
    final deviceName = widget.controller.settings.deviceName;
    final isHeldByThisDevice =
        status.kind == LocalStatusKind.heldByThisDeviceBle ||
        status.kind == LocalStatusKind.heldByThisDeviceBudPro;
    return Card(
      color: visuals.background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: visuals.accent, width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Icon(visuals.icon, size: 36, color: visuals.accent),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        status.title,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          color: visuals.foreground,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (isHeldByThisDevice) ...[
                        const SizedBox(height: 2),
                        Text(
                          deviceName,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: visuals.accent,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              status.detail,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: visuals.foreground,
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: visuals.accent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: visuals.accent.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Text(
                    'This device: $deviceName',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: visuals.foreground,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  widget.controller.isScanning
                      ? 'Scanning passively…'
                      : 'Checked: ${_fmtTime(checkedAt)}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: visuals.foreground.withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
            if (widget.controller.canRequestKeyboard) ...[
              const SizedBox(height: 16),
              _buildRequestButton(visuals),
            ],
            if (_buildConnectionActions(accent: visuals.accent)
                case final actions?) ...[
              const SizedBox(height: 16),
              actions,
            ],
          ],
        ),
      ),
    );
  }

  /// "Request keyboard", plus "Take keyboard" (first) when the holder
  /// releases by itself on a take request.
  Widget _buildRequestButton(_StatusVisuals visuals) {
    final controller = widget.controller;
    final pending = controller.outgoingRequest;
    final coolingDown = controller.requestCoolingDown;
    final canTake = controller.canTakeKeyboard;
    final holders = controller.remoteHolders.map((d) => d.name).join(' and ');
    final String requestLabel;
    if (coolingDown && pending?.take != true) {
      requestLabel = 'Request sent';
    } else if (pending != null && !pending.take) {
      requestLabel = 'Ask $holders again';
    } else {
      requestLabel = 'Request keyboard from $holders';
    }
    final requestIcon = Icon(
      coolingDown && pending?.take != true
          ? Icons.check
          : Icons.front_hand_outlined,
    );
    final onRequest = coolingDown ? null : _requestKeyboard;
    if (!canTake) {
      return FilledButton.icon(
        style: FilledButton.styleFrom(backgroundColor: visuals.accent),
        onPressed: onRequest,
        icon: requestIcon,
        label: Text(requestLabel),
      );
    }
    final takeSent = coolingDown && pending?.take == true;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: visuals.accent),
          onPressed: coolingDown ? null : _takeKeyboard,
          icon: Icon(takeSent ? Icons.check : Icons.bolt),
          label: Text(takeSent ? 'Take sent' : 'Take keyboard from $holders'),
        ),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: visuals.foreground,
            side: BorderSide(color: visuals.accent),
          ),
          onPressed: onRequest,
          icon: requestIcon,
          label: Text(requestLabel),
        ),
      ],
    );
  }

  Widget _buildSteps(ThemeData theme, List<String> steps, {Color? color}) {
    final style = theme.textTheme.bodyMedium?.copyWith(color: color);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < steps.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 22, child: Text('${i + 1}.', style: style)),
                Expanded(child: Text(steps[i], style: style)),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildIncomingRequestCard(
    ThemeData theme,
    IncomingKeyboardRequest request,
  ) {
    final scheme = theme.colorScheme;
    final steps = [
      ...holderReleaseSteps(
        link: widget.controller.localLink,
        platform: widget.controller.platformName,
        canRelease: widget.controller.connectionActions.contains(
          ConnectionAction.release,
        ),
        canForget: widget.controller.connectionActions.contains(
          ConnectionAction.forget,
        ),
      ),
      kUhostButtonFallback,
    ];
    return Card(
      color: scheme.tertiaryContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.tertiary, width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.front_hand, color: scheme.onTertiaryContainer),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '${request.fromDeviceName} wants the keyboard',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: scheme.onTertiaryContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  _fmtHourMinute(request.receivedAt),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onTertiaryContainer,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _buildSteps(theme, steps, color: scheme.onTertiaryContainer),
            Row(
              children: [
                Expanded(
                  child:
                      _buildConnectionActions(
                        accent: scheme.tertiary,
                        primaryOnly: true,
                      ) ??
                      const SizedBox.shrink(),
                ),
                TextButton(
                  onPressed: widget.controller.dismissIncomingRequest,
                  child: const Text('Dismiss'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOutgoingRequestCard(
    ThemeData theme,
    OutgoingKeyboardRequest request,
  ) {
    final holders = widget.controller.remoteHolders;
    final names = request.holderNames.isEmpty
        ? 'the holder'
        : request.holderNames.join(' and ');
    final steps = [
      ...requesterSteps(
        holder: holders.length == 1 ? holders.single : null,
        canConnect: widget.controller.connectionManager.support.supports(
          ConnectionAction.connect,
        ),
        take: request.take,
      ),
      kUhostButtonFallback,
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.hourglass_top,
                  size: 20,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    request.take
                        ? 'Taking it from $names '
                              '(${_fmtHourMinute(request.sentAt)})'
                        : 'Asked $names at ${_fmtHourMinute(request.sentAt)}',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _buildSteps(theme, steps),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: widget.controller.cancelOutgoingRequest,
                child: const Text('Cancel'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHelpCard(ThemeData theme, DerivedStatus status) {
    final heading =
        status.kind == LocalStatusKind.heldByThisDeviceBle ||
            status.kind == LocalStatusKind.heldByThisDeviceBudPro ||
            status.kind == LocalStatusKind.takenByKnownDevice ||
            status.kind == LocalStatusKind.takenByOtherOrOff ||
            status.kind == LocalStatusKind.multipleHolders
        ? 'How to free it'
        : 'Next step';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.info_outline,
                  size: 20,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(heading, style: theme.textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              widget.controller.helpText,
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLanSyncCard(ThemeData theme) {
    final sync = widget.controller.syncState;
    final devices = widget.controller.syncDevices;
    final localId = widget.controller.settings.deviceId;

    String subtitle;
    IconData leadingIcon;
    Color iconColor;

    if (!sync.syncEnabled) {
      subtitle = 'LAN sync is turned off in Settings.';
      leadingIcon = Icons.wifi_off;
      iconColor = theme.colorScheme.outline;
    } else if (sync.isSharedAvailable) {
      if (sync.hostMode && sync.hostPort != null) {
        subtitle = 'Host active on port ${sync.hostPort}';
      } else if (sync.targetUri != null) {
        subtitle =
            'Connected to ${sync.targetUri!.host}:${sync.targetUri!.port}';
      } else {
        subtitle = 'Connected';
      }
      leadingIcon = Icons.wifi;
      iconColor = Colors.green.shade700;
    } else if (sync.connectionState == SyncConnectionState.connecting) {
      subtitle = 'Shared status unavailable — connecting to host…';
      leadingIcon = Icons.sync;
      iconColor = Colors.amber.shade800;
    } else if (sync.hostError != null) {
      subtitle = 'Shared status unavailable — ${sync.hostError}';
      leadingIcon = Icons.cloud_off;
      iconColor = Colors.deepOrange.shade700;
    } else {
      subtitle = sync.hostMode
          ? 'Shared status unavailable — starting host…'
          : 'Shared status unavailable — searching for host on LAN…';
      leadingIcon = Icons.cloud_off;
      iconColor = Colors.amber.shade800;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(leadingIcon, size: 20, color: iconColor),
                const SizedBox(width: 8),
                Text('Devices on LAN', style: theme.textTheme.titleMedium),
                const Spacer(),
                if (sync.syncEnabled && sync.isSharedAvailable)
                  Text(
                    '${devices.length} ${devices.length == 1 ? 'device' : 'devices'}',
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (sync.isSharedAvailable && devices.isNotEmpty) ...[
              const Divider(height: 20),
              for (final device in devices)
                _buildDeviceRow(
                  theme,
                  device,
                  isLocal: device.deviceId == localId,
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDeviceRow(
    ThemeData theme,
    DeviceSyncSnapshot device, {
    required bool isLocal,
  }) {
    final IconData platformIcon;
    final String platformLabel;
    switch (device.platform.toLowerCase()) {
      case 'windows':
        platformIcon = Icons.window;
        platformLabel = 'Windows';
      case 'macos':
        platformIcon = Icons.apple;
        platformLabel = 'macOS';
      case 'ios':
        platformIcon = Icons.apple;
        platformLabel = 'iOS / iPadOS';
      case 'android':
        platformIcon = Icons.android;
        platformLabel = 'Android';
      case 'linux':
        platformIcon = Icons.computer;
        platformLabel = 'Linux';
      default:
        platformIcon = Icons.devices;
        platformLabel = device.platform;
    }

    final String statusLabel;
    final Color statusColor;
    if (device.stale) {
      statusLabel = 'Stale (last seen ${_fmtHourMinute(device.lastSeenAt)})';
      statusColor = Colors.amber.shade800;
    } else if (device.link == DeviceLinkKind.ble) {
      statusLabel = 'Holding (Bluetooth)';
      statusColor = isLocal ? Colors.green.shade700 : Colors.red.shade700;
    } else if (device.link == DeviceLinkKind.budpro) {
      statusLabel = device.budproActive
          ? 'Holding (Bud Pro · active)'
          : 'Holding (Bud Pro)';
      statusColor = isLocal ? Colors.green.shade700 : Colors.red.shade700;
    } else if (device.uhostAdvertSeenAt != null) {
      statusLabel = 'Online · sees Uhost free';
      statusColor = Colors.blueGrey.shade700;
    } else {
      statusLabel = 'Online';
      statusColor = theme.colorScheme.onSurfaceVariant;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Tooltip(
            message: platformLabel,
            child: Icon(
              platformIcon,
              size: 20,
              color: device.stale
                  ? theme.colorScheme.outline
                  : theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isLocal ? '${device.name} (this device)' : device.name,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: isLocal ? FontWeight.w600 : FontWeight.w500,
                    color: device.stale ? theme.colorScheme.outline : null,
                  ),
                ),
                Text(
                  statusLabel,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: statusColor,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionsRow(ThemeData theme) {
    final scanning = widget.controller.isScanning;
    return Wrap(
      spacing: 12,
      runSpacing: 8,
      children: [
        FilledButton.icon(
          onPressed: scanning
              ? null
              : () => unawaited(widget.controller.scanNow()),
          icon: Icon(scanning ? Icons.hourglass_top : Icons.radar),
          label: Text(scanning ? 'Scanning…' : 'Scan now'),
        ),
        OutlinedButton.icon(
          onPressed: _openRawSignals,
          icon: const Icon(Icons.bug_report_outlined),
          label: const Text('Raw signals'),
        ),
      ],
    );
  }

  Widget _buildFakeScenarioCard(ThemeData theme, FakeHardwareRig rig) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Fake hardware scenarios (--fake)',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final scenario in FakeScenario.values)
                  ChoiceChip(
                    label: Text(scenario.label),
                    selected: rig.scenario == scenario,
                    onSelected: (_) {
                      setState(() => rig.applyScenario(scenario));
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFakePeersCard(ThemeData theme, FakeLanPeersRig peersRig) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Fake LAN peers (--fake)', style: theme.textTheme.titleSmall),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final preset in FakeLanPeerPreset.values)
                  FilterChip(
                    label: Text(preset.label),
                    selected: peersRig.isActive(preset),
                    onSelected: (_) {
                      unawaited(
                        peersRig.toggle(preset).then((_) {
                          if (mounted) setState(() {});
                        }),
                      );
                    },
                  ),
              ],
            ),
            const SizedBox(height: 8),
            ActionChip(
              avatar: const Icon(Icons.front_hand_outlined, size: 18),
              label: const Text('MacBook asks for the keyboard'),
              onPressed: peersRig.isActive(FakeLanPeerPreset.macbookFree)
                  ? () => peersRig.requestFrom(FakeLanPeerPreset.macbookFree)
                  : null,
            ),
            const SizedBox(height: 4),
            ActionChip(
              avatar: const Icon(Icons.bolt, size: 18),
              label: const Text('MacBook takes the keyboard'),
              onPressed: peersRig.isActive(FakeLanPeerPreset.macbookFree)
                  ? () => peersRig.requestFrom(
                      FakeLanPeerPreset.macbookFree,
                      take: true,
                    )
                  : null,
            ),
            const SizedBox(height: 4),
            Text(
              'Holding peers release the keyboard 2 s after a request.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusVisuals {
  const _StatusVisuals({
    required this.accent,
    required this.background,
    required this.foreground,
    required this.icon,
  });

  final Color accent;
  final Color background;
  final Color foreground;
  final IconData icon;
}
