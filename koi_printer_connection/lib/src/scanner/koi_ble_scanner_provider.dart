// coverage:ignore-file
// This file only forwards to the universal_ble platform channel. The host
// builds validate the concrete plugin wiring; scanner policy uses a fake port.

import 'package:koi_printer_connection/src/transport/koi_ble_transport.dart';
import 'package:universal_ble/universal_ble.dart';

/// BLE 扫描 Provider 接口，用于抽象与适配 BLE 扫描库。
abstract interface class KoiBleScannerProvider {
  /// 开始 BLE 扫描。
  Future<void> startScan({Duration? timeout});

  /// 扫描结果流。
  Stream<BleDevice> get scanResults;

  /// 停止 BLE 扫描。
  Future<void> stopScan();
}

/// 基于 `universal_ble` 的生产环境 Provider 实现。
class KoiBleScannerProviderImpl implements KoiBleScannerProvider {
  /// 创建 Provider 实例。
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
