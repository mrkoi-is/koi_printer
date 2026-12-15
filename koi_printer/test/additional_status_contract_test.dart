import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'mock_printer_adapter.dart';

class StatusAdapter extends MockPrinterAdapter {
  StatusAdapter(this.responses, {super.connectionType})
    : super(initialState: KoiConnectionState.ready);
  final List<Object> responses;
  final requests = <List<int>>[];
  @override
  Future<KoiDeviceReply> sendAndReceive(
    List<int> bytes, {
    bool strict = false,
    Duration timeout = const Duration(seconds: 2),
  }) async {
    requests.add(List.of(bytes));
    final response = responses.removeAt(0);
    if (response is Exception) throw response;
    return KoiDeviceReply(response as List<int>);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'CPCL queries primary status, preserves warnings, and reports busy',
    () async {
      final adapter = StatusAdapter(
        [
          [0x10],
          [0x09],
          [0x07],
          [0x00, 0x04],
        ],
        connectionType: KoiConnectionType.classicBluetooth,
      );
      addTearDown(adapter.dispose);
      Future<KoiHardwareStatus> query() =>
          koiQueryHardwareStatus(adapter, KoiCommandProtocol.cpcl);

      final ready = await query();
      expect(ready.state, KoiPrinterHardwareState.ready);
      expect(ready.raw, [0x10]);
      final busy = await query();
      expect(busy.state, KoiPrinterHardwareState.busy);
      expect(busy.warnings, {'batteryLow'});
      expect(busy.faults, isEmpty);
      final fault = await query();
      expect(fault.state, KoiPrinterHardwareState.error);
      expect(fault.faults, {'outOfPaper', 'coverOpen'});
      final invalid = await query();
      expect(invalid.state, KoiPrinterHardwareState.unknown);
      expect(invalid.raw, [0, 4]);
      expect(adapter.requests, List.filled(4, [0x1b, 0x68]));
    },
  );

  test(
    'TSPL reports activity, media and mechanism faults from extended status',
    () async {
      final adapter = StatusAdapter([
        [2, 0x40, 0x41, 0x40, 0x40, 3, 13, 10],
        [2, 0x50, 0x40, 0x40, 0x40, 3, 13, 10],
        [2, 0x40, 0x48, 0x40, 0x40, 3, 13, 10],
        [2, 0x45, 0x6b, 0x5f, 0x6f, 3, 13, 10],
        [2, 0x40, 0x40, 0x60, 0x50, 3, 13, 10],
        [2, 0x40, 0x40, 0x40, 0x40, 3, 13],
      ], connectionType: KoiConnectionType.network);
      addTearDown(adapter.dispose);
      Future<KoiHardwareStatus> query() =>
          koiQueryHardwareStatus(adapter, KoiCommandProtocol.tspl);

      final ready = await query();
      expect(ready.state, KoiPrinterHardwareState.ready);
      expect(ready.warnings, {'paperLow'});
      expect((await query()).state, KoiPrinterHardwareState.busy);
      final fullBuffer = await query();
      expect(fullBuffer.state, KoiPrinterHardwareState.busy);
      expect(fullBuffer.warnings, {'receiveBufferFull'});
      final fault = await query();
      expect(fault.state, KoiPrinterHardwareState.error);
      expect(fault.faults, {
        'deviceError',
        'printheadOverTemperature',
        'motorOverTemperature',
        'printheadError',
        'cutterError',
        'insufficientMemory',
        'outOfPaper',
        'paperJam',
        'ribbonOut',
        'ribbonJam',
        'coverOpen',
      });
      expect(fault.warnings, {
        'paperLow',
        'ribbonLow',
        'receiveBufferFull',
        'badPrintheadElement',
      });
      final unfamiliar = await query();
      expect(unfamiliar.state, KoiPrinterHardwareState.error);
      expect(unfamiliar.faults, {'deviceError'});
      expect((await query()).state, KoiPrinterHardwareState.unknown);
      expect(adapter.requests, List.filled(6, [0x1b, 0x21, 0x53]));
    },
  );

