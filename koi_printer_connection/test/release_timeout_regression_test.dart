import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';
import 'package:koi_printer_connection/src/transport/koi_network_transport.dart';
import 'package:universal_ble/universal_ble.dart';

import 'koi_ble_adapter_test.dart' as ble;
import 'koi_network_adapter_test.dart' as network;

class _BlockedBle extends ble.FakeBleTransport {
  final release = Completer<void>();
  @override
  Future<void> write(
    String deviceId,
    String serviceUuid,
    String characteristicUuid,
    Uint8List value, {
    required bool withoutResponse,
  }) async {
    await super.write(
      deviceId,
      serviceUuid,
      characteristicUuid,
      value,
      withoutResponse: withoutResponse,
    );
    if (writes.length == 1) await release.future;
  }
}

class _CancelErrorConnection implements KoiNetworkConnection {
  _CancelErrorConnection({required bool fail}) {
    inputController = StreamController<List<int>>(
      onCancel: () {
        cancelCalls++;
        if (fail) throw StateError('cancel failed');
      },
    );
  }
  late final StreamController<List<int>> inputController;
  int closeCalls = 0;
  int cancelCalls = 0;
  @override
  Stream<List<int>> get input => inputController.stream;
  @override
  Future<void> write(List<int> bytes) async {}
  @override
  Future<void> flush() async {}
  @override
  Future<void> close() async {
    closeCalls++;
  }
}

class _CancelErrorTransport implements KoiNetworkTransport {
  final connections = <_CancelErrorConnection>[];
  @override
  Future<KoiNetworkConnection> connect(
    String host,
    int port, {
    required Duration timeout,
  }) async {
    final connection = _CancelErrorConnection(fail: connections.isEmpty);
    connections.add(connection);
    return connection;
  }

  Future<void> release() async {
    for (final connection in connections) {
      await connection.inputController.close();
    }
  }
}

