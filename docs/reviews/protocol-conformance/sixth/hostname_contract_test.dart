import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

// Zebra P1134473-11EN pp. 1270–1271, independent of generic DNS validation.
void main() {
  for (final protocol in [KoiCommandProtocol.cpcl, KoiCommandProtocol.zpl]) {
    for (final framing in KoiSgdFraming.values) {
      test('hostname grammar $protocol $framing', () {
        KoiNativeProgram program(String id, List<String> values) =>
            KoiNativeProgram(
              protocol: protocol,
              framing: framing,
              instructions: [(id, values)],
            );
        void check(String id, List<String> values, String payload) {
          final expected = switch (framing) {
            KoiSgdFraming.crLf => '! U1 $payload\r\n',
            KoiSgdFraming.space => '! U1 $payload ',
            KoiSgdFraming.batch => '! U $payload END \r\n',
          };
          final candidate = program(id, values);
          expect(ascii.decode(candidate.bytes), expected);
          expect(
            KoiNativeProgram.fromJson(
              jsonDecode(jsonEncode(candidate.toJson())),
            ).bytes,
            ascii.encode(expected),
          );
        }

        check('getvar ip.hostname', [], 'getvar "ip.hostname"');
        void sample(String value, bool valid) {
          if (valid) {
            check('setvar ip.hostname', [
              value,
            ], 'setvar "ip.hostname" "$value"');
          } else {
            expect(
              () => program('setvar ip.hostname', [value]),
              throwsFormatException,
              reason: value.codeUnits.toString(),
            );
          }
        }

        for (var n = 0; n <= 64; n++) {
          sample('A' * n, n >= 2 && n <= 63);
        }
        const valid =
            'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-';
        for (var n = 0; n < 128; n++) {
          final c = String.fromCharCode(n);
          for (final value in ['${c}ab', 'a${c}b', 'ab$c']) {
            sample(value, valid.contains(c));
          }
        }
        for (final value in ['印刷', 'tést', 'A－B', 'A😀']) {
          sample(value, false);
        }
      });
    }
  }
}
