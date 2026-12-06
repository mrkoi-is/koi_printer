import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:koi_printer_connection/src/model/koi_connection_config.dart';
import 'package:koi_printer_connection/src/model/koi_connection_types.dart';
import 'package:koi_printer_connection/src/model/koi_discovered_device.dart';
import 'package:koi_printer_connection/src/scanner/koi_ble_scanner_provider.dart';

/// BLE 低功耗蓝牙设备扫描器。
class KoiBleScanner {
  /// 创建 BLE 设备扫描器。
  KoiBleScanner({KoiBleScannerProvider? provider})
    : _provider = provider ?? KoiBleScannerProviderImpl();

  final KoiBleScannerProvider _provider;
  _KoiBleScanSession? _activeSession;
  Future<void> _lifecycle = Future<void>.value();

  /// 扫描 BLE 打印机设备并去重。
  Stream<KoiDiscoveredDevice> scan({
    Duration timeout = const Duration(seconds: 5),
    bool withNames = true,
  }) {
    final controller = StreamController<KoiDiscoveredDevice>();
    final session = _KoiBleScanSession(controller);
    final previousSession = _activeSession;
    _activeSession = session;

    controller.onListen = () {
      unawaited(
        _serializeLifecycle(() async {
          if (!identical(_activeSession, session)) {
            session.stopping = true;
            await session.closeWithoutStoppingProvider();
            return;
          }
          if (previousSession != null) {
            await _stopSession(previousSession);
          }
          if (session.stopping || !identical(_activeSession, session)) {
            session.stopping = true;
            await session.closeWithoutStoppingProvider();
            return;
          }

          session.subscription = _provider.scanResults.listen((device) {
            final name = device.name?.trim() ?? '';
            if (withNames && name.isEmpty) return;
            final id = device.deviceId;
            if (!session.seenIds.add(id)) return;

            if (!controller.isClosed) {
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
            }
          });

          try {
            await _provider.startScan(timeout: timeout);
            session.providerStarted = true;
          } on Object catch (error, stackTrace) {
            if (!controller.isClosed) {
              controller.addError(error, stackTrace);
            }
            await _stopSession(session, forceProviderStop: true);
            return;
          }

          if (session.stopping || !identical(_activeSession, session)) {
            await _stopSession(session);
            return;
          }
          session.timer = Timer(
            timeout,
            () => unawaited(_scheduleStop(session)),
          );
        }),
      );
    };

    controller.onCancel = () {
      if (session.stopping) return Future<void>.value();
      return _scheduleStop(session);
    };
    return controller.stream;
  }

  /// 停止当前正在进行的扫描。
  Future<void> stopScan() async {
    final session = _activeSession;
    if (session != null) {
      await _scheduleStop(session);
      return;
    }
    await _serializeLifecycle(_stopProviderSafely);
  }

  Future<void> _scheduleStop(_KoiBleScanSession session) {
    session.stopping = true;
    return _serializeLifecycle(() => _stopSession(session));
  }

  Future<void> _stopSession(
    _KoiBleScanSession session, {
    bool forceProviderStop = false,
  }) async {
    if (session.stopped) return;
    session.stopping = true;
    session.timer?.cancel();
    session.timer = null;
    await session.subscription?.cancel();
    session.subscription = null;
    if (session.providerStarted || forceProviderStop) {
      await _stopProviderSafely();
      session.providerStarted = false;
    }
    await session.closeWithoutStoppingProvider();
    session.stopped = true;
    if (identical(_activeSession, session)) {
      _activeSession = null;
    }
  }

  Future<void> _stopProviderSafely() async {
    try {
      await _provider.stopScan();
    } on Object catch (error) {
      debugPrint('KoiBleScanner: stopScan error: $error');
    }
  }

  Future<void> _serializeLifecycle(Future<void> Function() operation) {
    final result = _lifecycle.then((_) => operation());
    _lifecycle = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }
}

class _KoiBleScanSession {
  _KoiBleScanSession(this.controller);

  final StreamController<KoiDiscoveredDevice> controller;
  final seenIds = <String>{};
  StreamSubscription<dynamic>? subscription;
  Timer? timer;
  bool providerStarted = false;
  bool stopping = false;
  bool stopped = false;

  Future<void> closeWithoutStoppingProvider() async {
    timer?.cancel();
    timer = null;
    await subscription?.cancel();
    subscription = null;
    if (!controller.isClosed) {
      // close() 会等待外部订阅者取消或恢复；把它加入生命周期队列会让
      // 未监听或暂停的旧流阻塞下一次扫描。
      unawaited(controller.close());
    }
  }
}