void main() {
  test(
    'cleanup failure is reported once and a new connection still succeeds',
    () async {
      final transport = _CancelErrorTransport();
      final adapter = KoiNetworkAdapter(transport: transport);
      await adapter.connect(
        const KoiNetworkConnectionConfig(deviceName: 'A', host: 'a.local'),
      );
      await expectLater(adapter.disconnect(), throwsStateError);
      expect(adapter.isReady, isFalse);
      expect(adapter.state, KoiConnectionState.disconnected);
      await adapter.connect(
        const KoiNetworkConnectionConfig(deviceName: 'B', host: 'b.local'),
      );
      expect(transport.connections, hasLength(2));
      expect(adapter.isReady, isTrue);
      await adapter.sendChunks([
        [1],
      ]);
      await adapter.dispose();
      expect(transport.connections.every((c) => c.closeCalls == 1), isTrue);
      await transport.release();
    },
  );
  test(
    'dispose closes status streams even when input cancellation fails',
    () async {
      final transport = _CancelErrorTransport();
      final adapter = KoiNetworkAdapter(transport: transport);
      await adapter.connect(
        const KoiNetworkConnectionConfig(deviceName: 'A', host: 'a.local'),
      );
      final statesClosed = adapter.stateStream.drain<void>();
      final hardwareClosed = adapter.hardwareStateStream.drain<void>();
      final cleanup = adapter.dispose();
      await expectLater(cleanup, throwsStateError);
      expect(identical(adapter.dispose(), cleanup), isTrue);
      await expectLater(adapter.dispose(), throwsStateError);
      await Future.wait([statesClosed, hardwareClosed])
          .timeout(const Duration(seconds: 1));
      expect(adapter.state, KoiConnectionState.disposed);
      expect(adapter.isReady, isFalse);
      expect(transport.connections.single.closeCalls, 1);
      expect(transport.connections.single.cancelCalls, 1);
      await expectLater(
        adapter.connect(
          const KoiNetworkConnectionConfig(deviceName: 'B', host: 'b.local'),
        ),
        throwsA(isA<KoiConnectionException>()),
      );
      await transport.release();
    },
  );
  test(
    'background timeout cleanup errors are consumed and reconnect recovers',
    () async {
      final uncaught = <Object>[];
      final done = Completer<void>();
      unawaited(
        runZonedGuarded(
          () async {
            final transport = _CancelErrorTransport();
            final adapter = KoiNetworkAdapter(
              transport: transport,
              policy: const KoiConnectionPolicy(
                autoReconnectInterval: Duration(milliseconds: 1),
                maxRetries: 1,
              ),
            );
            try {
              await adapter.connect(
                const KoiNetworkConnectionConfig(
                  deviceName: 'A',
                  host: 'a.local',
                  autoReconnect: true,
                ),
              );
              await expectLater(
                adapter.sendAndReceive([
                  1,
                ], timeout: const Duration(milliseconds: 2)),
                throwsA(isA<KoiConnectionException>()),
              );
              final deadline = DateTime.now().add(const Duration(seconds: 1));
              while (!adapter.isReady && DateTime.now().isBefore(deadline)) {
                await Future<void>.delayed(const Duration(milliseconds: 1));
              }
              expect(transport.connections, hasLength(2));
              expect(adapter.isReady, isTrue);
              await adapter.sendChunks([
                [2],
              ]);
            } finally {
              await adapter.dispose();
              await transport.release();
            }
            done.complete();
          },
          (error, stack) {
            uncaught.add(error);
            if (!done.isCompleted) done.complete();
          },
        ),
      );
      await done.future.timeout(const Duration(seconds: 2));
      expect(uncaught, isEmpty);
    },
  );

  test(
    'TCP deadline closes the physical link and late write cannot flush',
    () async {
      final transport = network.FakeNetworkTransport();
      final adapter = KoiNetworkAdapter(
        transport: transport,
        policy: const KoiConnectionPolicy(
          writeTimeout: Duration(milliseconds: 10),
        ),
      );
      await adapter.connect(
        const KoiNetworkConnectionConfig(deviceName: 'A', host: 'a.local'),
      );
      final connection = transport.connections.single;
      final blocked = Completer<void>();
      connection.onWrite = (_) => blocked.future;
      await expectLater(
        adapter.sendChunks([
          [1],
          [2],
        ]),
        throwsA(isA<KoiConnectionException>()),
      );
      await adapter.dispose();
      expect(connection.responses.isClosed, isTrue);
      blocked.complete();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(connection.flushCount, 0);
      expect(connection.writes, [
        [1],
      ]);
      await transport.dispose();
    },
  );
  test(
    'notifying BLE response deadline invalidates state and closes device',
    () async {
      final transport = ble.FakeBleTransport();
      final adapter = KoiBleAdapter(transport: transport);
      await adapter.connect(
        const KoiBleConnectionConfig(deviceName: 'B', deviceId: 'B'),
      );
      await expectLater(
        adapter.sendAndReceive([1], timeout: const Duration(milliseconds: 2)),
        throwsA(isA<KoiConnectionException>()),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(adapter.isReady, isFalse);
      expect(transport.disconnectedDeviceIds, contains('B'));
      await adapter.connect(
        const KoiBleConnectionConfig(deviceName: 'B', deviceId: 'B'),
      );
      await adapter.sendChunks([
        [2],
      ]);
      expect(adapter.isReady, isTrue);
      await adapter.dispose();
      await transport.dispose();
    },
  );
  for (final notifications in [true, false]) {
    test(
      'BLE deadline stops later ATT packets (notifications=$notifications)',
      () async {
        final transport = _BlockedBle();
        if (!notifications) {
          transport.services = [
            BleService('FF00', [
              BleCharacteristic('FF01', [
                CharacteristicProperty.write,
              ], const []),
            ]),
          ];
        }
        final adapter = KoiBleAdapter(
          transport: transport,
          policy: const KoiConnectionPolicy(
            writeTimeout: Duration(milliseconds: 100),
            operationTimeout: Duration(milliseconds: 20),
          ),
        );
        await adapter.connect(
          const KoiBleConnectionConfig(deviceName: 'B', deviceId: 'B', mtu: 23),
        );
        await expectLater(
          adapter.sendChunks([List.filled(60, 1)]),
          throwsA(isA<KoiConnectionException>()),
        );
        expect(adapter.isReady, isFalse);
        transport.release.complete();
        await Future<void>.delayed(const Duration(milliseconds: 30));
        expect(transport.writes, hasLength(1));
        expect(transport.disconnectedDeviceIds, contains('B'));
        await adapter.dispose();
        await transport.dispose();
      },
    );
  }
}
