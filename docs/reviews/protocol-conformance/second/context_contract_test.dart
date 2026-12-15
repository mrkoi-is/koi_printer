// Run from koi_printer_connection after direct_reply.py. Fake transport only.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';

import '../../../../koi_printer_connection/test/koi_network_adapter_test.dart'
    show FakeNetworkTransport;

void main() {
  final path = Platform.environment['KOI_CONTEXT_INPUTS']!;
  final rows = (jsonDecode(File(path).readAsStringSync()) as List)
      .cast<Map<String, dynamic>>();
  test('Each context-dependent stimulus occurs once', () {
    expect(rows.map((r) => r['id']).toSet(), hasLength(25));
    expect(rows, hasLength(25));
    expect(rows.where((r) => r['command'] == 'ACK'), hasLength(1));
  });
  for (final row in rows) {
    test(row['id'] as String, () async {
      final wire = (row['wire'] as List).cast<int>();
      final transport = FakeNetworkTransport();
      final adapter = KoiNetworkAdapter(transport: transport);
      addTearDown(() async {
        await adapter.dispose();
        await transport.dispose();
      });
      await adapter.connect(
        const KoiNetworkConnectionConfig(
          host: 'fixture.invalid',
          deviceName: 'memory',
        ),
      );
      final link = transport.connections.single;
      if (row['command'] == 'ACK') {
        expect(wire, [6]);
        const request = [29, 40, 76, 4, 0, 48, 64, 75, 67];
        for (final more in [false, true]) {
          final first = [55, 114, more ? 65 : 64, 65, 66, 0];
          const last = [55, 114, 64, 67, 68, 0];
          var count = 0;
          link.writes.clear();
          link.onWrite = (bytes) async {
            if (bytes.length > 1) {
              expect(bytes, request);
              link.responses.add(first);
            } else {
              expect(bytes, wire);
              if (++count == 1 && more) link.responses.add(last);
            }
          };
          expect((await adapter.sendAndReceive(request)).rawBytes, [
            ...first,
            if (more) ...last,
          ]);
          expect(link.writes, [request, wire, if (more) wire]);
        }
      } else {
        // Simulate two file behaviors. A user-defined payload has no
        // universally inferable delimiter or length.
        expect(koiReplyFramingForRequest(wire), isNull);
        await adapter.sendChunks([wire]);
        expect(link.writes, [wire]);
        link.onWrite = (_) async {
          link.responses
            ..add([79])
            ..add([75, 13, 10]);
        };
        expect(
          (await adapter.sendAndReceive(
            wire,
            framing: KoiReplyFraming.fixedLength(4),
          )).rawBytes,
          [79, 75, 13, 10],
        );
        expect(link.writes, [wire, wire]);
      }
      expect(link.inputListenCount, 1);
    });
  }
}
