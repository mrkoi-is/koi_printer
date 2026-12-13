import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

KoiNativeCommand _cpcl(String id) => KoiNativeCommandCatalog.forProtocol(
  KoiCommandProtocol.cpcl,
).singleWhere((form) => form.id == id);

void main() {
  test('linear barcodes encode both directions and native aliases', () {
    expect(
      _cpcl('BARCODE type CODABAR')
          .encode(['1', '2', '20', '25', '150', 'A12345B']),
      ascii.encode('BARCODE CODABAR 1 2 20 25 150 A12345B\r\n'),
    );
    expect(
      _cpcl('VBARCODE type UPCE5')
          .encode(['1', '2', '40', '20', '30', '1234567 12345']),
      ascii.encode('VBARCODE UPCE5 1 2 40 20 30 1234567 12345\r\n'),
    );
    expect(
      _cpcl('VB')
          .encode(['POSTNET', '1', '30', '20', '12.5', '30', '12345-6789']),
      ascii.encode('VB POSTNET 1 30 20 12.5 30 12345-6789\r\n'),
    );
  });

  test('EAN validates supplied checksum and exact supplement length', () {
    const layout = ['1', '2', '20', '10', '10'];
    final command = _cpcl('BARCODE type EAN132');
    expect(
      command.encode([...layout, '4006381333931 12']),
      ascii.encode('BARCODE EAN132 1 2 20 10 10 4006381333931 12\r\n'),
    );
    for (final invalid in [
      '4006381333939 12',
      '400638133393 123',
      '40063813339312',
    ]) {
      expect(() => command.encode([...layout, invalid]), throwsFormatException);
    }
    expect(
      () => _cpcl('BARCODE type MSI').encode([...layout, '12345678901234']),
      throwsFormatException,
    );
    expect(
      () => _cpcl('B').encode(['FIM', '1', '5', '20', '10', '10', 'A']),
      throwsFormatException,
    );
  });

  test('binary Code 128 maps the reserved line bytes and preserves FNC1', () {
    final command = _cpcl('B <bytes>');
    const fields = ['1', '2', '40', '10', '10'];
    expect(command.encode(['128A', ...fields, '00 0A 0D 86 41']), [
      ...ascii.encode('B 128A 1 2 40 10 10 '),
      135,
      136,
      137,
      134,
      65,
      13,
      10,
    ]);
    expect(command.encode(['128A', ...fields, '82 61 41']), [
      ...ascii.encode('B 128A 1 2 40 10 10 '),
      130,
      97,
      65,
      13,
      10,
    ]);
    for (final (input, escaped) in [('00', 135), ('0A', 136), ('0D', 137)]) {
      expect(command.encode(['128B', ...fields, '82 $input 61']), [
        ...ascii.encode('B 128B 1 2 40 10 10 '),
        130,
        escaped,
        97,
        13,
        10,
      ]);
    }
    for (final args in [
      ['128A', ...fields, '61'],
      ['128A', ...fields, '82'],
      ['128A', ...fields, '82 86'],
      ['128A', ...fields, '82 00'],
      ['128C', ...fields, '80 31 32'],
      ['128C', ...fields, '41'],
      ['FIM', ...fields, '41 0D 0A'],
    ]) {
      expect(() => command.encode(args), throwsFormatException);
    }
  });

  test(
    'Code 128 uses each explicit code-set switch before validating data',
    () {
      final command = _cpcl('B <bytes>');
      final wire = command.encode([
        '128A',
        '1',
        '2',
        '40',
        '10',
        '10',
        '83 31 32 84 61 85 00',
      ]);
      expect(wire, [
        ...ascii.encode('B 128A 1 2 40 10 10 '),
        131,
        49,
        50,
        132,
        97,
        133,
        135,
        13,
        10,
      ]);
    },
  );

  test('barcode text separates built-in, scalable and OFF settings', () {
    expect(_cpcl('BT').encode(['7', '0', '2']), ascii.encode('BT 7 0 2\r\n'));
    expect(
      _cpcl('BARCODE-TEXT <scalable font>')
          .encode(['VERAMOIT.TTF', '35', '35', '5']),
      ascii.encode('BARCODE-TEXT VERAMOIT.TTF 35 35 5\r\n'),
    );
    expect(
      _cpcl('BARCODE-TEXT OFF').encode([]),
      ascii.encode('BARCODE-TEXT OFF\r\n'),
    );
    expect(
      () => _cpcl('BT').encode(['FONT.CSF', '0', '2']),
      throwsFormatException,
    );
  });
}
