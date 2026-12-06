import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_connection/src/adapter/koi_printer_adapter.dart';
import 'package:koi_printer_connection/src/model/koi_connection_config.dart';
import 'package:koi_printer_connection/src/model/koi_connection_exception.dart';
import 'package:koi_printer_connection/src/model/koi_connection_policy.dart';
import 'package:koi_printer_connection/src/model/koi_connection_types.dart';
import 'package:koi_printer_connection/src/transport/koi_classic_transport.dart';
import 'package:koi_printer_connection/src/transport/koi_io.dart';

/// 基于 `flutter_classic_bluetooth` 的经典蓝牙适配器。
///
/// Android 和桌面端使用 RFCOMM/SPP 协议通道。
/// iOS 端仅支持 MFi 协议字符串通信，显式拒绝非 MFi 标准的通用 SPP 配置。
class KoiClassicBtAdapter implements KoiPrinterAdapter {
  /// 创建经典蓝牙适配器。
  KoiClassicBtAdapter({
    KoiClassicTransport? transport,
    bool Function()? isIos,
  }) : _transport = transport ?? FlutterClassicBluetoothTransport(),
       _isIos = isIos ?? (() => Platform.isIOS),
       _policy = KoiConnectionPolicy.defaultPolicy;

  /// 使用自定义重试策略创建经典蓝牙适配器。
  KoiClassicBtAdapter.withPolicy({
    KoiClassicTransport? transport,
    bool Function()? isIos,
    KoiConnectionPolicy policy = KoiConnectionPolicy.defaultPolicy,
  }) : _transport = transport ?? FlutterClassicBluetoothTransport(),
       _isIos = isIos ?? (() => Platform.isIOS),
       // ignore: prefer_initializing_formals // public parameter name is API
       _policy = policy;
  @override
  int get sessionId => _generation;

  final KoiClassicTransport _transport;
  final bool Function() _isIos;
  final KoiConnectionPolicy _policy;
  final _stateController = StreamController<KoiConnectionState>.broadcast();
  final _hardwareController =
      StreamController<KoiPrinterHardwareState>.broadcast();

  KoiConnectionState _state = KoiConnectionState.disconnected;
  KoiClassicBluetoothConnectionConfig? _config;
  KoiClassicConnection? _connection;
  KoiByteStreamRouter? _router;
  StreamSubscription<bool>? _connectionSubscription;
  Future<void>? _reconnectTask;
  int? _reconnectGeneration;
  bool _manualDisconnect = true;
  bool _disposed = false;
  Future<void>? _disposeTask;
  int _generation = 0;

  @override
  KoiConnectionState get state => _state;

  @override
  Stream<KoiConnectionState> get stateStream => _stateController.stream;

  @override
  Stream<KoiPrinterHardwareState> get hardwareStateStream =>
      _hardwareController.stream;

  @override
  KoiConnectionPolicy get policy => _policy;

  @override
  KoiConnectionType get connectionType => KoiConnectionType.classicBluetooth;

  @override
  KoiConnectionConfig? get config => _config;

  @override
  bool get isReady => _state == KoiConnectionState.ready;