  test(
    'ZPL exposes warnings over BLE and Classic without marking ready as error',
    () async {
      const reply =
          '\x02PRINTER STATUS\r\nERRORS: 0 00000000 00000000\r\n'
          'WARNINGS: 1 00000001 00000FFF\x03';
      for (final type in [
        KoiConnectionType.ble,
        KoiConnectionType.classicBluetooth,
      ]) {
        final adapter = StatusAdapter([reply.codeUnits], connectionType: type);
        addTearDown(adapter.dispose);
        final result = await koiQueryHardwareStatus(
          adapter,
          KoiCommandProtocol.zpl,
        );
        expect(adapter.requests, ['~HQES'.codeUnits]);
        expect(result.state, KoiPrinterHardwareState.ready);
        expect(result.warnings, {
          'cleanPrinthead',
          'replacePrinthead',
          'calibrateMedia',
          'paperLow',
          'paperBeforeHead',
          'blackMarkDetected',
          'paperAfterHead',
          'presenterLoopReady',
          'presenterSensor',
          'retractReady',
          'paperRetracting',
          'paperAtBin',
          'deviceWarning',
        });
        expect(result.raw, reply.codeUnits);
      }
    },
  );

  test(
    'label manager uses the known profile or explicitly selected protocol',
    () async {
      SharedPreferences.setMockInitialValues({});
      final adapter = StatusAdapter([
        [0],
        [2, 0x40, 0x40, 0x40, 0x40, 3, 13, 10],
      ]);
      final db = KoiPrinterProfileDb()
        ..addProfile(
          const KoiPrinterProfile(
            id: 'cpcl-status',
            name: 'CPCL status',
            vendor: 'Zebra',
            protocols: [KoiCommandProtocol.cpcl],
            connections: [KoiConnectionType.ble],
          ),
        );
      final manager = KoiPrinterManager(
        storage: KoiPrinterStorage(await SharedPreferences.getInstance()),
        profileDb: db,
        labelAdapter: adapter,
      );
      addTearDown(manager.close);
      expect(
        await manager.checkLabelStatus(),
        KoiPrinterHardwareState.unsupported,
      );
      expect(adapter.requests, isEmpty);
      await manager.connectLabelPrinter(
        const KoiBleConnectionConfig(
          deviceName: 'CPCL status',
          deviceId: 'test',
        ),
        profileId: 'cpcl-status',
      );
      expect(await manager.checkLabelStatus(), KoiPrinterHardwareState.ready);
      expect(
        await manager.checkLabelStatus(protocol: KoiCommandProtocol.tspl),
        KoiPrinterHardwareState.ready,
      );
      expect(adapter.requests, [
        [0x1b, 0x68],
        [0x1b, 0x21, 0x53],
      ]);
    },
  );

