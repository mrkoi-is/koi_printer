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

/// Classic Bluetooth adapter backed by `flutter_classic_bluetooth`.
///
/// Android and desktop use RFCOMM/SPP. iOS only accepts an MFi protocol string
/// and therefore rejects generic non-MFi SPP configurations explicitly.
class KoiClassicBtAdapter implements KoiPrinterAdapter {
  /// Creates a Classic Bluetooth adapter.
  KoiClassicBtAdapter({
    KoiClassicTransport? transport,
    bool Function()? isIos,
  }) : _transport = transport ?? FlutterClassicBluetoothTransport(),
       _isIos = isIos ?? (() => Platform.isIOS),
       _policy = KoiConnectionPolicy.defaultPolicy;

  /// Creates a Classic adapter with a custom retry policy.
  KoiClassicBtAdapter.withPolicy({
    KoiClassicTransport? transport,
    bool Function()? isIos,
    KoiConnectionPolicy policy = KoiConnectionPolicy.defaultPolicy,
  }) : _transport = transport ?? FlutterClassicBluetoothTransport(),
       _isIos = isIos ?? (() => Platform.isIOS),
       // ignore: prefer_initializing_formals // public parameter name is API
       _policy = policy;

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
      final router = KoiByteStreamRouter()
        ..attach(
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
        _updateState(KoiConnectionState.disconnected);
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
    try {
      return await _router!.request(
        bytes,
        _write,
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
    return KoiPrinterHardwareState.ready;
  }

  @override
  Future<void> sendChunks(List<List<int>> chunks) async {
    _ensureReady('sendChunks');
    try {
      await _router!.send(chunks, _write);
    } on Object catch (error, stackTrace) {
      throw KoiConnectionException.from(
        error,
        operation: 'write',
        stackTrace: stackTrace,
      );
    }
  }

  Future<void> _write(List<int> bytes) async {
    final connection = _connection;
    if (connection == null || !connection.isConnected) {
      throw const KoiConnectionException(
        code: KoiConnectionErrorCode.disconnected,
        operation: 'write',
        message: 'Classic Bluetooth connection is closed.',
        retryable: true,
      );
    }
    await connection.write(bytes);
  }

  void _ensureReady(String operation) {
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
    await _cleanupLink(closeRemote: false);
    if (!_isReconnectCurrent(generation)) return;
    _updateState(KoiConnectionState.disconnected);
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
    await _connectionSubscription?.cancel();
    _connectionSubscription = null;
    final router = _router;
    _router = null;
    await router?.dispose();
    final connection = _connection;
    _connection = null;
    if (closeRemote) {
      try {
        await connection?.close();
      } on Object catch (error) {
        debugPrint('KoiClassicBtAdapter: close cleanup error: $error');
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
    _manualDisconnect = true;
    _generation++;
    await _cleanupLink(closeRemote: true);
    _updateState(KoiConnectionState.disconnected);
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _manualDisconnect = true;
    _generation++;
    await _cleanupLink(closeRemote: true);
    if (!_stateController.isClosed) await _stateController.close();
    if (!_hardwareController.isClosed) await _hardwareController.close();
  }
}
