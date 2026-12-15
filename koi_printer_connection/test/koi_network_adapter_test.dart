import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';
import 'package:koi_printer_connection/src/transport/koi_network_transport.dart';

void main() {
  late FakeNetworkTransport transport;
  late KoiNetworkAdapter adapter;

  setUp(() {
    transport = FakeNetworkTransport();
    adapter = KoiNetworkAdapter(transport: transport);
  });

  tearDown(() async {
    await adapter.dispose();
    await transport.dispose();
  });

  test('passes structured host and port to the transport', () async {
    await adapter.connect(
      const KoiNetworkConnectionConfig(
        deviceName: 'TCP printer',
        host: 'printer.local',
        port: 9200,
      ),
    );

    expect(transport.lastHost, 'printer.local');
    expect(transport.lastPort, 9200);
    expect(adapter.config, isA<KoiNetworkConnectionConfig>());
  });

  test('uses one input subscription for multiple responses', () async {
    await adapter.connect(
      const KoiNetworkConnectionConfig(
        deviceName: 'TCP printer',
        host: '192.168.1.20',
      ),
    );
    final connection = transport.connections.first;
    connection.onWrite = (bytes) async {
      connection.responses.add([bytes.first + 1]);
    };

    expect((await adapter.sendAndReceive([1])).rawBytes, [2]);
    expect((await adapter.sendAndReceive([3])).rawBytes, [4]);
    expect(connection.inputListenCount, 1);
    expect(connection.flushCount, 2);
  });

  for (final strict in [false, true]) {
    for (final length in [3, 5, 2097153]) {
      test('partial or oversized response $length (strict=$strict)', () async {
        await adapter.connect(
          const KoiNetworkConnectionConfig(
            deviceName: 'TCP',
            host: 'printer.local',
          ),
        );
        final session = adapter.sessionId;
        final link = transport.connections.single;
        link.onWrite = (_) async {
          link.responses.add(List<int>.filled(length, 0xff));
        };
        try {
          await adapter.sendAndReceive(
            [0x41, 0x42],
            framing: KoiReplyFraming.fixedLength(4),
            strict: strict,
            timeout: const Duration(milliseconds: 60),
          );
          fail('accepted a broken reply');
        } on KoiConnectionException catch (error) {
          expect(error.retryable, isFalse);
          expect(error.mayHavePrinted, isTrue);
          expect(error.bytesSent, 2);
          final reply = error.reply!;
          expect(reply.sessionId, session);
          expect(reply.strict, strict);
          expect(reply.data, isNull);
          expect(reply.rawBytes.length, length > 2097152 ? 2097152 : length);
          expect(reply.rawBytes.last, 255);
          expect(reply.truncated, length > 2097152);
        }
      });
    }
  }
  test('classifies a response timeout', () async {
    await adapter.connect(
      const KoiNetworkConnectionConfig(
        deviceName: 'TCP printer',
        host: '192.168.1.20',
      ),
    );
    await expectLater(
      adapter.sendAndReceive(
        [1],
        timeout: const Duration(milliseconds: 1),
      ),
      throwsA(
        isA<KoiConnectionException>().having(
          (error) => error.code,
          'code',
          KoiConnectionErrorCode.timeout,
        ),
      ),
    );
  });

  test('the TCP adapter exposes custom firmware reply framing', () async {
    await adapter.connect(
      const KoiNetworkConnectionConfig(
        deviceName: 'TCP printer',
        host: 'printer.local',
      ),
    );
    final connection = transport.connections.single;
    connection.onWrite = (_) async {
      connection.responses
        ..add([0, 1])
        ..add([2, 3]);
    };
    final KoiFramedPrinterAdapter framed = adapter;
    expect(
      (await framed.sendAndReceive(
        [0x5e, 0x48, 0x56],
        framing: KoiReplyFraming.fixedLength(4),
      )).rawBytes,
      [0, 1, 2, 3],
    );
    expect(connection.writes, [
      [0x5e, 0x48, 0x56],
    ]);
  });

  test(
    'holds the TCP session through fragmented Epson blocks and final ACK',
    () async {
      await adapter.connect(
        const KoiNetworkConnectionConfig(
          deviceName: 'TCP printer',
          host: 'printer.local',
        ),
      );
      final connection = transport.connections.single;
      final firstWrite = Completer<void>();
      final lastAcknowledgement = Completer<void>();
      final releaseAcknowledgement = Completer<void>();
      const query = [0x1d, 0x28, 0x4c, 4, 0, 48, 64, 75, 67];
      const firstBlock = [0x37, 0x72, 0x41, 65, 66, 0];
      const lastBlock = [0x37, 0x72, 0x40, 67, 68, 0];
      var acknowledgements = 0;
      connection.onWrite = (bytes) async {
        switch (bytes) {
          case [0x1d, ...]:
            firstWrite.complete();
            connection.responses
              ..add(firstBlock.sublist(0, 2))
              ..add(firstBlock.sublist(2, 5))
              ..add([0]);
          case [0x06]:
            if (++acknowledgements == 1) {
              connection.responses
                ..add(lastBlock.sublist(0, 1))
                ..add(lastBlock.sublist(1));
            } else {
              lastAcknowledgement.complete();
              await releaseAcknowledgement.future;
            }
        }
      };
      final reading = adapter.sendAndReceive(query);
      final verifyReply = expectLater(
        reading.then((reply) => reply.data),
        completion([...firstBlock, ...lastBlock]),
      );
      await firstWrite.future;
      final queued = adapter.sendChunks([
        [0x0a],
      ]);
      await lastAcknowledgement.future;
      expect(connection.writes, [
        query,
        [0x06],
        [0x06],
      ]);
      releaseAcknowledgement.complete();
      await Future.wait([verifyReply, queued]);
      expect(connection.writes, [
        query,
        [0x06],
        [0x06],
        [0x0a],
      ]);
      expect(connection.inputListenCount, 1);
    },
  );

  test('DLE EOT retains all reads in one response window', () async {
    await adapter.connect(
      const KoiNetworkConnectionConfig(
        deviceName: 'TCP printer',
        host: 'printer.local',
      ),
    );
    final connection = transport.connections.single;
    const query = [0x10, 0x04, 2];
    const window = Duration(milliseconds: 50);
    connection.onWrite = (_) async {
      connection.responses.add([0x12]);
      unawaited(
        Future<void>.delayed(const Duration(milliseconds: 8), () {
          connection.responses.add([0x16]);
        }),
      );
    };
    expect((await adapter.sendAndReceive(query, timeout: window)).rawBytes, [
      0x12,
      0x16,
    ]);
    connection.onWrite = (_) async => connection.responses.add([0x12, 0x16]);
    expect((await adapter.sendAndReceive(query, timeout: window)).rawBytes, [
      0x12,
      0x16,
    ]);
    connection.onWrite = (_) async => connection.responses.add([0x16]);
    expect((await adapter.sendAndReceive(query, timeout: window)).rawBytes, [
      0x16,
    ]);
    expect(connection.inputListenCount, 1);
  });

  test('publishes hardware status from a response', () async {
    await adapter.connect(
      const KoiNetworkConnectionConfig(
        deviceName: 'TCP printer',
        host: '192.168.1.20',
      ),
    );
    final connection = transport.connections.first;
    connection.onWrite = (_) async {
      connection.responses.add([0x32]);
    };
    final states = <KoiPrinterHardwareState>[];
    final subscription = adapter.hardwareStateStream.listen(states.add);
    addTearDown(subscription.cancel);

    expect(
      await adapter.queryHardwareState(),
      KoiPrinterHardwareState.outOfPaper,
    );
    await Future<void>.delayed(Duration.zero);
    expect(states, [KoiPrinterHardwareState.outOfPaper]);
  });

  test('reconnects after the socket input closes', () async {
    adapter = KoiNetworkAdapter(
      transport: transport,
      policy: const KoiConnectionPolicy(
        autoReconnectInterval: Duration.zero,
        maxRetries: 1,
        retryDelay: Duration.zero,
      ),
    );
    await adapter.connect(
      const KoiNetworkConnectionConfig(
        deviceName: 'TCP printer',
        host: '192.168.1.20',
        autoReconnect: true,
      ),
    );

    await transport.connections.first.responses.close();
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(transport.connectCalls, 2);
    expect(adapter.isReady, isTrue);
  });

  test(
    'does not let a pending reconnect replace an explicit connection',
    () async {
      adapter = KoiNetworkAdapter(
        transport: transport,
        policy: const KoiConnectionPolicy(
          autoReconnectInterval: Duration(milliseconds: 40),
          maxRetries: 1,
          retryDelay: Duration.zero,
        ),
      );
      await adapter.connect(
        const KoiNetworkConnectionConfig(
          deviceName: 'Old TCP printer',
          host: '192.168.1.20',
          autoReconnect: true,
        ),
      );

      await transport.connections.first.responses.close();
      await Future<void>.delayed(Duration.zero);
      await adapter.connect(
        const KoiNetworkConnectionConfig(
          deviceName: 'New TCP printer',
          host: '192.168.1.21',
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(transport.connectCalls, 2);
      expect(
        (adapter.config! as KoiNetworkConnectionConfig).host,
        '192.168.1.21',
      );
      expect(adapter.isReady, isTrue);
    },
  );

  test('requires a network configuration', () async {
    await expectLater(
      adapter.connect(
        const KoiBleConnectionConfig(deviceName: 'BLE', deviceId: 'ble-1'),
      ),
      throwsA(
        isA<KoiConnectionException>().having(
          (error) => error.code,
          'code',
          KoiConnectionErrorCode.invalidConfiguration,
        ),
      ),
    );
  });

  test('returns to disconnected after a transport connect failure', () async {
    transport.connectError = Exception('socket failed');

    await expectLater(
      adapter.connect(
        const KoiNetworkConnectionConfig(
          deviceName: 'TCP printer',
          host: '192.168.1.20',
        ),
      ),
      throwsA(isA<KoiConnectionException>()),
    );
    expect(adapter.state, KoiConnectionState.disconnected);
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

  test('disconnect closes link and sets disconnected state', () async {
    await adapter.connect(
      const KoiNetworkConnectionConfig(
        deviceName: 'TCP printer',
        host: '192.168.1.20',
      ),
    );
    expect(adapter.isReady, isTrue);
    await adapter.disconnect();
    expect(adapter.isReady, isFalse);
    expect(adapter.state, KoiConnectionState.disconnected);
  });

  test('queryHardwareState covers coverOpen and empty response', () async {
    await adapter.connect(
      const KoiNetworkConnectionConfig(
        deviceName: 'TCP printer',
        host: '192.168.1.20',
      ),
    );
    final connection = transport.connections.first;

    // A fixed-bit DLE EOT reply with the cover-open bit set.
    connection.onWrite = (_) async {
      connection.responses.add([0x16]);
    };
    expect(
      await adapter.queryHardwareState(),
      KoiPrinterHardwareState.coverOpen,
    );

    // empty response
    connection.onWrite = (_) async {
      connection.responses.add([]);
    };
    expect(await adapter.queryHardwareState(), KoiPrinterHardwareState.unknown);
  });

  test('sendChunks writes all chunks', () async {
    await adapter.connect(
      const KoiNetworkConnectionConfig(
        deviceName: 'TCP printer',
        host: '192.168.1.20',
      ),
    );
    await adapter.sendChunks([
      [10, 20],
      [30, 40],
    ]);
    expect(transport.connections.first.writes, [
      [10, 20],
      [30, 40],
    ]);
  });
  test(
    'partial transfer reports only completed chunks and prohibits blind retry',
    () async {
      await adapter.connect(
        const KoiNetworkConnectionConfig(deviceName: 'A', host: 'a.local'),
      );
      var calls = 0;
      transport.connections.single.onWrite = (_) async {
        calls++;
        if (calls == 2) throw StateError('second chunk failed');
      };
      try {
        await adapter.sendChunks([
          [1, 2, 3],
          [4, 5],
        ]);
        fail('Expected failure');
      } on KoiConnectionException catch (error) {
        expect(error.bytesSent, 3);
        expect(error.mayHavePrinted, isTrue);
        expect(error.retryable, isFalse);
      }
      expect(calls, 2);
    },
  );
  test(
    'dispose shares one cleanup future and does not wait for paused observers',
    () async {
      await adapter.connect(
        const KoiNetworkConnectionConfig(deviceName: 'A', host: 'a.local'),
      );
      final subscription = adapter.stateStream.listen((_) {})..pause();
      final first = adapter.dispose();
      final second = adapter.dispose();
      expect(second, same(first));
      await first.timeout(const Duration(seconds: 1));
      expect(adapter.state, KoiConnectionState.disposed);
      subscription.resume();
      await subscription.cancel();
    },
  );
}

class FakeNetworkTransport implements KoiNetworkTransport {
  final connections = <FakeNetworkConnection>[];
  String? lastHost;
  int? lastPort;
  int connectCalls = 0;
  Exception? connectError;

  @override
  Future<KoiNetworkConnection> connect(
    String host,
    int port, {
    required Duration timeout,
  }) async {
    lastHost = host;
    lastPort = port;
    connectCalls++;
    if (connectError != null) throw connectError!;
    final connection = FakeNetworkConnection();
    connections.add(connection);
    return connection;
  }

  Future<void> dispose() async {
    for (final connection in connections) {
      await connection.dispose();
    }
  }
}

class FakeNetworkConnection implements KoiNetworkConnection {
  FakeNetworkConnection() {
    responses.onListen = () => inputListenCount++;
  }

  final responses = StreamController<List<int>>.broadcast();
  final writes = <List<int>>[];
  int inputListenCount = 0;
  int flushCount = 0;
  Future<void> Function(List<int> bytes)? onWrite;

  @override
  Stream<List<int>> get input => responses.stream;

  @override
  Future<void> write(List<int> bytes) async {
    writes.add(List<int>.from(bytes));
    await onWrite?.call(bytes);
  }

  @override
  Future<void> flush() async {
    flushCount++;
  }

  @override
  Future<void> close() async {
    if (!responses.isClosed) await responses.close();
  }

  Future<void> dispose() async {
    if (!responses.isClosed) await responses.close();
  }
}
