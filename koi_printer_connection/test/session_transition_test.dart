import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';
import 'package:koi_printer_connection/src/transport/koi_io.dart';

import 'koi_ble_adapter_test.dart' as ble;
import 'koi_classic_bt_adapter_test.dart' as classic;
import 'koi_network_adapter_test.dart' as tcp;

const _ble = KoiBleConnectionConfig(deviceName: 'BLE', deviceId: 'A');
const _classic = KoiClassicBluetoothConnectionConfig(
  deviceName: 'Classic',
  address: 'AA:BB',
);
const _tcp = KoiNetworkConnectionConfig(deviceName: 'TCP', host: 'A');

class _SlowBle extends ble.FakeBleTransport {
  final started = Completer<void>();
  final release = Completer<void>();
  final connected = <String>{};

  @override
  Future<void> connect(String deviceId, {required Duration timeout}) async {
    await super.connect(deviceId, timeout: timeout);
    if (connectCalls == 1) {
      started.complete();
      await release.future;
    }
    connected.add(deviceId);
  }

  @override
  Future<void> disconnect(String deviceId) async {
    await super.disconnect(deviceId);
    connected.remove(deviceId);
  }
}

class _SlowMtu extends ble.FakeBleTransport {
  final started = Completer<void>();
  final release = Completer<int>();

  @override
  Future<int> requestMtu(String deviceId, int expectedMtu) async {
    if (deviceId != 'A') return 23;
    started.complete();
    return release.future;
  }
}

class _SlowClassic extends classic.FakeClassicConnection {
  final closing = Completer<void>();
  final release = Completer<void>();

  @override
  Future<void> close() async {
    closing.complete();
    await release.future;
    await super.close();
  }
}

class _ClassicTransport extends classic.FakeClassicTransport {
  _ClassicTransport(this.first);

  final classic.FakeClassicConnection first;

  @override
  classic.FakeClassicConnection get nextConnection {
    if (connections.isNotEmpty) return super.nextConnection;
    connections.add(first);
    return first;
  }
}

class _BrokenCancellation extends classic.FakeClassicConnection {
  final events = StreamController<bool>(
    onCancel: () => throw StateError('stream cancellation failed'),
  );

  @override
  Stream<bool> get connectionState => events.stream;
}