  @override
  Future<void> connect(KoiConnectionConfig rawConfig) async {
    if (_disposed) throw _cancelledConnection();
    policy.validate();
    rawConfig.validate();
    if (rawConfig is! KoiClassicBluetoothConnectionConfig) {
      throw const KoiConnectionException(
        code: KoiConnectionErrorCode.invalidConfiguration,
        operation: 'connect',
        message:
            'Classic adapter requires KoiClassicBluetoothConnectionConfig.',
      );
    }
    if (_isIos() &&
        (rawConfig.mfiProtocol == null ||
            rawConfig.mfiProtocol!.trim().isEmpty)) {
      throw const KoiConnectionException(
        code: KoiConnectionErrorCode.unsupported,
        operation: 'connect',
        message:
            'iOS Classic Bluetooth requires an MFi ExternalAccessory '
            'protocol string.',
      );
    }

    final generation = ++_generation;
    _manualDisconnect = false;

    try {
      await _cleanupLink(closeRemote: true);
      if (_isStale(generation)) throw _cancelledConnection();
      _config = rawConfig;
      _updateState(KoiConnectionState.connecting);

      final connection = await _transport.connect(rawConfig);
      if (_isStale(generation)) {
        await connection.close();
        throw _cancelledConnection();
      }

      _connection = connection;
      final router =
          KoiByteStreamRouter(
            writeTimeout: policy.writeTimeout,
            operationTimeout: policy.operationTimeout,
            onInvalidated: () {
              if (generation == _generation &&
                  !_manualDisconnect &&
                  !_disposed) {
                unawaited(_handleUnexpectedDisconnect(generation));
              }
            },
          )..attach(
            connection.input,
            onDone: () {
              if (!_manualDisconnect && generation == _generation) {
                unawaited(_handleUnexpectedDisconnect(generation));
              }
            },
          );
      _router = router;
      _connectionSubscription = connection.connectionState.listen((connected) {
        if (!connected && !_manualDisconnect && generation == _generation) {
          unawaited(_handleUnexpectedDisconnect(generation));
        }
      });
      _updateState(KoiConnectionState.ready);
    } on Object catch (error, stackTrace) {
      if (generation == _generation) {
        await _cleanupLink(closeRemote: true);
        _updateState(
          _disposed
              ? KoiConnectionState.disposed
              : KoiConnectionState.disconnected,
        );
      }
      throw KoiConnectionException.from(
        error,
        operation: 'connect',
        stackTrace: stackTrace,
      );
    }
  }

  @override
  Future<List<int>> sendAndReceive(
    List<int> bytes, {
    Duration timeout = const Duration(seconds: 2),
  }) async {
    _ensureReady('sendAndReceive');
    final connection = _connection!;
    Future<void> writer(List<int> bytes) async {
      await connection.write(bytes);
    }

    try {
      return await _router!.request(
        bytes,
        writer,
        timeout: timeout,
      );
    } on Object catch (error, stackTrace) {
      throw KoiConnectionException.from(
        error,
        operation: 'sendAndReceive',
        stackTrace: stackTrace,
      );
    }
  }

  @override
  /// ESC/POS compatibility only. Prefer the SDK protocol-aware queryStatus.
  Future<KoiPrinterHardwareState> queryHardwareState() async {
    if (!isReady) return KoiPrinterHardwareState.unknown;
    try {
      final response = await sendAndReceive(
        KoiEscPosStatusQuery.queryOfflineCause().toList(),
      );
      final result = _parseHardwareState(response);
      _hardwareController.add(result);
      return result;
    } on Object catch (error) {
      debugPrint('KoiClassicBtAdapter: queryHardwareState error: $error');
      _hardwareController.add(KoiPrinterHardwareState.unknown);
      return KoiPrinterHardwareState.unknown;
    }
  }

  KoiPrinterHardwareState _parseHardwareState(List<int> response) {
    if (response.isEmpty) return KoiPrinterHardwareState.unknown;
    final offline = KoiEscPosStatusQuery.parseOfflineCause(response.first);
    if (offline.coverOpen) return KoiPrinterHardwareState.coverOpen;
    if (offline.paperEnd) return KoiPrinterHardwareState.outOfPaper;
    if (offline.errorOccurred) return KoiPrinterHardwareState.error;
    return KoiPrinterHardwareState.ready;
  }

  @override
  Future<void> sendChunks(List<List<int>> chunks) async {
    _ensureReady('sendChunks');
    var confirmedBytes = 0;
    var attempted = false;
    final connection = _connection!;
    Future<void> writer(List<int> bytes) async {
      attempted = true;
      await connection.write(bytes);
      confirmedBytes += bytes.length;
    }

    try {
      await _router!.send(chunks, writer);
    } on Object catch (error, stackTrace) {
      throw KoiConnectionException.from(
        error,
        operation: 'write',
        stackTrace: stackTrace,
        bytesSent: confirmedBytes,
        mayHavePrinted: attempted,
      );
    }
  }

  void _ensureReady(String operation) {
    if (_disposed) throw _cancelledConnection();
    if (isReady && _connection != null) return;
    throw KoiConnectionException(
      code: KoiConnectionErrorCode.disconnected,
      operation: operation,
      message: 'Classic Bluetooth printer is not connected and ready.',
      retryable: true,
    );
  }

