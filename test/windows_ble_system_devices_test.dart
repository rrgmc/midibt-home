import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midibt_home/detect/ble_signals.dart';
import 'package:midibt_home/platform/windows/windows_ble_system_devices.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('midibt_home/windows_ble_system_devices_test');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('passes serviceUuids and parses connected BLE devices', () async {
    MethodCall? captured;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          captured = call;
          return <Object?>[
            <Object?, Object?>{
              'remoteId': 'AA:BB:CC:DD:EE:FF',
              'name': 'WIDI Uhost',
              'platformName': 'WIDI Uhost',
            },
            <Object?, Object?>{}, // empty entry should be skipped
          ];
        });

    final devices = await WindowsBleSystemDevices.getConnectedDevices(
      serviceUuids: const [kBleMidiServiceUuid],
      methodChannel: channel,
    );

    expect(captured?.method, 'getConnectedDevices');
    expect(captured?.arguments, <String, Object>{
      'serviceUuids': const [kBleMidiServiceUuid],
    });
    expect(devices, hasLength(1));
    expect(devices.single.remoteId, 'AA:BB:CC:DD:EE:FF');
    expect(devices.single.name, 'WIDI Uhost');
    expect(devices.single.displayName, 'WIDI Uhost');
  });

  test('returns empty list on null platform response', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => null);

    final devices = await WindowsBleSystemDevices.getConnectedDevices(
      serviceUuids: const [kBleMidiServiceUuid],
      methodChannel: channel,
    );

    expect(devices, isEmpty);
  });
}