  test('status replies from a replaced session are discarded', () async {
    for (final (protocol, reply) in const [
      (KoiCommandProtocol.escPos, [0x52]),
      (KoiCommandProtocol.cpcl, [0]),
    ]) {
      final adapter = _PendingStatusAdapter();
      addTearDown(adapter.dispose);
      final result = koiQueryHardwareStatus(adapter, protocol);
      adapter.replaceSessionWithReply(reply);
      expect((await result).state, KoiPrinterHardwareState.unknown);
      expect(adapter.queries, 1);
    }
  });
  test('ZPL queries and parses a fragmented ~HQES TCP status frame', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final peers = <Socket>[];
    final payload =
        '\x02\r\nPRINTER STATUS\r\n'
                'ERRORS: 1 00000000 00000005\r\n'
                'WARNINGS: 1 00000000 00000002\r\n\x03'
            .codeUnits;
    final query = Completer<List<int>>();
    final listener = server.listen((peer) {
      peers.add(peer);
      final request = <int>[];
      peer.listen((bytes) async {
        request.addAll(bytes);
        if (request.length < 5 || query.isCompleted) return;
        query.complete(request);
        peer.add(payload.take(21).toList());
        await peer.flush();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        peer.add(payload.skip(21).toList());
        await peer.flush();
      });
    });
    final adapter = KoiNetworkAdapter();
    addTearDown(() async {
      await adapter.dispose();
      for (final peer in peers) {
        peer.destroy();
      }
      await listener.cancel();
      await server.close();
    });
    await adapter.connect(
      KoiNetworkConnectionConfig(
        deviceName: 'ZPL loopback',
        host: server.address.address,
        port: server.port,
      ),
    );

    final status = await koiQueryHardwareStatus(
      adapter,
      KoiCommandProtocol.zpl,
    );
    expect(query.isCompleted, isTrue);
    expect(await query.future, '~HQES'.codeUnits);
    expect(status.state, KoiPrinterHardwareState.error);
    expect(status.faults, {'deviceError', 'coverOpen', 'outOfPaper'});
    expect(status.raw, payload);
    expect(KoiZplStatusQuery.parse(status.raw)?.warnings, (0, 2));
  });

  test('ZPL status rejects partial, inconsistent and competing reports', () {
    const base =
        '\x02PRINTER STATUS\r\n'
        'ERRORS: 0 00000000 00000000\r\n'
        'WARNINGS: 0 00000000 00000000\r\n';
    const complete = '$base\x03';
    expect(KoiZplStatusQuery.parse(complete.codeUnits)?.errors, (0, 0));
    for (final bad in [
      base,
      '$complete$complete',
      complete.replaceFirst('ERRORS: 0', 'ERRORS: 1'),
      complete.replaceFirst('WARNINGS:', 'ERRORS:'),
    ]) {
      expect(KoiZplStatusQuery.parse(bad.codeUnits), isNull);
    }
  });

  test('ZPL hardware status identifies documented group 1 faults', () async {
    final adapter = StatusAdapter([
      for (final mask in ['000FF3FF', '00000000'])
        '\x02PRINTER STATUS\r\n'
                'ERRORS: ${mask == '00000000' ? 0 : 1} 00000000 $mask\r\n'
                'WARNINGS: 1 00000000 00000002\x03'
            .codeUnits,
    ], connectionType: KoiConnectionType.network);
    addTearDown(adapter.dispose);
    final fault = await koiQueryHardwareStatus(adapter, KoiCommandProtocol.zpl);
    expect(fault.state, KoiPrinterHardwareState.error);
    expect(fault.faults, {
      'deviceError',
      'outOfPaper',
      'ribbonOut',
      'coverOpen',
      'cutterError',
      'printheadOverTemperature',
      'motorOverTemperature',
      'badPrintheadElement',
      'printheadDetectionError',
      'invalidFirmwareConfig',
      'printheadThermistorOpen',
      'paperJamDuringRetract',
      'presenterNotRunning',
      'paperFeedError',
      'clearPaperPathFailed',
      'paused',
      'retractTimedOut',
      'blackMarkCalibrationError',
      'blackMarkNotFound',
    });
    final ready = await koiQueryHardwareStatus(adapter, KoiCommandProtocol.zpl);
    expect(ready.state, KoiPrinterHardwareState.ready);
    expect(ready.faults, isEmpty);
  });

  test(
    'TCP never reports the first of competing status frames as ready',
    () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final peers = <Socket>[];
      final subscription = server.listen((peer) {
        peers.add(peer);
        peer.listen((_) async {
          peer.add([0x12]);
          await peer.flush();
          await Future<void>.delayed(const Duration(milliseconds: 20));
          peer.add([0x16]);
          await peer.flush();
        });
      });
      final adapter = KoiNetworkAdapter();
      addTearDown(() async {
        await adapter.dispose();
        for (final peer in peers) {
          peer.destroy();
        }
        await subscription.cancel();
        await server.close();
      });
      await adapter.connect(
        KoiNetworkConnectionConfig(
          deviceName: 'Loopback',
          host: server.address.address,
          port: server.port,
        ),
      );
      final result = await koiQueryHardwareStatus(
        adapter,
        KoiCommandProtocol.escPos,
      );
      expect(result.state, KoiPrinterHardwareState.unknown);
      expect(result.raw, [0x12, 0x16]);
      expect(result.faults, isEmpty);
    },
  );
  test(
    'CON-04 status aggregates confirmed faults without guessing overheat',
    () async {
      final adapter = StatusAdapter([
        [0x76],
        [0x7a],
      ]);
      addTearDown(adapter.dispose);
      final status = await koiQueryHardwareStatus(
        adapter,
        KoiCommandProtocol.escPos,
      );
      expect(status.state, KoiPrinterHardwareState.error);
      expect(
        status.faults,
        containsAll([
          'coverOpen',
          'outOfPaper',
          'deviceError',
          'cutterError',
          'unrecoverableError',
          'autoRecoverableError',
        ]),
      );
      expect(status.faults, isNot(contains('overheated')));
      expect(adapter.requests, [
        [16, 4, 2],
        [16, 4, 3],
      ]);
    },
  );
  test(
    'DLE EOT reports a recoverable fault from a valid detail reply',
    () async {
      final adapter = StatusAdapter([
        [0x52],
        [0x16],
      ]);
      addTearDown(adapter.dispose);
      final status = await koiQueryHardwareStatus(
        adapter,
        KoiCommandProtocol.escPos,
      );
      expect(status.state, KoiPrinterHardwareState.error);
      expect(status.faults, {'deviceError', 'recoverableError'});
      expect(status.raw, [0x52, 0x16]);
    },
  );

  test(
    'invalid or unavailable error details cannot invent new faults',
    () async {
      for (final details in <Object>[
        [0xff],
        [0x16, 0x16],
        TimeoutException('no details'),
      ]) {
        final adapter = StatusAdapter([
          [0x52],
          details,
        ]);
        addTearDown(adapter.dispose);
        final status = await koiQueryHardwareStatus(
          adapter,
          KoiCommandProtocol.escPos,
        );
        expect(status.state, KoiPrinterHardwareState.error);
        expect(status.faults, {'deviceError'});
        expect(status.raw, [0x52, if (details is List<int>) ...details]);
      }
    },
  );
  test(
    'CON-04 distinguishes malformed replies and unsupported output channels',
    () async {
      final adapter = StatusAdapter([
        [0],
        const KoiConnectionException(
          code: KoiConnectionErrorCode.unsupported,
          operation: 'sendAndReceive',
          message: 'The device has no read characteristic',
        ),
      ]);
      addTearDown(adapter.dispose);
      expect(
        (await koiQueryHardwareStatus(
          adapter,
          KoiCommandProtocol.escPos,
        )).state,
        KoiPrinterHardwareState.unknown,
      );
      expect(
        (await koiQueryHardwareStatus(adapter, KoiCommandProtocol.cpcl)).state,
        KoiPrinterHardwareState.unsupported,
      );
      expect(adapter.requests, [
        [16, 4, 2],
        [0x1b, 0x68],
      ]);
    },
  );
  test(
    'SDK-07 bundled printer profiles load through the actual asset bundle',
    () async {
      final db = KoiPrinterProfileDb();
      await db.loadFromAsset();
      expect(db.profiles, isNotEmpty);
    },
  );
}

class _PendingStatusAdapter extends MockPrinterAdapter {
  _PendingStatusAdapter() : super(initialState: KoiConnectionState.ready);

  final _reply = Completer<List<int>>();
  int _session = 0;
  int queries = 0;

  @override
  int get sessionId => _session;

  @override
  Future<KoiDeviceReply> sendAndReceive(
    List<int> bytes, {
    bool strict = false,
    Duration timeout = const Duration(seconds: 2),
  }) {
    queries++;
    return _reply.future.then(KoiDeviceReply.new);
  }

  void replaceSessionWithReply(List<int> reply) {
    _session++;
    _reply.complete(reply);
  }
}