  Future<void> _handleUnexpectedDisconnect(int generation) async {
    if (_disposed || _manualDisconnect || generation != _generation) return;
    // Even when the remote endpoint has already dropped, close the plugin
    // wrapper so its stream subscriptions and native connection are disposed.
    await _cleanupLink(closeRemote: true);
    if (!_isReconnectCurrent(generation)) return;
    _updateState(
      _disposed ? KoiConnectionState.disposed : KoiConnectionState.disconnected,
    );
    final config = _config;
    if (config != null && config.autoReconnect) {
      unawaited(_scheduleReconnect(config, generation));
    }
  }

  Future<void> _scheduleReconnect(
    KoiClassicBluetoothConnectionConfig config,
    int generation,
  ) async {
    if (_reconnectTask != null && _reconnectGeneration == generation) return;
    final task = _reconnectLoop(config, generation);
    _reconnectTask = task;
    _reconnectGeneration = generation;
    try {
      await task;
    } finally {
      if (identical(_reconnectTask, task)) {
        _reconnectTask = null;
        _reconnectGeneration = null;
      }
    }
  }

  Future<void> _reconnectLoop(
    KoiClassicBluetoothConnectionConfig config,
    int generation,
  ) async {
    var reconnectGeneration = generation;
    for (var attempt = 0; attempt < policy.maxRetries; attempt++) {
      if (!_isReconnectCurrent(reconnectGeneration)) return;
      final delay = attempt == 0
          ? policy.autoReconnectInterval
          : policy.delayForRetry(attempt);
      await Future<void>.delayed(delay);
      if (!_isReconnectCurrent(reconnectGeneration)) return;
      final attemptGeneration = reconnectGeneration + 1;
      try {
        await connect(config);
        return;
      } on Object catch (error) {
        if (!_isReconnectCurrent(attemptGeneration)) return;
        reconnectGeneration = attemptGeneration;
        debugPrint(
          'KoiClassicBtAdapter: reconnect attempt ${attempt + 1} '
          'failed: $error',
        );
      }
    }
  }

  Future<void> _cleanupLink({required bool closeRemote}) async {
    final router = _router;
    _router = null;
    final connection = _connection;
    _connection = null;
    final subscription = _connectionSubscription;
    _connectionSubscription?.cancel().ignore();
    _connectionSubscription = null;
    await subscription?.cancel();
    await router?.dispose();
    if (closeRemote && connection != null) {
      try {
        await connection.close().timeout(policy.writeTimeout);
      } on Object catch (error) {
        debugPrint('Connection cleanup: $error');
      }
    }
  }

  bool _isStale(int generation) =>
      _disposed || _manualDisconnect || generation != _generation;

  bool _isReconnectCurrent(int generation) =>
      !_disposed && !_manualDisconnect && generation == _generation;

  KoiConnectionException _cancelledConnection() => const KoiConnectionException(
    code: KoiConnectionErrorCode.cancelled,
    operation: 'connect',
    message: 'Classic Bluetooth connection was cancelled.',
  );

  void _updateState(KoiConnectionState newState) {
    _state = newState;
    if (!_stateController.isClosed) _stateController.add(newState);
  }

  @override
  Future<void> disconnect() async {
    if (_disposed) {
      await _disposeTask;
      return;
    }
    _manualDisconnect = true;
    _generation++;
    await _cleanupLink(closeRemote: true);
    _updateState(
      _disposed ? KoiConnectionState.disposed : KoiConnectionState.disconnected,
    );
  }

  @override
  Future<void> dispose() {
    if (_disposeTask != null) return _disposeTask!;
    _disposed = true;
    _manualDisconnect = true;
    _generation++;
    _updateState(KoiConnectionState.disposed);
    return _disposeTask = _disposeResources();
  }

  Future<void> _disposeResources() async {
    await _cleanupLink(closeRemote: true);
    // Stream closure must not wait for externally paused observers.
    if (!_stateController.isClosed) _stateController.close().ignore();
    if (!_hardwareController.isClosed) _hardwareController.close().ignore();
  }
}
