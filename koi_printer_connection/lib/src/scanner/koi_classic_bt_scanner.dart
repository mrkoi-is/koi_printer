import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_classic_bluetooth/flutter_classic_bluetooth.dart';
import 'package:koi_printer_connection/src/model/koi_connection_config.dart';
import 'package:koi_printer_connection/src/model/koi_connection_types.dart';
import 'package:koi_printer_connection/src/model/koi_discovered_device.dart';
import 'package:koi_printer_connection/src/transport/koi_classic_transport.dart';

/// Classic Bluetooth scanner based on the plugin's paired-device API.
///
/// iOS exposes connected MFi accessories through this API; it does not expose
/// generic Classic SPP discovery.
class KoiClassicBtScanner {
  /// Creates a Classic Bluetooth scanner.
  KoiClassicBtScanner({KoiClassicBluetoothProvider? provider})
    : _provider = provider ?? FlutterClassicBluetoothProvider();

  final KoiClassicBluetoothProvider _provider;

  /// Emits paired devices, or connected MFi accessories on iOS.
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
