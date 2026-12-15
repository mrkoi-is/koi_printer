import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';

const _deadline = Duration(seconds: 3);

// The peer checks literal requests and returns independent, distinguishable
// readings. Withhold the final byte of a valid response on the old socket.
typedef _Case = ({
  KoiCommandProtocol protocol,
  String id,
  List<String> args,
  List<int> query,
  List<int> previous,
  List<int> current,
  Object? Function(List<int>) decode,
  Object expected,
});

final _cases = <_Case>[
  (
    protocol: KoiCommandProtocol.escPos,
    id: 'GS g 2',
    args: ['198'],
    query: [0x1d, 0x67, 0x32, 0, 198, 0],
    previous: [0x5f, 0x39, 0x39, 0],
    current: [0x5f, 0x34, 0x32, 0],
    decode: KoiEscPosControlReply.tryDecodeMaintenanceCounter,
    expected: 42,
  ),
  (
    protocol: KoiCommandProtocol.tspl,
    id: '~!A',
    args: [],
    query: [0x7e, 0x21, 0x41],
    previous: ascii.encode('1024\r'),
    current: ascii.encode('4096\r'),
    decode: (bytes) => int.parse(ascii.decode(bytes).trim()),
    expected: 4096,
  ),
  (
    protocol: KoiCommandProtocol.cpcl,
    id: 'GET-DATE',
    args: [],
    query: ascii.encode('! U1 GET-DATE\r\n'),
    previous: ascii.encode('12-31-2025\x00'),
    current: ascii.encode('02-29-2024\x00'),
    decode: KoiCpclStatusReply.tryDecodeDate,
    expected: DateTime.utc(2024, 2, 29),
  ),
  (
    protocol: KoiCommandProtocol.zpl,
    id: '~HB',
    args: [],
    query: ascii.encode('~HB'),
    previous: ascii.encode('\x0209.00,08.10,23\x03\r\n'),
    current: ascii.encode('\x0208.25,07.80,-23\x03\r\n'),
    decode: KoiZplStatusQuery.parseBatteryStatus,
    expected: (headVolts: 8.25, batteryVolts: 7.8, temperatureCelsius: -23),
  ),
];

void main() {
  for (final fixture in _cases) {
    test(
      '${fixture.protocol.name} TCP timeout isolates a late reply and '
      'reassembles a split ${fixture.id} after automatic reconnect',
      () async {
        final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        final sockets = <Socket>[];
        final requests = <List<int>>[];
        final received = [Completer<Socket>(), Completer<Socket>()];
        final listener = server.listen((socket) {
          final index = sockets.length;
          sockets.add(socket);
          final bytes = <int>[];
          requests.add(bytes);
          socket.listen((part) {
            bytes.addAll(part);
            if (index < received.length &&
                !received[index].isCompleted &&
                bytes.length >= fixture.query.length) {
              received[index].complete(socket);
            }
          });
        });
        final adapter = KoiNetworkAdapter(
          policy: const KoiConnectionPolicy(
            autoReconnectInterval: Duration.zero,
            maxRetries: 1,
          ),
        );
        addTearDown(() async {
          await adapter.dispose();
          for (final socket in sockets) {
            socket.destroy();
          }
          await listener.cancel();
          await server.close();
        });
        await adapter.connect(
          KoiNetworkConnectionConfig(
            deviceName: 'Loopback',
            host: '127.0.0.1',
            port: server.port,
            autoReconnect: true,
          ),
        );
        final session = adapter.sessionId;
        final ready = adapter.stateStream.firstWhere(
          (state) =>
              state == KoiConnectionState.ready && adapter.sessionId != session,
        );
        final command = KoiNativeCommandCatalog.forProtocol(fixture.protocol)
            .singleWhere((c) => c.id == fixture.id);
        final request = command.encodeRequest(fixture.args);
        expect(request.bytes, fixture.query);
        final native = koiReplyFramingForNativeRequest(request)!;
        expect(native.inspect(fixture.previous), KoiReplyProgress.complete);
        expect(fixture.decode(fixture.previous), isNot(fixture.expected));

        // Use byte-based framing on the original session and typed framing
        // after reconnect. Both paths must wait for an entire frame.
        final timeout = expectLater(
          adapter.sendAndReceive(
            request.bytes,
            timeout: const Duration(milliseconds: 350),
          ),
          throwsA(
            isA<KoiConnectionException>().having(
              (error) => error.code,
              'code',
              KoiConnectionErrorCode.timeout,
            ),
          ),
        );
        final old = await received.first.future.timeout(_deadline);
        expect(requests.first, fixture.query);
        old.add(fixture.previous.sublist(0, fixture.previous.length - 1));
        await old.flush();
        await timeout;
        await ready.timeout(_deadline);
        expect(adapter.sessionId, greaterThan(session));

        // Wait for the real client-side inspector before writing the last
        // byte. Flushing two socket writes alone does not ensure two reads.
        final prefixRead = Completer<(List<int>, KoiReplyProgress)>();
        final prefix = fixture.current.sublist(0, fixture.current.length - 1);
        final result = adapter.sendAndReceive(
          request.bytes,
          timeout: _deadline,
          framing: KoiReplyFraming(
            maxBytes: native.maxBytes,
            waitForDeadline: native.waitForDeadline,
            inspect: (bytes) {
              final progress = native.inspect(bytes);
              if (!prefixRead.isCompleted && bytes.length >= prefix.length) {
                prefixRead.complete((List.of(bytes), progress));
              }
              return progress;
            },
          ),
        );
        final current = await received.last.future.timeout(_deadline);
        expect(current, isNot(same(old)));
        expect(requests.last, fixture.query);
        // A delayed terminator and an entire repeated reading arrive at
        // the old connection only once the new query is in flight.
        old.add([fixture.previous.last, ...fixture.previous]);
        await old.flush();
        current.add(prefix);
        await current.flush();
        final (partial, state) = await prefixRead.future.timeout(_deadline);
        expect(partial, prefix);
        expect(state, KoiReplyProgress.incomplete);
        current.add([fixture.current.last]);
        await current.flush();
        final reply = (await result).data!;
        expect(reply, fixture.current);
        expect(fixture.decode(reply), fixture.expected);
        expect(requests, [fixture.query, fixture.query]);
        expect(adapter.isReady, isTrue);
      },
    );
  }
}
