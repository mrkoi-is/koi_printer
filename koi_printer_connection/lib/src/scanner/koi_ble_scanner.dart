import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:koi_printer_connection/src/model/koi_connection_config.dart';
import 'package:koi_printer_connection/src/model/koi_connection_types.dart';
import 'package:koi_printer_connection/src/model/koi_discovered_device.dart';
import 'package:koi_printer_connection/src/scanner/koi_ble_scanner_provider.dart';

/// BLE device scanner backed by `universal_ble`.
class KoiBleScanner {
  /// Creates a BLE scanner.
  KoiBleScanner({KoiBleScannerProvider? provider})
    : _provider = provider ?? KoiBleScannerProviderImpl();

  final KoiBleScannerProvider _provider;
  Future<void> Function()? _activeStop;
  Object? _activeScanToken;

  /// Scans for BLE printers and deduplicates by platform device identifier.
  Stream<KoiDiscoveredDevice> scan({
    Duration timeout = const Duration(seconds: 5),
    bool withNames = true,
  }) {
    final controller = StreamController<KoiDiscoveredDevice>();
    final seenIds = <String>{};
    StreamSubscription<dynamic>? subscription;
    Timer? timer;
    var stopping = false;
    final scanToken = Object();

    Future<void> stopAndClose() async {
      if (stopping) return;
      stopping = true;
      timer?.cancel();
      await subscription?.cancel();
      subscription = null;
      try {
        await _provider.stopScan();
      } on Object catch (error) {
        debugPrint('KoiBleScanner: stopScan error: $error');
      }
      if (!controller.isClosed) await controller.close();
      if (identical(_activeScanToken, scanToken)) {
        _activeScanToken = null;
        _activeStop = null;
      }
    }

    final previousStop = _activeStop;
    if (previousStop != null) unawaited(previousStop());
    _activeScanToken = scanToken;
    _activeStop = stopAndClose;

    controller.onListen = () {
      subscription = _provider.scanResults.listen((device) {
        final name = device.name?.trim() ?? '';
        if (withNames && name.isEmpty) return;
        final id = device.deviceId;
        if (!seenIds.add(id)) return;

        controller.add(
          KoiDiscoveredDevice(
            name: name.isEmpty ? 'Unknown' : name,
            deviceId: id,
            connectionType: KoiConnectionType.ble,
            rssi: device.rssi,
            config: KoiBleConnectionConfig(
              deviceName: name.isEmpty ? 'Unknown' : name,
              deviceId: id,
            ),
          ),
        );
      });

      unawaited(
        _provider.startScan(timeout: timeout).catchError((Object error) async {
          if (!controller.isClosed) controller.addError(error);
          await stopAndClose();
        }),
      );
      timer = Timer(timeout, stopAndClose);
    };

    controller.onCancel = stopAndClose;
    return controller.stream;
  }

  /// Stops an active scan.
  Future<void> stopScan() async {
    final activeStop = _activeStop;
    if (activeStop != null) {
      await activeStop();
      return;
    }
    try {
      await _provider.stopScan();
    } on Object catch (error) {
      debugPrint('KoiBleScanner: stopScan error: $error');
    }
  }
}
