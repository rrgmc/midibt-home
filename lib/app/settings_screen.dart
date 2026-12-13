import 'package:material_ui/material_ui.dart';

import '../core/app_settings.dart';
import '../core/device_candidates.dart';
import '../detect/ble_signals.dart';
import '../detect/midi_signals.dart';
import '../sync/protocol.dart';
import 'update_controller.dart';

/// Settings screen for device name, Uhost matching, Bud Pro listening, and LAN sync.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.initialSettings,
    required this.onSave,
    this.showTrayOptions = false,
    this.initialStartAtLogin = false,
    this.onStartAtLoginChanged,
    this.devicesChanged,
    this.uhostCandidates,
    this.budProCandidates,
    this.updateController,
  });

  final AppSettings initialSettings;
  final Future<void> Function(AppSettings settings) onSave;

  /// Shows the tray and start-at-login switches (Windows only).
  final bool showTrayOptions;
  final bool initialStartAtLogin;
  final Future<void> Function(bool enabled)? onStartAtLoginChanged;

  /// Notifies when the detectors' passive signals change, so an open picker
  /// updates its list.
  final Listenable? devicesChanged;

  /// Bluetooth MIDI devices seen right now; null hides the Uhost picker.
  final List<DeviceCandidate> Function()? uhostCandidates;

  /// USB MIDI devices plugged in right now; null hides the Bud Pro picker.
  final List<DeviceCandidate> Function()? budProCandidates;

  /// Shows the Updates section; null hides it.
  final UpdateController? updateController;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _deviceNameController;
  late final TextEditingController _uhostMatchController;
  late final TextEditingController _budProMatchController;
  late final TextEditingController _syncPortController;
  late final TextEditingController _manualHostController;
  late bool _listenToBudPro;
  late bool _syncEnabled;
  late bool _hostMode;
  late bool _closeToTray;
  late bool _releaseOnTake;
  late bool _startAtLogin;
  late bool _checkForUpdates;
  String? _checkMessage;
  String? _rememberedUhostId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _deviceNameController = TextEditingController(
      text: widget.initialSettings.deviceName,
    );
    _budProMatchController = TextEditingController(
      text: widget.initialSettings.budProNameMatch,
    );
    _uhostMatchController = TextEditingController(
      text: widget.initialSettings.uhostNameMatch,
    );
    _syncPortController = TextEditingController(
      text: widget.initialSettings.syncPort.toString(),
    );
    _manualHostController = TextEditingController(
      text: widget.initialSettings.manualHostAddress ?? '',
    );
    _listenToBudPro = widget.initialSettings.listenToBudPro;
    _syncEnabled = widget.initialSettings.syncEnabled;
    _hostMode = widget.initialSettings.hostMode;
    _closeToTray = widget.initialSettings.closeToTray;
    _releaseOnTake = widget.initialSettings.releaseOnTake;
    _startAtLogin = widget.initialStartAtLogin;
    _checkForUpdates = widget.updateController?.enabled ?? true;
    _rememberedUhostId = widget.initialSettings.rememberedUhostRemoteId;
  }

  @override
  void dispose() {
    _deviceNameController.dispose();
    _uhostMatchController.dispose();
    _budProMatchController.dispose();
    _syncPortController.dispose();
    _manualHostController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final deviceName = _deviceNameController.text.trim();
    final uhostMatch = _uhostMatchController.text.trim();
    final budProMatch = _budProMatchController.text.trim();
    final parsedPort = int.tryParse(_syncPortController.text.trim());
    final syncPort =
        (parsedPort != null && parsedPort > 0 && parsedPort <= 65535)
        ? parsedPort
        : kDefaultSyncPort;
    final manualHost = _manualHostController.text.trim();

    final next = widget.initialSettings.copyWith(
      deviceName: deviceName.isEmpty
          ? widget.initialSettings.deviceName
          : deviceName,
      uhostNameMatch: uhostMatch.isEmpty ? kDefaultUhostName : uhostMatch,
      budProNameMatch: budProMatch.isEmpty ? kDefaultBudProName : budProMatch,
      rememberedUhostRemoteId: _rememberedUhostId,
      clearRememberedUhostRemoteId: _rememberedUhostId == null,
      listenToBudPro: _listenToBudPro,
      syncEnabled: _syncEnabled,
      hostMode: _hostMode,
      syncPort: syncPort,
      manualHostAddress: manualHost.isEmpty ? null : manualHost,
      clearManualHostAddress: manualHost.isEmpty,
      closeToTray: _closeToTray,
      releaseOnTake: _releaseOnTake,
    );
    await widget.onSave(next);
    if (widget.showTrayOptions &&
        _startAtLogin != widget.initialStartAtLogin) {
      await widget.onStartAtLoginChanged?.call(_startAtLogin);
    }
    await widget.updateController?.setEnabled(_checkForUpdates);
    if (!mounted) return;
    setState(() => _saving = false);
    Navigator.of(context).pop();
  }

  Future<void> _checkNow() async {
    final controller = widget.updateController!;
    setState(() => _checkMessage = null);
    final result = await controller.checkNow();
    if (!mounted) return;
    setState(() {
      _checkMessage = switch (result) {
        ManualCheckResult.updateAvailable =>
          'Version ${controller.available?.version ?? 'newer'} is available: '
              'see the notice on the main screen.',
        ManualCheckResult.upToDate => 'You have the latest version.',
        ManualCheckResult.failed =>
          'Could not check for updates. Check the connection and try again.',
      };
    });
  }

  Widget _buildUpdates(UpdateController controller) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Check for updates'),
            subtitle: const Text(
              'Once a day, asks GitHub whether a newer release is out and '
              'shows a notice with the download link. Nothing is installed '
              'by itself.',
            ),
            value: _checkForUpdates,
            onChanged: (value) => setState(() => _checkForUpdates = value),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Version ${controller.version ?? '…'}'),
            subtitle: _checkMessage == null ? null : Text(_checkMessage!),
            trailing: controller.checking
                ? const SizedBox.square(
                    dimension: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : TextButton(
                    onPressed: controller.version == null ? null : _checkNow,
                    child: const Text('Check now'),
                  ),
          ),
        ],
      ),
    );
  }

  Future<void> _chooseUhost() async {
    final picked = await _chooseDevice(
      title: 'Choose the Uhost',
      emptyText:
          'No Bluetooth MIDI device seen. The Uhost shows here only while it is '
          'free (advertising) or connected to this device; one held by another '
          'device is invisible.',
      candidates: widget.uhostCandidates!,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _uhostMatchController.text = picked.name;
      _rememberedUhostId = picked.bluetoothId ?? _rememberedUhostId;
    });
  }

  Future<void> _chooseBudPro() async {
    final picked = await _chooseDevice(
      title: 'Choose the Bud Pro',
      emptyText:
          'No USB MIDI device plugged in. Plug the dongle into this device '
          'to pick it.',
      candidates: widget.budProCandidates!,
    );
    if (picked == null || !mounted) return;
    setState(() => _budProMatchController.text = picked.name);
  }

  /// Lists what the detectors see passively; picking only fills the field.
  Future<DeviceCandidate?> _chooseDevice({
    required String title,
    required String emptyText,
    required List<DeviceCandidate> Function() candidates,
  }) {
    return showDialog<DeviceCandidate>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        contentPadding: const EdgeInsets.fromLTRB(8, 16, 8, 0),
        content: SizedBox(
          width: 400,
          child: ListenableBuilder(
            listenable: widget.devicesChanged ?? const _NeverChanges(),
            builder: (context, _) {
              final list = candidates();
              if (list.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(emptyText),
                );
              }
              return ListView(
                shrinkWrap: true,
                children: [
                  for (final c in list)
                    ListTile(
                      title: Text(c.name),
                      subtitle: Text(c.detail),
                      onTap: () => Navigator.of(context).pop(c),
                    ),
                ],
              );
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: const Text('Save'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Device & Detection', style: theme.textTheme.titleSmall),
          const SizedBox(height: 12),
          TextField(
            controller: _deviceNameController,
            decoration: const InputDecoration(
              labelText: 'Device name',
              helperText:
                  'Friendly name for this device (also used in LAN sync).',
              border: OutlineInputBorder(),
            ),
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _uhostMatchController,
            decoration: InputDecoration(
              labelText: 'Uhost name match',
              helperText: 'Case-insensitive substring (default: WIDI Uhost). Useful if renamed in the WIDI app.',
              helperMaxLines: 3,
              border: const OutlineInputBorder(),
              suffixIcon: widget.uhostCandidates == null
                  ? null
                  : IconButton(
                      tooltip: 'Choose a Bluetooth MIDI device',
                      icon: const Icon(Icons.list_alt_outlined),
                      onPressed: _chooseUhost,
                    ),
            ),
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _budProMatchController,
            decoration: InputDecoration(
              labelText: 'Bud Pro name match',
              helperText: 'Case-insensitive substring of the USB MIDI dongle linked to the Uhost (default: WIDI Bud Pro).',
              helperMaxLines: 3,
              border: const OutlineInputBorder(),
              suffixIcon: widget.budProCandidates == null
                  ? null
                  : IconButton(
                      tooltip: 'Choose a USB MIDI device',
                      icon: const Icon(Icons.list_alt_outlined),
                      onPressed: _chooseBudPro,
                    ),
            ),
            textInputAction: TextInputAction.next,
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Listen for Bud Pro MIDI activity'),
            subtitle: const Text(
              'Passively listens on matched USB WIDI Bud Pro ports to show active MIDI traffic.',
            ),
            value: _listenToBudPro,
            onChanged: (value) => setState(() => _listenToBudPro = value),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Remembered Uhost Bluetooth ID'),
            subtitle: Text(
              _rememberedUhostId ?? 'None remembered yet',
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: _rememberedUhostId != null ? 'monospace' : null,
              ),
            ),
            trailing: _rememberedUhostId == null
                ? null
                : TextButton(
                    onPressed: () => setState(() => _rememberedUhostId = null),
                    child: const Text('Clear'),
                  ),
          ),
          const Divider(height: 28),
          Text('LAN Sync', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Enable LAN sync'),
            subtitle: const Text(
              'Share keyboard holder status with your other devices on the same Wi-Fi/LAN.',
            ),
            value: _syncEnabled,
            onChanged: (value) => setState(() => _syncEnabled = value),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Act as LAN sync host'),
            subtitle: const Text(
              'Runs the local sync server and announces _midibt._tcp (default on Windows).',
            ),
            value: _hostMode,
            onChanged: _syncEnabled
                ? (value) => setState(() => _hostMode = value)
                : null,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Let other devices take the keyboard'),
            subtitle: const Text(
              'When another device taps Take keyboard, this device releases '
              'the WIDI Uhost at once, without asking. Only where this app can '
              'release it: Windows with Windows MIDI Services, and Android for '
              'a link this app connected.',
            ),
            value: _releaseOnTake,
            onChanged: _syncEnabled
                ? (value) => setState(() => _releaseOnTake = value)
                : null,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _syncPortController,
            enabled: _syncEnabled,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Sync port',
              helperText: 'WebSocket port (default: $kDefaultSyncPort).',
              border: OutlineInputBorder(),
            ),
            textInputAction: TextInputAction.next,
          ),
          if (_syncEnabled && !_hostMode) ...[
            const SizedBox(height: 16),
            TextField(
              controller: _manualHostController,
              decoration: const InputDecoration(
                labelText: 'Manual host address (optional)',
                helperText: 'Leave blank to auto-discover via mDNS (_midibt._tcp). Format: host or host:port.',
                border: OutlineInputBorder(),
              ),
              textInputAction: TextInputAction.done,
            ),
          ],
          if (widget.showTrayOptions) ...[
            const Divider(height: 28),
            Text('Windows', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Keep running in the tray'),
              subtitle: const Text(
                'Closing the window hides it to the notification area, so the '
                'host and keyboard requests keep working. Quit from the tray menu.',
              ),
              value: _closeToTray,
              onChanged: (value) => setState(() => _closeToTray = value),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Start at sign-in'),
              subtitle: const Text(
                'Starts hidden in the tray when you sign in to Windows.',
              ),
              value: _startAtLogin,
              onChanged: (value) => setState(() => _startAtLogin = value),
            ),
          ],
          if (widget.updateController case final updates?) ...[
            const Divider(height: 28),
            Text('Updates', style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            _buildUpdates(updates),
          ],
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: const Icon(Icons.check),
            label: const Text('Save settings'),
          ),
        ],
      ),
    );
  }
}

class _NeverChanges implements Listenable {
  const _NeverChanges();

  @override
  void addListener(VoidCallback listener) {}

  @override
  void removeListener(VoidCallback listener) {}
}
