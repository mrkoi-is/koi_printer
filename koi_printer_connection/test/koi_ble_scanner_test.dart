import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';
import 'package:koi_printer_connection/src/scanner/koi_ble_scanner_provider.dart';
import 'package:universal_ble/universal_ble.dart';

void main() {
  late FakeBleScannerProvider provider;
  late KoiBleScanner scanner;

  setUp(() {
    provider = FakeBleScannerProvider();
    scanner = KoiBleScanner(provider: provider);
  });

  tearDown(() async {
    await provider.dispose();
  });

  test('deduplicates devices and returns typed BLE configs', () async {
    final future = scanner
        .scan(timeout: const Duration(seconds: 1))
        .take(2)
        .toList();
    provider.results.add(_device('ble-1', 'Printer 1'));
    provider.results.add(_device('ble-1', 'Printer 1'));
    provider.results.add(_device('ble-2', 'Printer 2'));

    final devices = await future;
    expect(devices.map((device) => device.deviceId), ['ble-1', 'ble-2']);
    expect(
      devices.every((device) => device.config is KoiBleConnectionConfig),
      isTrue,
    );
    expect(provider.startCalls, 1);
  });

  test('can include unnamed devices when withNames is false', () async {
    final future = scanner
        .scan(
          timeout: const Duration(seconds: 1),
          withNames: false,
        )
        .take(1)
        .toList();
    provider.results.add(_device('ble-1', null));

    final devices = await future;
    expect(devices.single.name, 'Unknown');
  });

  test('withNames filters unnamed advertisements by default', () async {
    final future = scanner
        .scan(timeout: const Duration(milliseconds: 10))
        .toList();
    provider.results.add(_device('ble-1', null));

    expect(await future, isEmpty);
    expect(provider.stopCalls, 1);
  });

  test('stopScan delegates to the provider', () async {
    await scanner.stopScan();
    expect(provider.stopCalls, 1);
  });

  test('stopScan closes an active scan stream', () async {
    final stream = scanner.scan(timeout: const Duration(seconds: 1));
    final result = stream.toList();

    await Future<void>.delayed(Duration.zero);
    await scanner.stopScan();

    expect(await result, isEmpty);
    expect(provider.stopCalls, 1);
  });

  test('uses the production provider when no provider is injected', () async {
    final defaultScanner = KoiBleScanner();
    expect(defaultScanner, isNotNull);
  });

  test(
    'reports provider start and stop failures without leaking the scan',
    () async {
      final failingProvider = FailingBleScannerProvider();
      final failingScanner = KoiBleScanner(provider: failingProvider);
      addTearDown(failingProvider.dispose);

      await expectLater(
        failingScanner.scan(timeout: const Duration(milliseconds: 10)),
        emitsError(isStateError),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(failingProvider.stopCalls, greaterThanOrEqualTo(1));
    },
  );
}

BleDevice _device(String id, String? name) => BleDevice(
  deviceId: id,
  name: name,
  rssi: -42,
);

class FakeBleScannerProvider implements KoiBleScannerProvider {
  final results = StreamController<BleDevice>.broadcast();
  int startCalls = 0;
  int stopCalls = 0;

  @override
  Stream<BleDevice> get scanResults => results.stream;

  @override
  Future<void> startScan({Duration? timeout}) async {
    startCalls++;
  }

  @override
  Future<void> stopScan() async {
    stopCalls++;
  }

  Future<void> dispose() => results.close();
}

class FailingBleScannerProvider implements KoiBleScannerProvider {
  final results = StreamController<BleDevice>.broadcast();
  int stopCalls = 0;

  @override
  Stream<BleDevice> get scanResults => results.stream;

  @override
  Future<void> startScan({Duration? timeout}) async {
    throw StateError('scan failed');
  }

  @override
  Future<void> stopScan() async {
    stopCalls++;
    throw StateError('stop failed');
  }

  Future<void> dispose() => results.close();
}
