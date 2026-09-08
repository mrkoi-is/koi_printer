import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_connection/src/adapter/koi_printer_adapter.dart';
import 'package:koi_printer_connection/src/model/koi_connection_config.dart';
import 'package:koi_printer_connection/src/model/koi_connection_exception.dart';
import 'package:koi_printer_connection/src/model/koi_connection_policy.dart';
import 'package:koi_printer_connection/src/model/koi_connection_types.dart';
import 'package:koi_printer_connection/src/transport/koi_io.dart';
import 'package:koi_printer_connection/src/transport/koi_network_transport.dart';

/// TCP RAW printer adapter.
///
/// Host and port remain separate all the way from configuration to
/// `Socket.connect`. A single input subscription feeds the response router,
/// which avoids the old repeated `.first` listeners.
class KoiNetworkAdapter implements KoiPrinterAdapter {
  /// Creates a network adapter.
  KoiNetworkAdapter({
    KoiNetworkTransport? transport,
    KoiConnectionPolicy? policy,
  }) : _transport = transport ?? const SocketNetworkTransport(),
       _policy = policy ?? KoiConnectionPolicy.conservative;

  final KoiNetworkTransport _transport;
  final KoiConnectionPolicy _policy;
  final _stateController = StreamController<KoiConnectionState>.broadcast();
  final _hardwareController =
      StreamController<KoiPrinterHardwareState>.broadcast();

  KoiConnectionState _state = KoiConnectionState.disconnected;
  KoiNetworkConnectionConfig? _config;
  KoiNetworkConnection? _connection;
  KoiByteStreamRouter? _router;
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
  KoiConnectionType get connectionType => KoiConnectionType.network;

  @override
  KoiConnectionConfig? get config => _config;

  @override
  bool get isReady => _state == KoiConnectionState.ready;

  @override
  Future<void> connect(KoiConnectionConfig rawConfig) async {
    if (rawConfig is! KoiNetworkConnectionConfig) {
      throw const KoiConnectionException(
        code: KoiConnectionErrorCode.invalidConfiguration,
        operation: 'connect',
        message: 'Network adapter requires KoiNetworkConnectionConfig.',
      );
    }
    if (rawConfig.host.trim().isEmpty ||
        rawConfig.port < 1 ||
        rawConfig.port > 65535) {
      throw const KoiConnectionException(
        code: KoiConnectionErrorCode.invalidConfiguration,
        operation: 'connect',
        message: 'Network host and port are invalid.',
      );
    }

    final generation = ++_generation;
    _manualDisconnect = false;

    try {
      await _cleanupLink(closeRemote: true);
      if (_isStale(generation)) throw _cancelledConnection();
      _config = rawConfig;
      _updateState(KoiConnectionState.connecting);

      final connection = await _transport.connect(
        rawConfig.host,
        rawConfig.port,
        timeout: rawConfig.connectionTimeout,
      );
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
      debugPrint('KoiNetworkAdapter: queryHardwareState error: $error');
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
    if (connection == null) {
      throw const KoiConnectionException(
        code: KoiConnectionErrorCode.disconnected,
        operation: 'write',
        message: 'Network connection is closed.',
        retryable: true,
      );
    }
    await connection.write(bytes);
    await connection.flush();
  }

  void _ensureReady(String operation) {
    if (isReady && _connection != null) return;
    throw KoiConnectionException(
      code: KoiConnectionErrorCode.disconnected,
      operation: operation,
      message: 'Network printer is not connected and ready.',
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
    KoiNetworkConnectionConfig config,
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
    KoiNetworkConnectionConfig config,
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
          'KoiNetworkAdapter: reconnect attempt ${attempt + 1} failed: $error',
        );
      }
    }
  }

  Future<void> _cleanupLink({required bool closeRemote}) async {
    final router = _router;
    _router = null;
    await router?.dispose();
    final connection = _connection;
    _connection = null;
    if (closeRemote) {
      try {
        await connection?.close();
      } on Object catch (error) {
        debugPrint('KoiNetworkAdapter: close cleanup error: $error');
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
    message: 'Network connection was cancelled.',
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
