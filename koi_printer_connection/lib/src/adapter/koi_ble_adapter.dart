import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_connection/src/adapter/koi_printer_adapter.dart';
import 'package:koi_printer_connection/src/model/koi_connection_config.dart';
import 'package:koi_printer_connection/src/model/koi_connection_exception.dart';
import 'package:koi_printer_connection/src/model/koi_connection_policy.dart';
import 'package:koi_printer_connection/src/model/koi_connection_types.dart';
import 'package:koi_printer_connection/src/model/koi_reply_framing.dart';
import 'package:koi_printer_connection/src/transport/koi_ble_transport.dart';
import 'package:koi_printer_connection/src/transport/koi_io.dart';
import 'package:koi_printer_connection/src/transport/koi_reply_profiles.dart';
import 'package:universal_ble/universal_ble.dart';

/// 基于 `universal_ble` 的 BLE 低功耗蓝牙适配器。
///
/// 该适配器负责服务自动匹配选择、ATT 数据包分片以及 Notification 结果订阅。
class KoiBleAdapter
    implements KoiProgressPrinterAdapter, KoiFramedPrinterAdapter {
  /// 创建 BLE 适配器。
  KoiBleAdapter({KoiBleTransport? transport, KoiConnectionPolicy? policy})
    : _transport = transport ?? UniversalBleTransport(),
      _policy = policy ?? KoiConnectionPolicy.aggressive;
  @override
  int get sessionId => _generation;

  final KoiBleTransport _transport;
  final KoiConnectionPolicy _policy;
  final _stateController = StreamController<KoiConnectionState>.broadcast();
  final _hardwareController =
      StreamController<KoiPrinterHardwareState>.broadcast();

  KoiConnectionState _state = KoiConnectionState.disconnected;
  KoiBleConnectionConfig? _config;
  KoiByteStreamRouter? _router;
  Future<void>? _reconnectTask;
  int? _reconnectGeneration;
  String? _serviceUuid;
  String? _writeCharacteristicUuid;
  String? _readCharacteristicUuid;
  bool _writeWithoutResponse = false;
  int _mtu = 23;
  int _generation = 0;
  bool _manualDisconnect = true;
  bool _hasNotifications = false;
  bool _disposed = false;
  Future<void>? _disposeTask;
  final _linkCleanup = KoiLinkCleanup();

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
  KoiConnectionType get connectionType => KoiConnectionType.ble;

  @override
  KoiConnectionConfig? get config => _config;

  @override
  bool get isReady => _state == KoiConnectionState.ready;

  @override
  Future<void> connect(KoiConnectionConfig rawConfig) async {
    if (_disposed) throw _cancelledConnection();
    policy.validate();
    rawConfig.validate();
    if (rawConfig is! KoiBleConnectionConfig) {
      throw const KoiConnectionException(
        code: KoiConnectionErrorCode.invalidConfiguration,
        operation: 'connect',
        message: 'BLE adapter requires KoiBleConnectionConfig.',
      );
    }

    final generation = ++_generation;
    _manualDisconnect = false;
    _updateState(KoiConnectionState.connecting);

    try {
      final cleanup = _cleanupLink();
      // Publish the new target before waiting for teardown. A late connect
      // from an earlier generation must not mistake the old ID for this one.
      _config = rawConfig;
      await cleanup;
      if (_isStale(generation)) throw _cancelledConnection();

      await _transport.connect(
        rawConfig.deviceId,
        timeout: rawConfig.connectionTimeout,
      );
      if (_isStale(generation)) {
        await _disconnectStaleDevice(rawConfig.deviceId);
        throw _cancelledConnection();
      }

      _updateState(KoiConnectionState.connected);
      _linkCleanup.watch(
        _transport.connectionStream(rawConfig.deviceId),
        () => _handleUnexpectedDisconnect(generation),
      );
      try {
        final negotiated = await _transport.requestMtu(
          rawConfig.deviceId,
          rawConfig.mtu,
        );
        if (!_isStale(generation) && negotiated > 0) {
          _mtu = math.min(negotiated, rawConfig.mtu);
        }
      } on Object catch (error) {
        // MTU negotiation is best effort. Fragmentation still works with the
        // safe ATT default of 23 bytes.
        debugPrint('KoiBleAdapter: MTU request skipped: $error');
      }
      if (_isStale(generation)) throw _cancelledConnection();

      await _discoverServices(rawConfig, generation);
      if (!isReady) {
        throw const KoiConnectionException(
          code: KoiConnectionErrorCode.characteristicNotFound,
          operation: 'discoverServices',
          message: 'No writable BLE characteristic was found.',
        );
      }
    } on Object catch (error, stackTrace) {
      if (generation == _generation) {
        _updateState(KoiConnectionState.disconnected);
        await _cleanupLink();
      }
      throw KoiConnectionException.from(
        error,
        operation: 'connect',
        stackTrace: stackTrace,
      );
    }
  }

  KoiByteStreamRouter _newRouter(int generation) => KoiByteStreamRouter(
    writeTimeout: policy.operationTimeout,
    operationTimeout: policy.operationTimeout,
    onInvalidated: () {
      if (!_disposed && !_manualDisconnect && generation == _generation) {
        unawaited(_handleUnexpectedDisconnect(generation));
      }
    },
  );

  Future<void> _discoverServices(
    KoiBleConnectionConfig config,
    int generation,
  ) async {
    _updateState(KoiConnectionState.discovering);
    final services = await _transport.discoverServices(config.deviceId);
    if (_isStale(generation)) throw _cancelledConnection();
    final requestedService = _normalizeUuid(config.serviceUuid);
    final requestedWrite = _normalizeUuid(config.writeCharacteristicUuid);
    final requestedNotify = _normalizeUuid(config.notifyCharacteristicUuid);

    BleService? selectedService;
    BleCharacteristic? writeCharacteristic;
    BleService? matchedRequestedService;
    for (final service in services) {
      final serviceMatches =
          requestedService == null || _sameUuid(service.uuid, requestedService);
      if (!serviceMatches) continue;
      if (requestedService != null) matchedRequestedService = service;
      if (requestedService == null &&
          _isSystemUuid(service.uuid) &&
          requestedWrite == null) {
        continue;
      }

      final candidate = _findWritableCharacteristic(
        service,
        requestedWrite,
      );
      if (candidate != null) {
        selectedService = service;
        writeCharacteristic = candidate;
        break;
      }
    }

    if (requestedService != null && matchedRequestedService == null) {
      throw KoiConnectionException(
        code: KoiConnectionErrorCode.serviceNotFound,
        operation: 'discoverServices',
        message: 'BLE service $requestedService was not found.',
      );
    }
    if (writeCharacteristic == null || selectedService == null) {
      throw const KoiConnectionException(
        code: KoiConnectionErrorCode.characteristicNotFound,
        operation: 'discoverServices',
        message: 'No writable BLE characteristic was found.',
      );
    }

    _serviceUuid = selectedService.uuid;
    _writeCharacteristicUuid = writeCharacteristic.uuid;
    _writeWithoutResponse = writeCharacteristic.properties.contains(
      CharacteristicProperty.writeWithoutResponse,
    );

    final notifyCharacteristic = _findNotifyCharacteristic(
      selectedService,
      requestedNotify,
      writeCharacteristic,
    );
    if (requestedNotify != null && notifyCharacteristic == null) {
      throw KoiConnectionException(
        code: KoiConnectionErrorCode.characteristicNotFound,
        operation: 'discoverServices',
        message: 'BLE notify characteristic $requestedNotify was not found.',
      );
    }

    final readCharacteristic = notifyCharacteristic == null
        ? _findReadableCharacteristic(selectedService, writeCharacteristic)
        : null;
    _readCharacteristicUuid =
        notifyCharacteristic?.uuid ?? readCharacteristic?.uuid;
    _router = _newRouter(generation);
    _hasNotifications = notifyCharacteristic != null;
    if (notifyCharacteristic != null) {
      final router = _router!
        ..attach(
          _transport.characteristicValueStream(
            config.deviceId,
            notifyCharacteristic.uuid,
          ),
        );
      try {
        // Subscribe before any request can write to the printer.
        await _transport.subscribeNotifications(
          config.deviceId,
          selectedService.uuid,
          notifyCharacteristic.uuid,
        );
        if (_isStale(generation)) throw _cancelledConnection();
        _router = router;
      } on Object {
        await router.dispose();
        rethrow;
      }
    }

    if (_isStale(generation)) throw _cancelledConnection();
    _updateState(KoiConnectionState.ready);
  }

  BleCharacteristic? _findWritableCharacteristic(
    BleService service,
    String? requestedUuid,
  ) {
    for (final characteristic in service.characteristics) {
      if (requestedUuid != null &&
          _sameUuid(characteristic.uuid, requestedUuid)) {
        if (characteristic.properties.contains(CharacteristicProperty.write) ||
            characteristic.properties.contains(
              CharacteristicProperty.writeWithoutResponse,
            )) {
          return characteristic;
        }
      }
    }
    if (requestedUuid != null) return null;
    for (final characteristic in service.characteristics) {
      if (_isSystemUuid(characteristic.uuid)) continue;
      if (characteristic.properties.contains(CharacteristicProperty.write) ||
          characteristic.properties.contains(
            CharacteristicProperty.writeWithoutResponse,
          )) {
        return characteristic;
      }
    }
    return null;
  }

  BleCharacteristic? _findNotifyCharacteristic(
    BleService service,
    String? requestedUuid,
    BleCharacteristic writeCharacteristic,
  ) {
    if (requestedUuid != null) {
      for (final characteristic in service.characteristics) {
        if (_sameUuid(characteristic.uuid, requestedUuid) &&
            _isNotifiable(characteristic)) {
          return characteristic;
        }
      }
      return null;
    }
    if (_isNotifiable(writeCharacteristic)) return writeCharacteristic;
    for (final characteristic in service.characteristics) {
      if (_isNotifiable(characteristic) &&
          !_isSystemUuid(characteristic.uuid)) {
        return characteristic;
      }
    }
    return null;
  }

  BleCharacteristic? _findReadableCharacteristic(
    BleService service,
    BleCharacteristic writeCharacteristic,
  ) {
    if (_isReadable(writeCharacteristic)) return writeCharacteristic;
    for (final characteristic in service.characteristics) {
      if (!_isSystemUuid(characteristic.uuid) && _isReadable(characteristic)) {
        return characteristic;
      }
    }
    return null;
  }

  bool _isNotifiable(BleCharacteristic characteristic) =>
      characteristic.properties.contains(CharacteristicProperty.notify) ||
      characteristic.properties.contains(CharacteristicProperty.indicate);

  bool _isReadable(BleCharacteristic characteristic) =>
      characteristic.properties.contains(CharacteristicProperty.read);

  @override
  Future<KoiDeviceReply> sendAndReceive(
    List<int> bytes, {
    bool strict = false,
    Duration timeout = const Duration(seconds: 2),
    KoiReplyFraming? framing,
  }) async {
    final session = sessionId;
    final snapshot = List<int>.of(bytes);
    final capture = KoiExchangeCapture(session, strict);
    late List<int> raw;
    try {
      raw = await _exchange(
        snapshot,
        capture,
        timeout: timeout,
        framing: framing,
      );
    } on Object catch (error, stack) {
      throw capture.failure(error, stack);
    }
    return koiClassifyReply(
      snapshot,
      raw,
      framing: framing,
      strict: strict,
      session: session,
      currentSession: sessionId,
    );
  }

  Future<List<int>> _exchange(
    List<int> bytes,
    KoiExchangeCapture capture, {
    required Duration timeout,
    KoiReplyFraming? framing,
  }) async {
    _ensureReady('sendAndReceive');
    final config = _config!;
    final generation = _generation;
    Future<void> writer(List<int> data) async {
      if (_isStale(generation)) throw _cancelledConnection();
      await _writeBytes(data);
    }

    try {
      final router = _router;
      if (router != null && _hasNotifications) {
        return await router.request(
          bytes,
          (data) => capture.write(data, writer),
          capture: capture,
          timeout: timeout,
          framing: framing,
        );
      }
      final snapshot = List<int>.of(bytes);
      final frameRule = framing ?? koiReplyFramingForRequest(snapshot);
      if (KoiEscPosHandshake.forRequest(snapshot) != null ||
          frameRule?.supportsSingleRead == false) {
        throw const KoiConnectionException(
          code: KoiConnectionErrorCode.unsupported,
          operation: 'sendAndReceive',
          message: 'This response exchange requires BLE notifications.',
        );
      }
      final readCharacteristicUuid = _readCharacteristicUuid;
      if (readCharacteristicUuid == null) {
        throw const KoiConnectionException(
          code: KoiConnectionErrorCode.unsupported,
          operation: 'sendAndReceive',
          message:
              'BLE printer exposes neither notifications '
              'nor a readable characteristic.',
        );
      }
      final serviceUuid = _serviceUuid!;
      return await _router!.execute(() async {
        await capture.write(snapshot, writer);
        final reply =
            (await _transport
                    .read(
                      config.deviceId,
                      serviceUuid,
                      readCharacteristicUuid,
                    )
                    .timeout(timeout))
                .toList();
        capture.add(reply);
        if (frameRule != null &&
            (reply.length > frameRule.maxBytes ||
                frameRule.inspect(List.unmodifiable(reply)) !=
                    KoiReplyProgress.complete)) {
          throw const FormatException('Invalid or incomplete BLE response');
        }
        return reply;
      });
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
      final result = koiEscPosOfflineCauseState(response.data ?? const []);
      _hardwareController.add(result);
      return result;
    } on Object catch (error) {
      debugPrint('KoiBleAdapter: queryHardwareState error: $error');
      _hardwareController.add(KoiPrinterHardwareState.unknown);
      return KoiPrinterHardwareState.unknown;
    }
  }

  @override
  Future<void> sendChunks(List<List<int>> chunks) => _sendChunks(chunks);

  @override
  Future<void> sendChunksWithProgress(
    List<List<int>> chunks,
    void Function(int bytesSent) onProgress,
  ) => _sendChunks(chunks, onProgress);

  Future<void> _sendChunks(
    List<List<int>> chunks, [
    void Function(int bytesSent)? onProgress,
  ]) async {
    _ensureReady('sendChunks');
    var confirmedBytes = 0;
    var attempted = false;
    final generation = _generation;
    Future<void> writer(List<int> data) async {
      if (_isStale(generation)) throw _cancelledConnection();
      attempted = true;
      await _writeBytes(
        data,
        onProgress: (count) {
          confirmedBytes += count;
          onProgress?.call(confirmedBytes);
        },
      );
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

  Future<void> _writeBytes(
    List<int> bytes, {
    void Function(int)? onProgress,
  }) async {
    final config = _config;
    final serviceUuid = _serviceUuid;
    final characteristicUuid = _writeCharacteristicUuid;
    if (config == null || serviceUuid == null || characteristicUuid == null) {
      _ensureReady('write');
      return;
    }

    final generation = _generation;
    final withoutResponse = _writeWithoutResponse;
    final chunkSize = math.max(1, _mtu - 3);
    for (var offset = 0; offset < bytes.length; offset += chunkSize) {
      if (_isStale(generation)) throw _cancelledConnection();
      final end = math.min(offset + chunkSize, bytes.length);
      await _transport
          .write(
            config.deviceId,
            serviceUuid,
            characteristicUuid,
            Uint8List.fromList(bytes.sublist(offset, end)),
            withoutResponse: withoutResponse,
          )
          .timeout(policy.writeTimeout);
      onProgress?.call(end - offset);
      if (_isStale(generation)) throw _cancelledConnection();
      if (withoutResponse) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }
  }

  void _ensureReady(String operation) {
    if (_disposed) throw _cancelledConnection();
    if (isReady) return;
    throw KoiConnectionException(
      code: KoiConnectionErrorCode.disconnected,
      operation: operation,
      message: 'BLE printer is not connected and ready.',
      retryable: true,
    );
  }

  Future<void> _handleUnexpectedDisconnect(int generation) async {
    if (_disposed || _manualDisconnect || generation != _generation) return;
    final invalidatedGeneration = ++_generation;
    _updateState(KoiConnectionState.disconnected);
    await _cleanupLink();
    if (!_isReconnectCurrent(invalidatedGeneration)) return;
    final config = _config;
    if (config != null && config.autoReconnect) {
      unawaited(_scheduleReconnect(config, invalidatedGeneration));
    }
  }

  Future<void> _scheduleReconnect(
    KoiBleConnectionConfig config,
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
    KoiBleConnectionConfig config,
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
          'KoiBleAdapter: reconnect attempt ${attempt + 1} failed: $error',
        );
      }
    }
  }

  Future<void> _cleanupLink() {
    final deviceId = _config?.deviceId;
    final router = _router;
    _router = null;
    _hasNotifications = false;
    _serviceUuid = null;
    _writeCharacteristicUuid = null;
    _readCharacteristicUuid = null;
    _writeWithoutResponse = false;
    _mtu = 23;
    return _linkCleanup
        .release(
          timeout: policy.writeTimeout,
          router: router,
          close: deviceId == null
              ? null
              : () => _transport.disconnect(deviceId),
        )
        .catchError((Object error) {
          debugPrint('BLE cleanup: $error');
        });
  }

  bool _isStale(int generation) =>
      _disposed || _manualDisconnect || generation != _generation;

  bool _isReconnectCurrent(int generation) =>
      !_disposed && !_manualDisconnect && generation == _generation;

  KoiConnectionException _cancelledConnection() => const KoiConnectionException(
    code: KoiConnectionErrorCode.cancelled,
    operation: 'connect',
    message: 'BLE connection was cancelled.',
  );

  Future<void> _disconnectStaleDevice(String deviceId) async {
    // A manually stopped link keeps its last config. Only a newer active
    // connection to that same device can take ownership of the late link.
    if (!_disposed &&
        !_manualDisconnect &&
        _config?.deviceId == deviceId &&
        state != KoiConnectionState.disconnected) {
      return;
    }
    try {
      await _transport.disconnect(deviceId).timeout(policy.writeTimeout);
    } on Object catch (error) {
      debugPrint('KoiBleAdapter: stale connection cleanup error: $error');
    }
  }

  String? _normalizeUuid(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    try {
      return BleUuidParser.string(value);
    } on Object {
      throw KoiConnectionException(
        code: KoiConnectionErrorCode.invalidConfiguration,
        operation: 'discoverServices',
        message: 'Invalid BLE UUID: $value.',
      );
    }
  }

  bool _sameUuid(String left, String right) {
    try {
      return BleUuidParser.compareStrings(left, right);
    } on Object {
      return left.trim().toLowerCase() == right.trim().toLowerCase();
    }
  }

  /// 自动匹配时跳过标准的 GAP/GATT/设备信息系统 UUID。
  @visibleForTesting
  bool isSystemUuid(String uuid) => _isSystemUuid(uuid);

  bool _isSystemUuid(String uuid) {
    final normalized = _normalizeUuid(uuid);
    if (normalized == null ||
        !normalized.endsWith('-0000-1000-8000-00805f9b34fb')) {
      return false;
    }
    return normalized.startsWith('000018') || normalized.startsWith('00002a');
  }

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
    _updateState(KoiConnectionState.disconnected);
    await _cleanupLink();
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
    await _cleanupLink();
    // Stream closure must not wait for externally paused observers.
    if (!_stateController.isClosed) _stateController.close().ignore();
    if (!_hardwareController.isClosed) _hardwareController.close().ignore();
  }
}
