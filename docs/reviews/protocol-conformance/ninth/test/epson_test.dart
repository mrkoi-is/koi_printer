import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

void main() {
  const p = KoiCommandProtocol.escPos;
  final catalog = {
    for (final form in KoiNativeCommandCatalog.forProtocol(p)) form.id: form,
  };

  test('Epson Function 5 k, record order, length carry and maximum', () {
    const id = 'GS ( E <fn=5> <records>';
    for (final n in [1, 2, 84, 85, 86, 21843, 21844]) {
      final data = '05faff' * n;
      final payload = 3 * n + 1;
      final expected = [
        29,
        40,
        69,
        payload & 255,
        payload >> 8,
        5,
        for (var i = 0; i < n; i++) ...[5, 250, 255],
      ];
      expect(catalog[id]!.encode([data]), expected);
      final program = KoiNativeProgram(
        protocol: p,
        instructions: [
          (id, [data]),
        ],
      );
      expect(KoiNativeProgram.fromJson(program.toJson()).bytes, expected);
    }
    for (final bad in [
      '',
      '00',
      '0500',
      '05faff00',
      '00faff',
      '05faff000000',
      '05faff' * 21845,
    ]) {
      expect(() => catalog[id]!.encode([bad]), throwsFormatException);
      expect(
        () => KoiNativeProgram(
          protocol: p,
          instructions: [
            (id, [bad]),
          ],
        ),
        throwsFormatException,
      );
    }
  });

  for (final (fn, kind, wireId, item, value) in [
    (6, KoiEscPosSettingReplyKind.customized, 39, 5, 65535),
    (6, KoiEscPosSettingReplyKind.customized, 39, 118, 0),
    (12, KoiEscPosSettingReplyKind.serial, 51, 1, 115200),
    (12, KoiEscPosSettingReplyKind.serial, 51, 4, 8),
    (16, KoiEscPosSettingReplyKind.usb, 82, 1, 0),
    (16, KoiEscPosSettingReplyKind.usb, 82, 32, 1),
  ]) {
    test(
      'Function $fn response for $item, length, ownership and malformed bytes',
      () {
        final query = catalog['GS ( E <fn=$fn>']!.encodeRequest(['$item']);
        expect(query.bytes, [29, 40, 69, 2, 0, fn, item]);
        final rule = koiReplyFramingForNativeRequest(query)!;
        List<int> frame(String number, String result) => [
          55,
          wireId,
          ...ascii.encode(number),
          31,
          ...ascii.encode(result),
          0,
        ];
        final valid = frame('$item', '$value');
        expect(kind.tryDecode(valid), (item: item, value: value));
        expect(rule.inspect(valid), KoiReplyProgress.complete);
        for (var end = 0; end < valid.length; end++) {
          final prefix = valid.sublist(0, end);
          expect(kind.tryDecode(prefix), isNull);
          expect(rule.inspect(prefix), isNot(KoiReplyProgress.complete));
        }
        expect(
          rule.inspect(frame(item == 1 ? '2' : '1', '$value')),
          isNot(KoiReplyProgress.complete),
        );
        for (final invalid in [
          frame('', '$value'),
          frame('$item', ''),
          frame('000$item', '$value'),
          frame('$item', '+1'),
          frame('$item', '1.0'),
          frame('$item', '000000'),
          frame('$item', '123456'),
          if (fn == 6) frame('$item', '65536'),
          if (fn == 12) frame('0$item', '$value'),
          if (fn == 16) ...[
            frame('00$item', '$value'),
            frame('$item', '01'),
            frame('2', '1'),
          ],
          [0, ...valid.skip(1)],
          [55, 0, ...valid.skip(2)],
          [...valid, 0],
        ]) {
          expect(kind.tryDecode(invalid), isNull, reason: invalid.toString());
          expect(
            rule.inspect(invalid),
            isNot(KoiReplyProgress.complete),
            reason: invalid.toString(),
          );
        }
      },
    );
  }
}
