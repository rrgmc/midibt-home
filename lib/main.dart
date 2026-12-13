import 'dart:io' show InternetAddress, Platform;

import 'package:material_ui/material_ui.dart';

import 'app/app_theme.dart';
import 'app/host_shell.dart';
import 'app/settings_store.dart';
import 'app/status_controller.dart';
import 'app/status_screen.dart';
import 'app/update_controller.dart';
import 'connect/connection_manager.dart';
import 'connect/fake_connection_manager.dart';
import 'core/app_settings.dart';
import 'detect/ble_detector.dart';
import 'detect/budpro_detector.dart';
import 'detect/fake_detectors.dart';
import 'platform/windows/windows_shell.dart';
import 'sync/discovery.dart';
import 'sync/sync_coordinator.dart';

const bool _kFakeFromEnv = bool.fromEnvironment('FAKE', defaultValue: false);

void main(List<String> args) {
  WidgetsFlutterBinding.ensureInitialized();
  final useFake = _kFakeFromEnv || args.contains('--fake');
  runApp(MidiBatonApp(useFake: useFake));
}

class MidiBatonApp extends StatefulWidget {
  const MidiBatonApp({super.key, this.useFake = false});

  final bool useFake;

  @override
  State<MidiBatonApp> createState() => _MidiBatonAppState();
}

class _MidiBatonAppState extends State<MidiBatonApp> {
  FakeHardwareRig? _fakeRig;
  FakeLanPeersRig? _fakePeersRig;
  late final StatusController _controller;
  late final UpdateController _updates;

  @override
  void initState() {
    super.initState();
    final HostShell hostShell = Platform.isWindows
        ? WindowsHostShell()
        : NoopHostShell();
    if (widget.useFake) {
      final rig = FakeHardwareRig();
      _fakeRig = rig;
      final sync = SyncCoordinator(
        announcer: NoopSyncAnnouncer(),
        discovery: NoopSyncDiscovery(),
        hostBindAddress: InternetAddress.loopbackIPv4,
        forceEphemeralHostPort: true,
      );
      _fakePeersRig = FakeLanPeersRig(sync);
      // No automatic check in fake runs; "Check now" in Settings still asks GitHub.
      _updates = UpdateController(
        store: InMemoryUpdateStateStore(),
        autoCheck: false,
      );
      _controller = StatusController(
        bleDetector: rig.ble,
        midiDetector: rig.midi,
        settingsStore: InMemorySettingsStore(
          const AppSettings(
            deviceId: 'fake-local',
            deviceName: 'This PC (fake)',
            syncEnabled: true,
            hostMode: true,
          ),
        ),
        syncCoordinator: sync,
        hostShell: hostShell,
        connectionManager: FakeConnectionManager(rig: rig),
        ignoreAdapterOff: false,
      );
    } else {
      _updates = UpdateController(store: SharedPreferencesUpdateStateStore());
      _controller = StatusController(
        bleDetector: FlutterBluePlusBleDetector(),
        midiDetector: FlutterMidiCommandDetector(),
        settingsStore: SharedPreferencesSettingsStore(),
        syncCoordinator: SyncCoordinator(),
        hostShell: hostShell,
        connectionManager: MethodChannelConnectionManager(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MIDIBT Home',
      theme: buildAppTheme(),
      home: StatusScreen(
        controller: _controller,
        updateController: _updates,
        fakeRig: _fakeRig,
        fakePeersRig: _fakePeersRig,
      ),
    );
  }
}
