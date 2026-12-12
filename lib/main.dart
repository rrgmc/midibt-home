import 'package:material_ui/material_ui.dart';

import 'app/spike_screen.dart';
import 'detect/ble_detector.dart';
import 'detect/budpro_detector.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MidibtSpikeApp());
}

class MidibtSpikeApp extends StatelessWidget {
  const MidibtSpikeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'midibt-poc1',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: SpikeScreen(
        bleDetector: FlutterBluePlusBleDetector(),
        midiDetector: FlutterMidiCommandDetector(),
      ),
    );
  }
}
