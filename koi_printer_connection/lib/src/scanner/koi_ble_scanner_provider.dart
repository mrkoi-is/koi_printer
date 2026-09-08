// coverage:ignore-file
// This file only forwards to the universal_ble platform channel. The host
// builds validate the concrete plugin wiring; scanner policy uses a fake port.

import 'package:koi_printer_connection/src/transport/koi_ble_transport.dart';
import 'package:universal_ble/universal_ble.dart';

/// BLE scanning provider used by the BLE scanner.
abstract interface class KoiBleScannerProvider {
  /// Starts BLE scanning.
  Future<void> startScan({Duration? timeout});

  /// Stream of individual scan results.
  Stream<BleDevice> get scanResults;

  /// Stops BLE scanning.
  Future<void> stopScan();
}

/// Production provider backed by `universal_ble`.
class KoiBleScannerProviderImpl implements KoiBleScannerProvider {
  /// Creates a provider.
  KoiBleScannerProviderImpl({KoiBleTransport? transport})
    : _transport = transport ?? UniversalBleTransport();

  final KoiBleTransport _transport;

  @override
  Future<void> startScan({Duration? timeout}) =>
      _transport.startScan(timeout: timeout);

  @override
  Stream<BleDevice> get scanResults => _transport.scanStream;

  @override
  Future<void> stopScan() => _transport.stopScan();
}
