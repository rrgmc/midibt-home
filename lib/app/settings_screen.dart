import 'package:material_ui/material_ui.dart';

import '../core/app_settings.dart';
import '../detect/ble_signals.dart';

/// Settings screen for device name, Uhost matching, and Bud Pro listening.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.initialSettings,
    required this.onSave,
  });

  final AppSettings initialSettings;
  final Future<void> Function(AppSettings settings) onSave;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _deviceNameController;
  late final TextEditingController _uhostMatchController;
  late bool _listenToBudPro;
  String? _rememberedUhostId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _deviceNameController = TextEditingController(
      text: widget.initialSettings.deviceName,
    );
    _uhostMatchController = TextEditingController(
      text: widget.initialSettings.uhostNameMatch,
    );
    _listenToBudPro = widget.initialSettings.listenToBudPro;
    _rememberedUhostId = widget.initialSettings.rememberedUhostRemoteId;
  }

  @override
  void dispose() {
    _deviceNameController.dispose();
    _uhostMatchController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    final deviceName = _deviceNameController.text.trim();
    final uhostMatch = _uhostMatchController.text.trim();
    final next = AppSettings(
      deviceName: deviceName.isEmpty
          ? widget.initialSettings.deviceName
          : deviceName,
      uhostNameMatch: uhostMatch.isEmpty ? kDefaultUhostName : uhostMatch,
      rememberedUhostRemoteId: _rememberedUhostId,
      listenToBudPro: _listenToBudPro,
    );
    await widget.onSave(next);
    if (!mounted) return;
    setState(() => _saving = false);
    Navigator.of(context).pop();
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
            decoration: const InputDecoration(
              labelText: 'Uhost name match',
              helperText:
                  'Case-insensitive substring (default: WIDI Uhost). Useful if renamed in the WIDI app.',
              border: OutlineInputBorder(),
            ),
            textInputAction: TextInputAction.done,
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Listen for Bud Pro MIDI activity'),
            subtitle: const Text(
              'Passively listens on matched USB WIDI Bud Pro ports to show active MIDI traffic.',
            ),
            value: _listenToBudPro,
            onChanged: (value) => setState(() => _listenToBudPro = value),
          ),
          const Divider(height: 24),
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
