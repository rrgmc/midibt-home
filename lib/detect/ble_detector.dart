import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../platform/windows/windows_ble_system_devices.dart';
import 'ble_signals.dart';

/// Passive BLE detector backed by `flutter_blue_plus` (and `flutter_blue_plus_winrt`
/// on Windows via Flutter's federated plugin registration).
///
/// Hard rule: this class NEVER calls `device.connect()`.
class FlutterBluePlusBleDetector implements BleDetector {
  final StreamController<BleSnapshot> _controller =
      StreamController<BleSnapshot>.broadcast();
  final Map<String, BleAdvert> _advertsById = {};

  BleSnapshot _current = const BleSnapshot();
  StreamSubscription<BluetoothAdapterState>? _adapterSub;
  StreamSubscription<bool>? _isScanningSub;
  StreamSubscription<List<ScanResult>>? _scanResultsSub;

  @override
  BleSnapshot get current => _current;

  @override
  Stream<BleSnapshot> get snapshots => _controller.stream;

  void _emit(BleSnapshot next) {
    _current = next;
    if (!_controller.isClosed) {
      _controller.add(next);
    }
  }

  @override
  Future<void> start() async {
    _adapterSub?.cancel();
    _adapterSub = FlutterBluePlus.adapterState.listen(
      (state) {
        _emit(_current.copyWith(adapterState: state.name));
      },
      onError: (Object error) {
        _emit(_current.copyWith(adapterState: 'error: $error'));
      },
    );

    _isScanningSub?.cancel();
    _isScanningSub = FlutterBluePlus.isScanning.listen(
      (scanning) {
        _emit(_current.copyWith(isScanning: scanning));
      },
      onError: (_) {},
    );

    _scanResultsSub?.cancel();
    _scanResultsSub = FlutterBluePlus.scanResults.listen(
      (results) {
        for (final r in results) {
          final id = r.device.remoteId.str;
          _advertsById[id] = BleAdvert(
            remoteId: id,
            advName: r.advertisementData.advName,
            platformName: r.device.platformName,
            rssi: r.rssi,
            serviceUuids: r.advertisementData.serviceUuids
                .map((g) => g.str128.toLowerCase())
                .toList(growable: false),
            // Use the time this advert was received: the stream re-sends
            // every result of the current scan on each new advert.
            lastSeen: r.timeStamp,
          );
        }
        final sorted = _advertsById.values.toList()
          ..sort((a, b) => b.lastSeen.compareTo(a.lastSeen));
        _emit(_current.copyWith(adverts: sorted));
      },
      onError: (Object error) {
        _emit(_current.copyWith(scanError: '$error'));
      },
    );

    await refreshSystemDevices();
  }

  @override
  Future<void> refreshSystemDevices() async {
    try {
      final List<BleSystemDevice> mapped;
      if (!kIsWeb && Platform.isWindows) {
        mapped = await WindowsBleSystemDevices.getConnectedDevices(
          serviceUuids: const [kBleMidiServiceUuid],
        );
      } else {
        final devices = await FlutterBluePlus.systemDevices([
          Guid(kBleMidiServiceUuid),
        ]);
        mapped = devices
            .map(
              (d) => BleSystemDevice(
                remoteId: d.remoteId.str,
                name: d.advName,
                platformName: d.platformName,
              ),
            )
            .toList(growable: false);
      }
      _emit(
        _current.copyWith(
          systemMidiDevices: mapped,
          clearSystemDevicesError: true,
          systemDevicesCheckedAt: DateTime.now(),
        ),
      );
    } catch (e) {
      _emit(
        _current.copyWith(
          systemMidiDevices: const [],
          systemDevicesError: '$e',
          systemDevicesCheckedAt: DateTime.now(),
        ),
      );
    }
  }

  @override
  Future<void> startPassiveScan({
    bool filterByMidiService = true,
    Duration duration = const Duration(seconds: 4),
  }) async {
    _emit(_current.copyWith(clearScanError: true));
    try {
      await FlutterBluePlus.startScan(
        withServices: filterByMidiService
            ? [Guid(kBleMidiServiceUuid)]
            : const [],
        timeout: duration,
      );
    } catch (e) {
      _emit(_current.copyWith(scanError: '$e'));
    }
  }

  @override
  Future<void> stopScan() async {
    try {
      await FlutterBluePlus.stopScan();
    } catch (e) {
      _emit(_current.copyWith(scanError: '$e'));
    }
  }

  @override
  void clearAdverts() {
    _advertsById.clear();
    _emit(_current.copyWith(adverts: const [], clearScanError: true));
  }

  @override
  Future<void> dispose() async {
    await stopScan();
    await _adapterSub?.cancel();
    await _isScanningSub?.cancel();
    await _scanResultsSub?.cancel();
    await _controller.close();
  }
}
