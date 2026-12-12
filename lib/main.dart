import 'package:material_ui/material_ui.dart';

import 'app/settings_store.dart';
import 'app/status_controller.dart';
import 'app/status_screen.dart';
import 'detect/ble_detector.dart';
import 'detect/budpro_detector.dart';
import 'detect/fake_detectors.dart';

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
  late final StatusController _controller;

  @override
  void initState() {
    super.initState();
    if (widget.useFake) {
      final rig = FakeHardwareRig();
      _fakeRig = rig;
      _controller = StatusController(
        bleDetector: rig.ble,
        midiDetector: rig.midi,
        settingsStore: InMemorySettingsStore(),
        ignoreAdapterOff: false,
      );
    } else {
      _controller = StatusController(
        bleDetector: FlutterBluePlusBleDetector(),
        midiDetector: FlutterMidiCommandDetector(),
        settingsStore: SharedPreferencesSettingsStore(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'MIDI Baton',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: StatusScreen(
        controller: _controller,
        fakeRig: _fakeRig,
      ),
    );
  }
}