void main() {
  test('ESC/POS handshake reports an input error only to the caller', () async {
    final errors = <Object>[];
    final done = Completer<void>();
    final fault = StateError('read failed during block exchange');
    Object? caught;
    unawaited(
      runZonedGuarded(() async {
        final input = StreamController<List<int>>();
        final router = KoiByteStreamRouter()..attach(input.stream);
        try {
          await router.request(
            [0x1d, 0x28, 0x43, 3, 0, 0, 53, 0],
            (_) async => input.addError(fault),
            timeout: const Duration(seconds: 1),
          );
        } on Object catch (error) {
          caught = error;
        } finally {
          await router.dispose();
          await input.close();
          done.complete();
        }
      }, (error, _) => errors.add(error)),
    );
    await done.future.timeout(const Duration(seconds: 2));
    expect(caught, same(fault));
    expect(errors, isEmpty);
  });

  for (final action in ['disconnect', 'dispose', 'replace', 'reopen']) {
    test(
      'late BLE connect after $action does not leak or close a newer link',
      () async {
        final transport = _SlowBle();
        final adapter = KoiBleAdapter(transport: transport);
        addTearDown(transport.dispose);
        addTearDown(adapter.dispose);
        final pending = expectLater(
          adapter.connect(_ble),
          throwsA(isA<KoiConnectionException>()),
        );
        await transport.started.future;
        switch (action) {
          case 'disconnect':
            await adapter.disconnect();
          case 'dispose':
            await adapter.dispose();
          case 'replace':
            await adapter.connect(_ble.copyWith(deviceId: 'B'));
          case 'reopen':
            await adapter.connect(_ble);
        }
        transport.release.complete();
        await pending;
        final active = switch (action) {
          'replace' => {'B'},
          'reopen' => {'A'},
          _ => <String>{},
        };
        expect(transport.connected, active);
        expect(adapter.isReady, active.isNotEmpty);
      },
    );
  }

  test('late BLE MTU response cannot enlarge replacement packets', () async {
    final transport = _SlowMtu();
    final adapter = KoiBleAdapter(transport: transport);
    addTearDown(transport.dispose);
    addTearDown(adapter.dispose);
    final pending = expectLater(
      adapter.connect(_ble),
      throwsA(isA<KoiConnectionException>()),
    );
    await transport.started.future;
    await adapter.connect(_ble.copyWith(deviceId: 'B'));
    transport.release.complete(185);
    await pending;
    await adapter.sendChunks([List.filled(21, 1)]);
    expect(transport.writes.map((w) => w.length), [20, 1]);
  });

  for (final type in ['BLE', 'Classic', 'TCP']) {
    test(
      '$type leaves ready immediately on disconnect and reconnect',
      () async {
        final (adapter, config) = _adapter(type);
        await adapter.connect(config);
        final replacement = adapter.connect(config);
        final readyDuringReplacement = adapter.isReady;
        await replacement;
        final stopping = adapter.disconnect();
        final readyDuringShutdown = adapter.isReady;
        await stopping;
        expect(readyDuringReplacement, isFalse);
        expect(readyDuringShutdown, isFalse);
      },
    );
  }

  for (final action in ['reconnect', 'dispose']) {
    test('Classic $action joins outstanding disconnect cleanup', () async {
      final old = _SlowClassic();
      final transport = _ClassicTransport(old);
      final adapter = KoiClassicBtAdapter(transport: transport);
      addTearDown(transport.dispose);
      addTearDown(adapter.dispose);
      await adapter.connect(_classic);
      final disconnect = adapter.disconnect();
      await old.closing.future;
      var finished = false;
      final next = action == 'reconnect'
          ? adapter.connect(_classic.copyWith(address: 'CC:DD'))
          : adapter.dispose();
      final observed = next.then((_) => finished = true);
      await Future<void>.delayed(Duration.zero);
      final finishedEarly = finished;
      old.release.complete();
      await disconnect;
      await observed;
      expect(adapter.isReady, action == 'reconnect');
      expect(finishedEarly, isFalse);
      expect(old.closeCalls, 1);
    });
  }

  test(
    'Classic link drop retires the session before asynchronous cleanup',
    () async {
      final old = _SlowClassic();
      final transport = _ClassicTransport(old);
      final adapter = KoiClassicBtAdapter(transport: transport);
      addTearDown(transport.dispose);
      addTearDown(adapter.dispose);
      await adapter.connect(_classic);
      final session = adapter.sessionId;
      old.connectionStates.add(false);
      await old.closing.future;
      old.release.complete();
      expect(adapter.isReady, isFalse);
      expect(adapter.sessionId, isNot(session));
      await adapter.dispose();
      expect(old.closeCalls, 1);
    },
  );

  test(
    'Classic closes physical link and status streams on cancellation error',
    () async {
      final connection = _BrokenCancellation();
      final transport = _ClassicTransport(connection);
      addTearDown(transport.dispose);
      addTearDown(connection.events.close);
      final adapter = KoiClassicBtAdapter(transport: transport);
      await adapter.connect(_classic);
      final stateClosed = adapter.stateStream.drain<void>();
      final statusClosed = adapter.hardwareStateStream.drain<void>();
      await expectLater(adapter.dispose(), throwsStateError);
      expect(connection.closeCalls, 1);
      await Future.wait([stateClosed, statusClosed])
          .timeout(const Duration(seconds: 1));
    },
  );

  for (final type in ['BLE', 'Classic']) {
    test(
      '$type consumes link-state stream errors and retires the link',
      () async {
        final transport = ble.FakeBleTransport();
        final classicTransport = classic.FakeClassicTransport();
        addTearDown(transport.dispose);
        addTearDown(classicTransport.dispose);
        final KoiPrinterAdapter adapter = type == 'BLE'
            ? KoiBleAdapter(transport: transport)
            : KoiClassicBtAdapter(transport: classicTransport);
        addTearDown(adapter.dispose);
        await adapter.connect(type == 'BLE' ? _ble : _classic);
        (type == 'BLE'
                ? transport.connectionStates
                : classicTransport.connections.single.connectionStates)
            .addError(StateError('link lost'));
        await Future<void>.delayed(Duration.zero);
        expect(adapter.isReady, isFalse);
      },
    );
  }
}

(KoiPrinterAdapter, KoiConnectionConfig) _adapter(String type) {
  final bleTransport = ble.FakeBleTransport();
  final classicTransport = classic.FakeClassicTransport();
  final tcpTransport = tcp.FakeNetworkTransport();
  addTearDown(bleTransport.dispose);
  addTearDown(classicTransport.dispose);
  addTearDown(tcpTransport.dispose);
  final KoiPrinterAdapter adapter = switch (type) {
    'BLE' => KoiBleAdapter(transport: bleTransport),
    'Classic' => KoiClassicBtAdapter(transport: classicTransport),
    _ => KoiNetworkAdapter(transport: tcpTransport),
  };
  addTearDown(adapter.dispose);
  return (
    adapter,
    switch (type) {
      'BLE' => _ble,
      'Classic' => _classic,
      _ => _tcp,
    },
  );
}
