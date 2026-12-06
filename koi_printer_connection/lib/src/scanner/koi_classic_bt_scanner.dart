import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_classic_bluetooth/flutter_classic_bluetooth.dart';
import 'package:koi_printer_connection/src/model/koi_connection_config.dart';
import 'package:koi_printer_connection/src/model/koi_connection_types.dart';
import 'package:koi_printer_connection/src/model/koi_discovered_device.dart';
import 'package:koi_printer_connection/src/transport/koi_classic_transport.dart';

/// 基于已配对设备 API 的经典蓝牙扫描器。
///
/// iOS 环境下通过该 API 暴露连结的 MFi 外设，暂不支持通用 SPP 广播搜索。
class KoiClassicBtScanner {
  /// 创建经典蓝牙扫描器。
  KoiClassicBtScanner({KoiClassicBluetoothProvider? provider})
    : _provider = provider ?? FlutterClassicBluetoothProvider();

  final KoiClassicBluetoothProvider _provider;

  /// 扫描并输出已配对的蓝牙设备（iOS 下为连接的 MFi 外设）。
  Stream<KoiDiscoveredDevice> scan({
    Duration timeout = const Duration(seconds: 5),
  }) {
    final controller = StreamController<KoiDiscoveredDevice>();

    controller.onListen = () async {
      try {
        final devices = await _provider.getPairedDevices().timeout(timeout);
        for (final device in devices) {
          final name = device.displayName;
          final protocol = Platform.isIOS
              ? (device.uuids.isEmpty ? null : device.uuids.first)
              : _sppUuid(device.uuids);
          controller.add(
            KoiDiscoveredDevice(
              name: name,
              deviceId: device.address,
              connectionType: KoiConnectionType.classicBluetooth,
              config: KoiClassicBluetoothConnectionConfig(
                deviceName: name,
                address: device.address,
                serviceUuid: Platform.isIOS ? null : protocol,
                mfiProtocol: Platform.isIOS ? protocol : null,
              ),
            ),
          );
        }
      } on Object catch (error) {
        debugPrint('KoiClassicBtScanner: getPairedDevices error: $error');
        if (!controller.isClosed) controller.addError(error);
      } finally {
        if (!controller.isClosed) await controller.close();
      }
    };

    return controller.stream;
  }

  /// Paired-device lookup is immediate; this exists for API symmetry.
  Future<void> stopScan() async {}

  String? _sppUuid(List<String> uuids) {
    for (final uuid in uuids) {
      if (uuid.trim().toLowerCase() == BtcUuid.spp.toLowerCase()) {
        return BtcUuid.spp;
      }
    }
    return null;
  }
}
