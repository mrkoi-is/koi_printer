import 'dart:async';

import 'package:koi_printer_connection/koi_printer_connection.dart';

/// 测试用 Mock 打印机适配器。
class MockPrinterAdapter implements KoiPrinterAdapter {
  MockPrinterAdapter({
    this.shouldConnect = true,
    this.shouldThrowOnSend = false,
    this.shouldThrowOnConnect = false,
    this.sendGate,
    this.onSendStarted,
    KoiConnectionType connectionType = KoiConnectionType.ble,
    KoiConnectionState initialState = KoiConnectionState.disconnected,
  }) : // private field keeps the public constructor name stable
       // ignore: prefer_initializing_formals // public connection type parameter
       _connectionType = connectionType,
       _state = initialState;
  @override
  int get sessionId => 0;

  final bool shouldConnect;
  final bool shouldThrowOnSend;
  final bool shouldThrowOnConnect;
  final Completer<void>? sendGate;
  final void Function(int attempt)? onSendStarted;
  final KoiConnectionType _connectionType;

  KoiConnectionState _state;
  KoiConnectionConfig? _config;
  int connectCallCount = 0;
  int disposeCallCount = 0;
  int sendCallCount = 0;
  int totalBytesSent = 0;
  final sentChunks = <List<List<int>>>[];

  final _stateCtrl = StreamController<KoiConnectionState>.broadcast();
  final _hwCtrl = StreamController<KoiPrinterHardwareState>.broadcast();

  @override
  KoiConnectionState get state => _state;

  @override
  Stream<KoiConnectionState> get stateStream => _stateCtrl.stream;

  @override
  Stream<KoiPrinterHardwareState> get hardwareStateStream => _hwCtrl.stream;

  @override
  KoiConnectionType get connectionType => _connectionType;

  @override
  KoiConnectionConfig? get config => _config;

  @override
  KoiConnectionPolicy get policy => KoiConnectionPolicy.defaultPolicy;

  @override
  bool get isReady => _state == KoiConnectionState.ready;

  @override
  Future<void> connect(KoiConnectionConfig config) async {
    connectCallCount++;
    await Future<void>.delayed(Duration.zero);
    if (shouldThrowOnConnect) {
      throw Exception('模拟连接失败');
    }
    _config = config;
    if (shouldConnect) {
      _state = KoiConnectionState.ready;
      _stateCtrl.add(_state);
    }
  }

  @override
  Future<void> disconnect() async {
    await Future<void>.delayed(Duration.zero);
    _state = KoiConnectionState.disconnected;
    _stateCtrl.add(_state);
  }

  @override
  Future<void> sendChunks(List<List<int>> chunks) async {
    await Future<void>.delayed(Duration.zero);
    onSendStarted?.call(sendCallCount + 1);
    if (sendGate != null) {
      await sendGate!.future;
    }
    if (shouldThrowOnSend) {
      throw Exception('模拟发送失败');
    }
    sendCallCount++;
    sentChunks.add(chunks.map(List<int>.from).toList());
    for (final chunk in chunks) {
      totalBytesSent += chunk.length;
    }
  }

  @override
  Future<KoiDeviceReply> sendAndReceive(
    List<int> bytes, {
    bool strict = false,
    Duration timeout = const Duration(seconds: 2),
  }) async {
    return KoiDeviceReply([0x12]);
  }

  @override
  Future<KoiPrinterHardwareState> queryHardwareState() async {
    return KoiPrinterHardwareState.ready;
  }

  @override
  Future<void> dispose() async {
    disposeCallCount++;
    if (!_stateCtrl.isClosed) await _stateCtrl.close();
    if (!_hwCtrl.isClosed) await _hwCtrl.close();
  }
}
