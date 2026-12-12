import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/status_model.dart';
import '../detect/fake_detectors.dart';
import 'settings_screen.dart';
import 'spike_screen.dart';
import 'status_controller.dart';

/// Main Phase 2 screen: derived status card, help text, and quick actions.
class StatusScreen extends StatefulWidget {
  const StatusScreen({
    super.key,
    required this.controller,
    this.fakeRig,
  });

  final StatusController controller;
  final FakeHardwareRig? fakeRig;

  @override
  State<StatusScreen> createState() => _StatusScreenState();
}

class _StatusScreenState extends State<StatusScreen>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.addListener(_onControllerChanged);
    unawaited(widget.controller.start());
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final inForeground = state == AppLifecycleState.resumed;
    widget.controller.setForeground(inForeground);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.controller.removeListener(_onControllerChanged);
    widget.fakeRig?.dispose();
    widget.controller.dispose();
    super.dispose();
  }

  String _fmtTime(DateTime? dt) {
    if (dt == null) return '—';
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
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

  void _openSettings() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SettingsScreen(
          initialSettings: widget.controller.settings,
          onSave: widget.controller.updateSettings,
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

    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('MIDI Baton'),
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
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _buildStatusCard(theme, status, visuals),
              const SizedBox(height: 16),
              _buildHelpCard(theme, status),
              const SizedBox(height: 16),
              _buildActionsRow(theme),
              if (widget.fakeRig != null) ...[
                const SizedBox(height: 20),
                _buildFakeScenarioCard(theme, widget.fakeRig!),
              ],
            ],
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
                  child: Text(
                    status.title,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      color: visuals.foreground,
                      fontWeight: FontWeight.w700,
                    ),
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
              spacing: 16,
              runSpacing: 6,
              children: [
                Text(
                  'This device: ${widget.controller.settings.deviceName}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: visuals.foreground.withValues(alpha: 0.8),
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
          ],
        ),
      ),
    );
  }

  Widget _buildHelpCard(ThemeData theme, DerivedStatus status) {
    final heading =
        status.kind == LocalStatusKind.heldByThisDeviceBle ||
            status.kind == LocalStatusKind.heldByThisDeviceBudPro ||
            status.kind == LocalStatusKind.takenByOtherOrOff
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
            Text(status.helpText, style: theme.textTheme.bodyMedium),
          ],
        ),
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
          onPressed: scanning ? null : () => unawaited(widget.controller.scanNow()),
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
