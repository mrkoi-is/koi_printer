import 'dart:io';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

void main() {
  test(
    'GBK full repertoire matches an independent Python reference corpus',
    () {
      final text = File('test/fixtures/gbk_all_characters.txt')
          .readAsStringSync();
      final expected = File('test/fixtures/gbk_all_characters.bin')
          .readAsBytesSync();
      final encoded = koiGbk.encode(text);
      expect(encoded.length, expected.length);
      final mismatch = Iterable<int>.generate(expected.length)
          .where((i) => encoded[i] != expected[i])
          .firstOrNull;
      expect(mismatch, isNull, reason: 'First byte differing from Python GBK');
      expect(koiGbk.decode(expected), text);
    },
  );
  test('GBK preserves ASCII and known Chinese bytes, rejects '
      'malformed/unmappable data', () {
    expect(koiGbk.encode('A中'), [65, 0xd6, 0xd0]);
    expect(koiGbk.decode([65, 0xd6, 0xd0]), 'A中');
    expect(() => koiGbk.encode('😀'), throwsFormatException);
    for (final invalid in [
      [0x81],
      [0x81, 0],
      [256],
      [-1],
      [0x81, 256],
    ]) {
      expect(() => koiGbk.decode(invalid), throwsFormatException);
    }
  });
}
