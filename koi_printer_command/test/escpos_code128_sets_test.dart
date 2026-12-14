import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

void main() {
  test('Epson GS k 73 keeps explicit sets and counts pairs as one symbol', () {
    for (final (input, wire, dots) in [
      ('{A1Z', [123, 65, 49, 90], 114),
      ('{A\x00_', [123, 65, 0, 95], 114),
      ('{C1234', [123, 67, 49, 50, 51, 52], 114),
      ('{B1234', [123, 66, 49, 50, 51, 52], 158),
      ('1234', [123, 66, 49, 50, 51, 52], 158),
    ]) {
      final item = KoiBarcodeElement(data: input);
      final restored = koiTicketElementFromJson(
        koiTicketElementToJson(item),
      ) as KoiBarcodeElement;
      final result = const KoiEscPosRenderer().render(
        KoiTicketDocument(elements: [restored]),
      );
      expect(result.isValid, isTrue, reason: input);
      final bytes = result.expand((chunk) => chunk).toList();
      final start = bytes.indexOf(0x6b);
      expect(bytes.skip(start - 1).take(4 + wire.length), [
        29,
        107,
        73,
        wire.length,
        ...wire,
      ]);
      expect(KoiLayoutPlanner.barcodePatternDots(restored), dots);
    }
  });
  test('GS k 73 mixed sets and escapes have one wire and dot plan', () {
    final native = KoiNativeCommandCatalog.forProtocol(
      KoiCommandProtocol.escPos,
    ).singleWhere((form) => form.id == 'GS k <m=73>');
    for (final (input, caption, symbols) in [
      ('{B}', '}', 1),
      ('{B{Babc', 'abc', 3),
      ('{A{AAB', 'AB', 2),
      ('{C{C12', '12', 1),
      ('{B{{', '{', 1),
      ('{B\x7f', ' ', 1),
      ('{A\x00A\x1f', ' A ', 3),
      ('{A{SaB', 'aB', 3),
      ('{A{S{{Z', '{Z', 3),
      ('{B{S\x03a', ' a', 3),
      ('{C12{Babc', '12abc', 5),
      ('{Babc{C12{1{AZ', 'abc12 Z', 8),
      ('{C00{199', '00 99', 3),
      ('{B{1{2{3{4', '    ', 4),
      ('{A{1{2{3{4', '    ', 4),
    ]) {
      final field = KoiBarcodeElement(data: input);
      final result = const KoiEscPosRenderer().render(
        KoiTicketDocument(elements: [field]),
      )..throwIfInvalid();
      final wire = ascii.encode(input);
      final expected = [29, 107, 73, wire.length, ...wire];
      final hex = wire.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      expect(native.encode([hex]), expected);
      final sent = result.expand((chunk) => chunk).toList();
      expect(sent.skip(sent.indexOf(107) - 1).take(expected.length), expected);
      final parsed = KoiEscPosCode128.tryParse(input)!;
      final dots = (35 + symbols * 11) * 2;
      expect(parsed.caption, caption);
      expect(KoiLayoutPlanner.barcodePatternDots(field), dots);
      expect(parsed.runs(2).reduce((a, b) => a + b), dots);
      expect(parsed.runs(1).skip((symbols + 2) * 6).join(), '2331112');
    }
  });

  test('GS k 73 length counts escaped bytes, widths count symbols', () {
    expect(KoiEscPosCode128.tryParse('a' * 253)!.wire, '{B${'a' * 253}');
    expect(KoiEscPosCode128.tryParse('a' * 254), isNull);
    expect(KoiEscPosCode128.tryParse('{C${'12' * 126}'), isNotNull);
    expect(KoiEscPosCode128.tryParse('{C${'12' * 127}'), isNull);
    // Start B 104, A 33, B 34, C 35, sum mod 103 = 1, stop.
    expect(
      KoiEscPosCode128.tryParse('ABC')!.runs(1).join(),
      '2112141113231311231313212221222331112',
    );
    expect(KoiEscPosCode128.tryParse('ABC', requirePrefix: true), isNull);
  });

  test('malformed Code 128 fails before writing', () {
    for (final data in [
      '{A',
      '{B',
      '{C',
      '{C1',
      '{C1B',
      '{Ca1',
      '{Aa',
      '{A`',
      '{C1{Babc',
      '{C12{2',
      '{C12{S0',
      '{B{S',
      '{A{S{A',
      '{A{S\x00',
      '{B{Sa',
      '{B{',
      '{B{0',
      '{B{C',
      '{A\x60',
      '{B\x80',
      '{C{1A0',
      '{C00{4',
      '{B{X1',
      '{A{{',
      '{B\x00',
    ]) {
      final result = const KoiEscPosRenderer().render(
        KoiTicketDocument(elements: [KoiBarcodeElement(data: data)]),
      );
      expect(result.chunks, isEmpty, reason: data);
    }
  });
}
