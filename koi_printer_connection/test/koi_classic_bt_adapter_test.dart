import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';
import 'package:koi_printer_connection/src/transport/koi_classic_transport.dart';

void main() {
  late FakeClassicTransport transport;
  late KoiClassicBtAdapter adapter;

  setUp(() {
    transport = FakeClassicTransport();
    adapter = KoiClassicBtAdapter(transport: transport);
  });

  tearDown(() async {
    await adapter.dispose();
    await transport.dispose();
  });

  test('requires an MFi protocol on iOS', () async {
    adapter = KoiClassicBtAdapter(
      transport: transport,
      isIos: () => true,
    );

    await expectLater(
      adapter.connect(
        const KoiClassicBluetoothConnectionConfig(
          deviceName: 'MFi printer',
          address: 'accessory-1',
        ),
      ),
      throwsA(
        isA<KoiConnectionException>().having(
          (error) => error.code,
          'code',
          KoiConnectionErrorCode.unsupported,
        ),
      ),
    );
    expect(transport.connectCalls, 0);
  });

  test('uses one input subscription for multiple responses', () async {
    await adapter.connect(
      const KoiClassicBluetoothConnectionConfig(
        deviceName: 'SPP printer',
        address: 'AA:BB:CC:DD:EE:FF',
      ),
    );
    final connection = transport.connections.first;
    connection.onWrite = (_) async {
      connection.responses.add([0x42]);
    };

    expect((await adapter.sendAndReceive([1])).rawBytes, [0x42]);
    expect((await adapter.sendAndReceive([2])).rawBytes, [0x42]);
    expect(connection.inputListenCount, 1);
    expect(connection.writes, 2);
  });

  test('classifies connection failures and publishes hardware state', () async {
    await adapter.connect(
      const KoiClassicBluetoothConnectionConfig(
        deviceName: 'SPP printer',
        address: 'AA:BB:CC:DD:EE:FF',
      ),
    );
    final connection = transport.connections.first;
    connection.onWrite = (_) async {
      connection.responses.add([0x16]);
    };
    final states = <KoiPrinterHardwareState>[];
    final subscription = adapter.hardwareStateStream.listen(states.add);
    addTearDown(subscription.cancel);

    expect(
      await adapter.queryHardwareState(),
      KoiPrinterHardwareState.coverOpen,
    );
    await Future<void>.delayed(Duration.zero);
    expect(states, [KoiPrinterHardwareState.coverOpen]);
  });

  test('Classic Bluetooth assembles a standalone ZPL host query', () async {
    await adapter.connect(
      const KoiClassicBluetoothConnectionConfig(
        deviceName: 'SPP printer',
        address: 'AA:BB:CC:DD:EE:FF',
      ),
    );
    final connection = transport.connections.single;
    connection.onWrite = (_) async {
      connection.responses
        ..add([2, 65])
        ..add([66, 3]);
    };
    expect((await adapter.sendAndReceive('~HQSN'.codeUnits)).rawBytes, [
      2,
      65,
      66,
      3,
    ]);
  });

  test('reconnects after an unexpected link drop', () async {
    adapter = KoiClassicBtAdapter.withPolicy(
      transport: transport,
      policy: const KoiConnectionPolicy(
        autoReconnectInterval: Duration.zero,
        maxRetries: 1,
        retryDelay: Duration.zero,
      ),
    );
    await adapter.connect(
      const KoiClassicBluetoothConnectionConfig(
        deviceName: 'SPP printer',
        address: 'AA:BB:CC:DD:EE:FF',
        autoReconnect: true,
      ),
    );

    transport.connections.first.connectionStates.add(false);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(transport.connectCalls, 2);
    expect(transport.connections.first.closeCalls, 1);
    expect(adapter.isReady, isTrue);
  });

  test(
    'does not let a pending reconnect replace an explicit connection',
    () async {
      adapter = KoiClassicBtAdapter.withPolicy(
        transport: transport,
        policy: const KoiConnectionPolicy(
          autoReconnectInterval: Duration(milliseconds: 40),
          maxRetries: 1,
          retryDelay: Duration.zero,
        ),
      );
      await adapter.connect(
        const KoiClassicBluetoothConnectionConfig(
          deviceName: 'Old SPP printer',
          address: 'AA:BB:CC:DD:EE:01',
          autoReconnect: true,
        ),
      );

      transport.connections.first.connectionStates.add(false);
      await Future<void>.delayed(Duration.zero);
      await adapter.connect(
        const KoiClassicBluetoothConnectionConfig(
          deviceName: 'New SPP printer',
          address: 'AA:BB:CC:DD:EE:02',
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(transport.connectCalls, 2);
      expect(
        (adapter.config! as KoiClassicBluetoothConnectionConfig).address,
        'AA:BB:CC:DD:EE:02',
      );
      expect(adapter.isReady, isTrue);
    },
  );

  test('writes chunks in order', () async {
    await adapter.connect(
      const KoiClassicBluetoothConnectionConfig(
        deviceName: 'SPP printer',
        address: 'AA:BB:CC:DD:EE:FF',
      ),
    );
    await adapter.sendChunks([
      [1, 2],
      [3, 4],
    ]);
    expect(transport.connections.first.writeValues, [
      [1, 2],
      [3, 4],
    ]);
  });

  test('rejects non-classic configuration', () async {
    await expectLater(
      adapter.connect(
        const KoiBleConnectionConfig(
          deviceName: 'BLE',
          deviceId: '00:11',
        ),
      ),
      throwsA(
        isA<KoiConnectionException>().having(
          (e) => e.code,
          'code',
          KoiConnectionErrorCode.invalidConfiguration,
        ),
      ),
    );
  });

  test('sendChunks and sendAndReceive throw when not ready', () async {
    await expectLater(
      adapter.sendChunks([
        [1, 2],
      ]),
      throwsA(isA<KoiConnectionException>()),
    );
    await expectLater(
      adapter.sendAndReceive([1]),
      throwsA(isA<KoiConnectionException>()),
    );
    expect(await adapter.queryHardwareState(), KoiPrinterHardwareState.unknown);
  });

  test('queryHardwareState covers paperEnd and empty response', () async {
    await adapter.connect(
      const KoiClassicBluetoothConnectionConfig(
        deviceName: 'SPP',
        address: 'AA:BB',
      ),
    );
    final connection = transport.connections.first;

    connection.onWrite = (_) async {
      connection.responses.add([0x32]);
    };
    expect(
      await adapter.queryHardwareState(),
      KoiPrinterHardwareState.outOfPaper,
    );

    // empty response
    connection.onWrite = (_) async {
      connection.responses.add([]);
    };
    expect(await adapter.queryHardwareState(), KoiPrinterHardwareState.unknown);
  });

  test('Classic Bluetooth rejects conflicting status notifications', () async {
    await adapter.connect(
      const KoiClassicBluetoothConnectionConfig(
        deviceName: 'SPP',
        address: 'AA:BB',
      ),
    );
    final connection = transport.connections.single;
    connection.onWrite = (_) async {
      connection.responses.add([0x12]);
      Timer(
        const Duration(milliseconds: 10),
        () => connection.responses.add([0x16]),
      );
    };
    expect(await adapter.queryHardwareState(), KoiPrinterHardwareState.unknown);
  });

  test('disconnect closes link and sets disconnected state', () async {
    await adapter.connect(
      const KoiClassicBluetoothConnectionConfig(
        deviceName: 'SPP',
        address: 'AA:BB',
      ),
    );
    expect(adapter.isReady, isTrue);
    await adapter.disconnect();
    expect(adapter.isReady, isFalse);
    expect(adapter.state, KoiConnectionState.disconnected);
  });

  test('reconnect triggers on connection input stream close', () async {
    adapter = KoiClassicBtAdapter.withPolicy(
      transport: transport,
      policy: const KoiConnectionPolicy(
        autoReconnectInterval: Duration.zero,
        maxRetries: 1,
        retryDelay: Duration.zero,
      ),
    );
    await adapter.connect(
      const KoiClassicBluetoothConnectionConfig(
        deviceName: 'SPP',
        address: 'AA:BB',
        autoReconnect: true,
      ),
    );
    await transport.connections.first.responses.close();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(transport.connectCalls, 2);
  });
}

class FakeClassicTransport implements KoiClassicTransport {
  final connections = <FakeClassicConnection>[];
  int connectCalls = 0;

  FakeClassicConnection get nextConnection {
    final connection = FakeClassicConnection();
    connections.add(connection);
    return connection;
  }

  @override
  Future<KoiClassicConnection> connect(
    KoiClassicBluetoothConnectionConfig config,
  ) async {
    connectCalls++;
    return nextConnection;
  }

  Future<void> dispose() async {
    for (final connection in connections) {
      await connection.dispose();
    }
  }
}

class FakeClassicConnection implements KoiClassicConnection {
  FakeClassicConnection() {
    responses.onListen = () => inputListenCount++;
  }

  final responses = StreamController<List<int>>.broadcast();
  final connectionStates = StreamController<bool>.broadcast();
  final writeValues = <List<int>>[];
  int inputListenCount = 0;
  int writes = 0;
  int closeCalls = 0;
  bool connected = true;
  Future<void> Function(List<int> bytes)? onWrite;

  @override
  Stream<List<int>> get input => responses.stream;

  @override
  bool get isConnected => connected;

  @override
  Stream<bool> get connectionState => connectionStates.stream;

  @override
  Future<void> write(List<int> bytes) async {
    writes++;
    writeValues.add(List<int>.from(bytes));
    await onWrite?.call(bytes);
  }

  @override
  Future<void> close() async {
    closeCalls++;
    connected = false;
    if (!responses.isClosed) await responses.close();
    if (!connectionStates.isClosed) await connectionStates.close();
  }

  Future<void> dispose() async {
    if (!responses.isClosed) await responses.close();
    if (!connectionStates.isClosed) await connectionStates.close();
  }
}
