import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midibt_home/app/settings_store.dart';
import 'package:midibt_home/app/status_controller.dart';
import 'package:midibt_home/connect/connection_manager.dart';
import 'package:midibt_home/connect/fake_connection_manager.dart';
import 'package:midibt_home/core/app_settings.dart';
import 'package:midibt_home/core/connection_actions.dart';
import 'package:midibt_home/core/status_model.dart';
import 'package:midibt_home/detect/fake_detectors.dart';

const _all = ConnectionSupport(
  actions: {
    ConnectionAction.connect,
    ConnectionAction.release,
    ConnectionAction.pair,
    ConnectionAction.forget,
    ConnectionAction.openBluetoothSettings,
    ConnectionAction.openMidiSetup,
  },
  needTarget: {
    ConnectionAction.connect,
    ConnectionAction.pair,
    ConnectionAction.forget,
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('availableConnectionActions', () {
    List<ConnectionAction> actions(
      LocalStatusKind local, {
      LocalStatusKind? display,
      bool hasTarget = true,
      ConnectionSupport support = _all,
    }) => availableConnectionActions(
      support: support,
      localKind: local,
      displayKind: display ?? local,
      hasTarget: hasTarget,
    );

    test('free: connect and pair, never release', () {
      expect(actions(LocalStatusKind.free), [
        ConnectionAction.connect,
        ConnectionAction.pair,
        ConnectionAction.forget,
        ConnectionAction.openBluetoothSettings,
        ConnectionAction.openMidiSetup,
      ]);
    });

    test('free from the shared snapshot counts as free', () {
      expect(
        actions(
          LocalStatusKind.takenByOtherOrOff,
          display: LocalStatusKind.free,
        ),
        contains(ConnectionAction.connect),
      );
    });

    test('held here over Bluetooth: release, never connect or pair', () {
      final result = actions(LocalStatusKind.heldByThisDeviceBle);
      expect(result, contains(ConnectionAction.release));
      expect(result, isNot(contains(ConnectionAction.connect)));
      expect(result, isNot(contains(ConnectionAction.pair)));
    });

    test('held through the Bud Pro: no link action', () {
      expect(actions(LocalStatusKind.heldByThisDeviceBudPro), [
        ConnectionAction.openBluetoothSettings,
        ConnectionAction.openMidiSetup,
      ]);
    });

    for (final kind in [
      LocalStatusKind.takenByKnownDevice,
      LocalStatusKind.takenByOtherOrOff,
      LocalStatusKind.multipleHolders,
    ]) {
      test('taken ($kind): no connect, release or pair', () {
        final result = actions(kind);
        expect(result, isNot(contains(ConnectionAction.connect)));
        expect(result, isNot(contains(ConnectionAction.release)));
        expect(result, isNot(contains(ConnectionAction.pair)));
      });
    }

    test('unknown (Bluetooth off): only the OS screens', () {
      expect(actions(LocalStatusKind.unknown), [
        ConnectionAction.openBluetoothSettings,
        ConnectionAction.openMidiSetup,
      ]);
    });

    test('actions that need the remote ID hide without one', () {
      expect(actions(LocalStatusKind.free, hasTarget: false), [
        ConnectionAction.openBluetoothSettings,
        ConnectionAction.openMidiSetup,
      ]);
    });

    test('a picker connect (Apple) needs no remote ID', () {
      const picker = ConnectionSupport(actions: {ConnectionAction.connect});
      expect(actions(LocalStatusKind.free, hasTarget: false, support: picker), [
        ConnectionAction.connect,
      ]);
    });

    test('unsupported actions never show', () {
      expect(
        actions(LocalStatusKind.free, support: ConnectionSupport.none),
        isEmpty,
      );
    });
  });

  group('connectionHelpText', () {
    DerivedStatus status(LocalStatusKind kind) => DerivedStatus(
      kind: kind,
      severity: StatusSeverity.grey,
      title: 't',
      detail: 'd',
      helpText: 'manual steps',
      budProStatus: BudProLinkStatus.absent,
      derivedAt: DateTime(2026),
    );

    test('held here: names Release when shown', () {
      expect(
        connectionHelpText(status(LocalStatusKind.heldByThisDeviceBle), [
          ConnectionAction.release,
          ConnectionAction.forget,
        ]),
        startsWith('Tap Release'),
      );
    });

    test('held here with only Bluetooth settings: names forgetting there', () {
      expect(
        connectionHelpText(status(LocalStatusKind.heldByThisDeviceBle), [
          ConnectionAction.openBluetoothSettings,
        ]),
        startsWith('Tap Bluetooth settings and forget the WIDI Uhost'),
      );
    });

    test('held here without Release: names Forget when shown', () {
      expect(
        connectionHelpText(status(LocalStatusKind.heldByThisDeviceBle), [
          ConnectionAction.forget,
          ConnectionAction.openBluetoothSettings,
        ]),
        startsWith('Tap Forget'),
      );
    });

    test('free: names Connect when shown', () {
      expect(
        connectionHelpText(status(LocalStatusKind.free), [
          ConnectionAction.connect,
        ]),
        startsWith('Tap Connect'),
      );
    });

    test('Apple free: Connect pairs, and the OS takes it back', () {
      for (final platform in ['ios', 'macos']) {
        expect(
          connectionHelpText(status(LocalStatusKind.free), [
            ConnectionAction.connect,
          ], platform: platform),
          contains('until you forget it'),
        );
      }
      expect(
        connectionHelpText(status(LocalStatusKind.free), [
          ConnectionAction.connect,
        ], platform: 'android'),
        startsWith('Tap Connect to take it'),
      );
    });

    test('Windows: Connect pairs; Forget stops the PC taking it back', () {
      expect(
        connectionHelpText(status(LocalStatusKind.free), [
          ConnectionAction.connect,
          ConnectionAction.forget,
        ], platform: 'windows'),
        contains('Windows MIDI Services connects it'),
      );
      expect(
        connectionHelpText(status(LocalStatusKind.heldByThisDeviceBle), [
          ConnectionAction.forget,
          ConnectionAction.openBluetoothSettings,
        ], platform: 'windows'),
        startsWith('Tap Forget so another device can connect'),
      );
    });

    test('Windows with MIDI Services: Release, and Connect keeps it', () {
      expect(
        connectionHelpText(
          status(LocalStatusKind.free),
          [ConnectionAction.connect, ConnectionAction.forget],
          platform: 'windows',
          releaseSupported: true,
        ),
        contains('until you tap Release'),
      );
      expect(
        connectionHelpText(
          status(LocalStatusKind.heldByThisDeviceBle),
          [
            ConnectionAction.release,
            ConnectionAction.forget,
            ConnectionAction.openBluetoothSettings,
          ],
          platform: 'windows',
          releaseSupported: true,
        ),
        allOf(
          startsWith('Tap Release so another device can connect'),
          contains('until you tap Connect'),
        ),
      );
    });

    test('without buttons, the manual steps stay', () {
      for (final kind in LocalStatusKind.values) {
        expect(connectionHelpText(status(kind), const []), 'manual steps');
      }
    });

    test('taken elsewhere: Forget here does not free it', () {
      expect(
        connectionHelpText(status(LocalStatusKind.takenByOtherOrOff), [
          ConnectionAction.forget,
        ]),
        'manual steps',
      );
    });
  });

  group('MethodChannelConnectionManager', () {
    const channel = MethodChannel('test/connection');
    final calls = <MethodCall>[];
    late Object? Function(MethodCall) handler;

    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            return handler(call);
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('parses capabilities and ignores unknown names', () async {
      handler = (_) => {
        'actions': ['connect', 'openBluetoothSettings', 'teleport'],
        'needTarget': ['connect'],
      };
      final manager = MethodChannelConnectionManager(channel: channel);
      await manager.refresh();
      expect(manager.support.actions, {
        ConnectionAction.connect,
        ConnectionAction.openBluetoothSettings,
      });
      expect(manager.support.needTarget, {ConnectionAction.connect});
    });

    test('a runner without the channel supports nothing', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      final manager = MethodChannelConnectionManager(channel: channel);
      await manager.refresh();
      expect(manager.support.actions, isEmpty);
      final result = await manager.openBluetoothSettings();
      expect(result.ok, isFalse);
    });

    test('connect sends the target and timeout; reads ok/message', () async {
      handler = (_) => {'ok': false, 'message': 'busy'};
      final manager = MethodChannelConnectionManager(channel: channel);
      final result = await manager.connect(
        const ConnectionTarget(remoteId: 'AA:BB', name: 'WIDI Uhost'),
        timeout: const Duration(seconds: 3),
      );
      expect(result.ok, isFalse);
      expect(result.message, 'busy');
      expect(calls.single.method, 'connect');
      expect(calls.single.arguments, {
        'remoteId': 'AA:BB',
        'name': 'WIDI Uhost',
        'timeoutMs': 3000,
      });
    });

    test('a platform error becomes a failed result', () async {
      handler = (_) => throw PlatformException(code: 'x', message: 'denied');
      final manager = MethodChannelConnectionManager(channel: channel);
      final result = await manager.release(
        const ConnectionTarget(name: 'WIDI Uhost'),
      );
      expect(result.ok, isFalse);
      expect(result.message, 'denied');
    });
  });

  group('StatusController connection actions', () {
    late FakeHardwareRig rig;
    late FakeConnectionManager manager;
    late StatusController controller;

    Future<void> start(FakeScenario scenario) async {
      rig = FakeHardwareRig(initialScenario: scenario);
      manager = FakeConnectionManager(rig: rig, delay: Duration.zero);
      controller = StatusController(
        bleDetector: rig.ble,
        midiDetector: rig.midi,
        settingsStore: InMemorySettingsStore(const AppSettings()),
        connectionManager: manager,
        ignoreAdapterOff: false,
        enablePeriodicTimers: false,
      );
      await controller.start();
    }

    tearDown(() {
      controller.dispose();
      rig.dispose();
    });

    test('connect while free takes the Uhost, then release frees it', () async {
      await start(FakeScenario.uhostFree);
      expect(controller.connectionActions, contains(ConnectionAction.connect));

      final connected = await controller.runConnectionAction(
        ConnectionAction.connect,
      );
      expect(connected.ok, isTrue);
      expect(controller.localStatus.kind, LocalStatusKind.heldByThisDeviceBle);
      expect(controller.connectionActions, contains(ConnectionAction.release));

      final released = await controller.runConnectionAction(
        ConnectionAction.release,
      );
      expect(released.ok, isTrue);
      expect(controller.localStatus.kind, LocalStatusKind.free);
      expect(manager.calls, ['connect', 'release']);
    });

    test('connect is refused while the Uhost is not free', () async {
      await start(FakeScenario.takenOrOff);
      final result = await controller.runConnectionAction(
        ConnectionAction.connect,
      );
      expect(result.ok, isFalse);
      expect(manager.calls, isEmpty);
    });

    test('release is refused while the Bud Pro holds it', () async {
      await start(FakeScenario.budProActive);
      final result = await controller.runConnectionAction(
        ConnectionAction.release,
      );
      expect(result.ok, isFalse);
      expect(manager.calls, isEmpty);
    });

    test('nothing runs on start or on status changes', () async {
      await start(FakeScenario.uhostFree);
      rig.applyScenario(FakeScenario.takenOrOff);
      rig.applyScenario(FakeScenario.uhostFree);
      await controller.scanNow();
      expect(manager.calls, isEmpty);
    });
  });

  testWidgets('a connect that never answers is cancelled after the timeout', (
    tester,
  ) async {
    final rig = FakeHardwareRig(initialScenario: FakeScenario.uhostFree);
    final manager = FakeConnectionManager(rig: rig, delay: Duration.zero)
      ..hangOnConnect = true;
    final controller = StatusController(
      bleDetector: rig.ble,
      midiDetector: rig.midi,
      settingsStore: InMemorySettingsStore(const AppSettings()),
      connectionManager: manager,
      ignoreAdapterOff: false,
      enablePeriodicTimers: false,
    );
    await controller.start();

    ConnectionResult? result;
    final pending = controller.runConnectionAction(ConnectionAction.connect);
    pending.then((r) => result = r);
    await tester.pump();
    expect(controller.runningConnectionAction, ConnectionAction.connect);

    // A second tap while one runs is refused.
    final second = await controller.runConnectionAction(ConnectionAction.pair);
    expect(second.ok, isFalse);

    await tester.pump(kConnectTimeout + const Duration(seconds: 6));
    await tester.pump();
    expect(result?.ok, isFalse);
    expect(manager.calls, ['connect', 'cancelConnect']);
    expect(controller.runningConnectionAction, isNull);

    controller.dispose();
    rig.dispose();
  });
}
