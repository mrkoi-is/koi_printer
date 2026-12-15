import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';
import 'package:koi_printer_connection/src/transport/koi_io.dart';

void main() {
  final binary = KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.zpl)
      .singleWhere((c) => c.id == '^HV <binary>')
      .encodeRequest([
        '0',
        '256',
        '00 41',
        'ff',
        'F',
      ], zplSyntax: KoiZplSyntax(formatPrefix: 47, delimiter: 59));
  test(
    '^HV variable field length cannot distinguish a lost matching trailer',
    () {
      final inspection = koiReplyFramingForNativeRequest(binary)!;
      final prefix = [0, 65, ...List.generate(256, (i) => i)];
      expect(inspection.inspect([...prefix, 255]), KoiReplyProgress.complete);
      expect(inspection.inspect(prefix), KoiReplyProgress.complete);
      expect(
        inspection.inspect(prefix.sublist(0, prefix.length - 1)),
        KoiReplyProgress.incomplete,
      );
    },
  );
  final cases = <(String, List<int>, List<int>, KoiReplyFraming?)>[
    ('CPCL', [27, 104], [16], null),
    ('ESC/POS', [16, 4, 2], [18], null),
    ('TSPL', [27, 33, 83], [2, 80, 72, 64, 96, 3, 13, 10], null),
    (
      'ZPL',
      ascii.encode('~HQES'),
      ascii.encode(
        '\x02PRINTER STATUS\r\nERRORS: 1 00000000 00010000\r\nWARNINGS: 0 00000000 00000000\x03',
      ),
      null,
    ),
    (
      'SGD',
      ascii.encode('! U1 getvar "zpl.system_status"\r\n'),
      ascii.encode('"1,1,00000000,00010000,0,00000000,00000000"'),
      null,
    ),
    (
      'ZPL binary',
      [...'/XA'.codeUnits, ...binary.bytes, ...'/FS/XZ'.codeUnits],
      [0, 65, ...List.generate(256, (i) => i), 255],
      koiReplyFramingForNativeRequest(binary),
    ),
  ];
  for (final (label, q, reply, framing) in cases) {
    const timeout = Duration(milliseconds: 20);
    test('$label every split before and after writer completion', () async {
      final source = StreamController<List<int>>(sync: true);
      final router = KoiByteStreamRouter()..attach(source.stream);
      try {
        for (final before in [true, false]) {
          for (var i = 0; i <= reply.length; i++) {
            final sent = Completer<void>();
            final held = Completer<void>();
            final result = router.request(
              q,
              (bytes) async {
                expect(bytes, q);
                sent.complete();
                if (before) await held.future;
              },
              timeout: timeout,
              framing: framing,
            );
            await Future<void>.delayed(Duration.zero);
            await sent.future;
            for (final chunk in [
              reply.sublist(0, i),
              <int>[],
              reply.sublist(i),
            ]) {
              source.add(chunk);
              chunk.fillRange(0, chunk.length, 99);
              await Future<void>.delayed(Duration.zero);
            }
            held.complete();
            await Future<void>.delayed(Duration.zero);

            expect(await result, reply, reason: 'split $i');
          }
        }
      } finally {
        await router.dispose();
        await source.close();
      }
    });
    for (final reason in ['timeout', 'duplicate', 'closed', 'invalid byte']) {
      test('$label $reason cancels queued operation', () async {
        final source = StreamController<List<int>>(sync: true);
        final router = KoiByteStreamRouter()..attach(source.stream);
        var writes = 0;
        Future<List<int>> request() => router.request(
          q,
          (_) async {
            writes++;
          },
          timeout: timeout,
          framing: framing,
        );
        final first = expectLater(
          request(),
          reason == 'timeout'
              ? throwsA(isA<TimeoutException>())
              : reason == 'closed'
              ? throwsA(isA<KoiConnectionException>())
              : throwsFormatException,
        );
        final next = expectLater(request(), throwsA(anything));
        await Future<void>.delayed(Duration.zero);
        switch (reason) {
          case 'timeout':
            // The last data octet also equals the trailer. Removing
            // only the trailer creates a different, well-formed short frame.
            final missing = label == 'ZPL binary' ? 2 : 1;
            source.add(reply.sublist(0, reply.length - missing));
          case 'closed':
            await source.close();
          case 'duplicate':
            source.add([...reply, ...reply]);
          case 'invalid byte':
            source.add([...reply, 256]);
        }
        await Future<void>.delayed(Duration.zero);

        await first;
        if (!source.isClosed) source.add(reply);
        await Future<void>.delayed(Duration.zero);
        await next;
        expect(writes, 1);
        await router.dispose();
        await source.close();
      });
    }
  }
}
