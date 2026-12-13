import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../detect/ble_signals.dart';
import '../detect/midi_signals.dart';

/// Phase 1 detection spike screen showing raw BLE and MIDI signals.
class SpikeScreen extends StatefulWidget {
  const SpikeScreen({
    super.key,
    required this.bleDetector,
    required this.midiDetector,
    this.ownsDetectors = true,
  });

  final BleDetector bleDetector;
  final MidiDetector midiDetector;
  final bool ownsDetectors;

  @override
  State<SpikeScreen> createState() => _SpikeScreenState();
}

class _SpikeScreenState extends State<SpikeScreen> with WidgetsBindingObserver {
  late BleSnapshot _ble;
  late MidiSnapshot _midi;
  StreamSubscription<BleSnapshot>? _bleSub;
  StreamSubscription<MidiSnapshot>? _midiSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ble = widget.bleDetector.current;
    _midi = widget.midiDetector.current;

    _bleSub = widget.bleDetector.snapshots.listen((snap) {
      if (mounted) setState(() => _ble = snap);
    });
    _midiSub = widget.midiDetector.snapshots.listen((snap) {
      if (mounted) setState(() => _midi = snap);
    });

    if (widget.ownsDetectors) {
      unawaited(_startDetectors());
    }
  }

  Future<void> _startDetectors() async {
    await widget.bleDetector.start();
    await widget.midiDetector.start();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(widget.bleDetector.refreshSystemDevices());
      unawaited(widget.midiDetector.refreshDevices());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_bleSub?.cancel());
    unawaited(_midiSub?.cancel());
    if (widget.ownsDetectors) {
      unawaited(widget.bleDetector.dispose());
      unawaited(widget.midiDetector.dispose());
    }
    super.dispose();
  }

  String get _platformLabel {
    if (kIsWeb) return 'web';
    return '${Platform.operatingSystem} (${Platform.operatingSystemVersion})';
  }

  String _fmtTime(DateTime? dt) {
    if (dt == null) return '—';
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('MIDIBT Home — Phase 1 Spike'),
        actions: [
          IconButton(
            tooltip: 'Refresh system BLE & MIDI devices',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              unawaited(widget.bleDetector.refreshSystemDevices());
              unawaited(widget.midiDetector.refreshDevices());
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          _buildOverviewCard(theme),
          const SizedBox(height: 12),
          _buildSystemDevicesCard(theme),
          const SizedBox(height: 12),
          _buildAdvertsCard(theme),
          const SizedBox(height: 12),
          _buildMidiDevicesCard(theme),
          const SizedBox(height: 12),
          _buildBudProTrafficCard(theme),
        ],
      ),
    );
  }

  Widget _buildOverviewCard(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Controls & Adapter', style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Text('Platform: $_platformLabel', style: theme.textTheme.bodySmall),
            Text(
              'Bluetooth adapter: ${_ble.adapterState}  •  Scanning: ${_ble.isScanning}',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: _ble.isScanning
                      ? () => unawaited(widget.bleDetector.stopScan())
                      : () => unawaited(
                          widget.bleDetector.startPassiveScan(
                            filterByMidiService: true,
                          ),
                        ),
                  icon: Icon(_ble.isScanning ? Icons.stop : Icons.radar),
                  label: Text(
                    _ble.isScanning ? 'Stop scan' : 'Scan 4s (MIDI UUID)',
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _ble.isScanning
                      ? null
                      : () => unawaited(
                          widget.bleDetector.startPassiveScan(
                            filterByMidiService: false,
                          ),
                        ),
                  icon: const Icon(Icons.bluetooth_searching),
                  label: const Text('Scan 4s (All BLE)'),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    unawaited(widget.bleDetector.refreshSystemDevices());
                    unawaited(widget.midiDetector.refreshDevices());
                  },
                  icon: const Icon(Icons.refresh),
                  label: const Text('Refresh'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Passive only — never opens a BLE connection to the Uhost.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSystemDevicesCard(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'BLE System Devices (MIDI service)',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Text(
                  'Checked: ${_fmtTime(_ble.systemDevicesCheckedAt)}',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (_ble.systemDevicesError != null)
              _errorBox(theme, _ble.systemDevicesError!)
            else if (_ble.systemMidiDevices.isEmpty)
              const Text('None reported by OS.')
            else
              for (final d in _ble.systemMidiDevices)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.bluetooth_connected, color: Colors.green),
                  title: Text(d.displayName),
                  subtitle: Text('id: ${d.remoteId}'),
                ),
          ],
        ),
      ),
    );
  }

  Widget _buildAdvertsCard(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'BLE Adverts (${_ble.adverts.length})',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                TextButton(
                  onPressed: widget.bleDetector.clearAdverts,
                  child: const Text('Clear'),
                ),
              ],
            ),
            if (_ble.scanError != null) ...[
              const SizedBox(height: 6),
              _errorBox(theme, _ble.scanError!),
            ],
            const SizedBox(height: 6),
            if (_ble.adverts.isEmpty)
              const Text('No adverts captured yet.')
            else
              for (final a in _ble.adverts)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    a.advertisesMidiService
                        ? Icons.music_note
                        : Icons.bluetooth,
                    color: a.advertisesMidiService ? Colors.teal : null,
                  ),
                  title: Text('${a.displayName}  (${a.rssi} dBm)'),
                  subtitle: Text(
                    'id: ${a.remoteId}  •  seen: ${_fmtTime(a.lastSeen)}'
                    '${a.serviceUuids.isEmpty ? '' : '\nuuids: ${a.serviceUuids.join(', ')}'}',
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Widget _buildMidiDevicesCard(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'OS MIDI Devices (${_midi.devices.length})',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Text(
                  'Checked: ${_fmtTime(_midi.checkedAt)}',
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
            if (_midi.error != null) ...[
              const SizedBox(height: 6),
              _errorBox(theme, _midi.error!),
            ],
            const SizedBox(height: 6),
            if (_midi.devices.isEmpty)
              const Text('No MIDI devices reported.')
            else
              for (final d in _midi.devices)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    d.isBudPro(_midi.budProNameMatch) ? Icons.usb : Icons.piano,
                    color: d.isBudPro(_midi.budProNameMatch) ? Colors.green : null,
                  ),
                  title: Text(
                    d.isBudPro(_midi.budProNameMatch)
                        ? '${d.name}  [Bud Pro match]'
                        : d.name,
                  ),
                  subtitle: Text(
                    'type: ${d.type}  •  in: ${d.inputPortCount}  out: ${d.outputPortCount}  •  id: ${d.id}',
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Widget _buildBudProTrafficCard(ThemeData theme) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Bud Pro Incoming MIDI',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Switch(
                  value: _midi.listeningToBudPro,
                  onChanged: (v) =>
                      unawaited(widget.midiDetector.setBudProListening(v)),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Messages: ${_midi.totalMessagesReceived}  •  Last: ${_fmtTime(_midi.lastMessageAt)}',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                TextButton(
                  onPressed: widget.midiDetector.clearEvents,
                  child: const Text('Clear'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (_midi.recentEvents.isEmpty)
              Text(
                _midi.listeningToBudPro
                    ? 'Listening on matched Bud Pro USB port(s); waiting for MIDI...'
                    : 'Toggle switch to listen passively on matched Bud Pro USB port(s).',
              )
            else
              for (final e in _midi.recentEvents)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    '${_fmtTime(e.receivedAt)} [${e.deviceName}] ${e.summary}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }

  Widget _errorBox(ThemeData theme, String message) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        message,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onErrorContainer,
        ),
      ),
    );
  }
}
