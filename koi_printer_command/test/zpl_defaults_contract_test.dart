// Independent wire fixtures from Zebra P1134473-11EN Rev A. None of the
// expected parameter orders, value domains or defaults come from the catalog.
import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

final Map<String, KoiNativeCommand> _forms = {
  for (final command in KoiNativeCommandCatalog.forProtocol(
    KoiCommandProtocol.zpl,
  ))
    command.id: command,
};

String _wire(String id, List<String> args) =>
    ascii.decode(_forms[id]!.encode(args));

// A set bit means "specified". Commas are significant before the last value.
// Check both fixed-width editor lists and the SDK's short argument lists.
void _positions(String id, List<String> sample) {
  for (var mask = 0; mask < 1 << sample.length; mask++) {
    final fields = [
      for (var i = 0; i < sample.length; i++)
        if ((mask & (1 << i)) == 0) '' else sample[i],
    ];
    final short = fields.take(mask.bitLength).toList();
    final expected = '$id${short.join(',')}';
    expect(_wire(id, fields), expected, reason: '$id mask=$mask');
    expect(_wire(id, short), expected, reason: '$id mask=$mask short');
  }
}

void main() {
  test('pp. 94–95 and 104 Code 128 inherits the current ^BY height', () {
    for (final (module, mode, expected) in const [
      ('2', 'A', '^BY2,2.5,193^FO33,400^BCN,,N,N,N,A'),
      ('3', 'U', '^BY3,2.5,193^FO33,200^BCN,,N,N,N,U'),
    ]) {
      final bytes = [
        ..._forms['^BY']!.encode([module, '2.5', '193']),
        ..._forms['^FO']!.encode(['33', if (mode == 'A') '400' else '200']),
        ..._forms['^BC']!.encode(['N', '', 'N', 'N', 'N', mode]),
      ];
      expect(ascii.decode(bytes), expected);
    }
    expect(_wire('^BC', ['N', '193', 'N', 'N', 'N', 'A']), '^BCN,193,N,N,N,A');
    expect(_wire('^BC', ['N', '100', 'Y', 'N', 'N']), '^BCN,100,Y,N,N');
  });

  test('p. 54 exercise: omitted ^PR, ^BY and ^PQ suffixes', () {
    expect(_wire('^PR', ['4']), '^PR4');
    expect(_wire('^PR', ['6']), '^PR6');
    expect(_wire('^BY', ['2']), '^BY2');
    expect(_wire('^BY', ['2', '3']), '^BY2,3');
    expect(_wire('^PQ', ['4']), '^PQ4');
    expect(_wire('^PQ', ['50', '10', '1', 'Y']), '^PQ50,10,1,Y');
  });

  test('pp. 326–327 all ^PR permitted codes and skipped speed fields', () {
    const common = [
      '2',
      '3',
      '4',
      '5',
      '6',
      '7',
      '8',
      '9',
      '10',
      '11',
      '12',
      '13',
      '14',
      'A',
      'B',
      'C',
      'D',
      'E',
    ];
    for (final rate in common) {
      expect(_wire('^PR', [rate]), '^PR$rate');
      expect(_wire('^PR', ['', rate]), '^PR,$rate');
      expect(_wire('^PR', ['', '', rate]), '^PR,,$rate');
    }
    expect(_wire('^PR', ['1']), '^PR1');
    for (final invalid in const [
      ['0'],
      ['15'],
      ['F'],
      ['2', '1'],
      ['2', '', '1'],
      ['2', '2', '2', '2'],
    ]) {
      expect(() => _wire('^PR', invalid), throwsFormatException);
    }
  });

  test('pp. 94–95 Code 128 enumerations, height limits and invalid fields', () {
    for (final rotation in const ['N', 'R', 'I', 'B']) {
      expect(_wire('^BC', [rotation]), '^BC$rotation');
    }
    for (final mode in const ['N', 'U', 'A', 'D']) {
      expect(_wire('^BC', ['', '', '', '', '', mode]), '^BC,,,,,$mode');
    }
    for (final value in const ['N', 'Y']) {
      expect(_wire('^BC', ['', '', value]), '^BC,,$value');
      expect(_wire('^BC', ['', '', '', value]), '^BC,,,$value');
      expect(_wire('^BC', ['', '', '', '', value]), '^BC,,,,$value');
    }
    for (final height in const ['1', '32000']) {
      expect(_wire('^BC', ['', height]), '^BC,$height');
    }
    for (final invalid in const [
      ['X'],
      ['', '0'],
      ['', '32001'],
      ['', '2.5'],
      ['', '', 'A'],
      ['', '', '', 'A'],
      ['', '', '', '', 'A'],
      ['', '', '', '', '', 'X'],
    ]) {
      expect(() => _wire('^BC', invalid), throwsFormatException);
    }
  });

  test('pp. 152–153 nonstandard syntax carries across shortened commands', () {
    final syntax = KoiZplSyntax(formatPrefix: 0x2f, delimiter: 0x3b);
    final bytes = [
      ..._forms['^PR']!.encodeRequest(['4'], zplSyntax: syntax).bytes,
      ..._forms['^BY']!.encodeWithZplSyntax(['2', '', '120'], syntax).bytes,
      ..._forms['^BC']!.encodeWithZplSyntax([
        '',
        '',
        'N',
        '',
        '',
        'A',
      ], syntax).bytes,
    ];
    expect(ascii.decode(bytes), '/PR4/BY2;;120/BC;;N;;;A');
    expect(
      () => _forms['^PR']!.encodeWithZplSyntax([
        '4',
      ], KoiZplSyntax(delimiter: 0x34)),
      throwsFormatException,
    );
  });

  test(
    'pp. 60–61, 154 and 208 omitted font dimensions inherit ^CF and ^FW',
    () {
      expect(_wire('^A', ['0']), '^A0');
      expect(_wire('^A', ['0', '', '30']), '^A0,30');
      expect(_wire('^A', ['0', 'R', '', '12']), '^A0R,,12');
      expect(_wire('^CF', ['A', '', '24']), '^CFA,,24');
      expect(_wire('^FW', ['R']) + _wire('^A', ['0']), '^FWR^A0');
      expect(() => _wire('^A', []), throwsFormatException);
      expect(_wire('^A@', ['N', '30', '40']), '^A@N,30,40');
      expect(() => _wire('~DB', []), throwsFormatException);
      expect(() => _wire('^CC', []), throwsFormatException);
    },
  );

  test(
    'pp. 294, 301 and 333 ^LL case and ^MD tenths on supported printers',
    () {
      expect(_wire('^LL', ['400']), '^LL400');
      for (final value in const ['Y', 'N', 'y', 'n']) {
        expect(_wire('^LL', ['400', value]), '^LL400,$value');
      }
      expect(_wire('^MD', ['8.3']), '^MD8.3');
      expect(_wire('^MD', ['-9']), '^MD-9');
      for (final bad in ['30.1', '-30.1', '1.23', 'NaN', '1e1']) {
        expect(() => _wire('^MD', [bad]), throwsFormatException);
      }
    },
  );

  test('pp. 181–183 and 318–320 use ~DY and ~PL per the body and examples', () {
    expect(_wire('~PL', ['0']), '~PL000');
    expect(_wire('~PL', ['255']), '~PL255');
    expect(() => _wire('~PL', ['256']), throwsFormatException);
    expect(
      _forms['~DY <binary font>']!.encode(['E:FONTFILE.TTF', 'T', '00FF']),
      [
        ...ascii.encode('~DYE:FONTFILE.TTF,B,T,2,,'),
        0,
        255,
      ],
    );
  });

  test('pp. 305–306 delayed cut is a separate control request', () {
    expect(_wire('^MM', ['D']), '^MMD');
    expect(_wire('~JK', []), '~JK');
    expect(_forms['~JK']!.deviceOperation, isTrue);
    expect(_forms['~JK']!.requiresSeparateTransmission, isTrue);
    expect(_forms['^MM']!.requiresSeparateTransmission, isFalse);
    expect(() => _wire('~JK', ['1']), throwsFormatException);
    final custom = _forms['~JK']!.encodeWithZplSyntax(
      [],
      KoiZplSyntax(controlPrefix: 0x21),
    );
    expect(ascii.decode(custom.bytes), '!JK');
  });

  test('pp. 249 and 373 image references omit optional suffixes', () {
    expect(_wire('^IS', ['R:IMAGE.GRF']), '^ISR:IMAGE.GRF');
    expect(_wire('^XG', ['R:IMAGE.GRF']), '^XGR:IMAGE.GRF');
    expect(_wire('^XG', ['R:IMAGE.GRF', '', '2']), '^XGR:IMAGE.GRF,,2');
    expect(() => _wire('^XG', ['R:IMAGE.GRF', '11']), throwsFormatException);
  });

  test('p. 351 only provided date and time fields are zero padded', () {
    expect(_wire('^ST', ['2', '29']), '^ST02,29');
    expect(_wire('^ST', ['', '', '', '9', '1']), '^ST,,,09,01');
    expect(_wire('^ST', ['2', '29', '2024']), '^ST02,29,2024');
    expect(() => _wire('^ST', ['2', '29', '2025']), throwsFormatException);
    expect(() => _wire('^ST', ['4', '31']), throwsFormatException);
    expect(() => _wire('^ST', ['', '', '', '24']), throwsFormatException);
  });

  test('pp. 62–63 ^A@ may reuse the preceding font file', () {
    expect(
      _wire('^A@', ['N', '50', '50', 'B:CYRI_UB.FNT']) +
          _wire('^A@', ['N', '40', '40']),
      '^A@N,50,50,B:CYRI_UB.FNT^A@N,40,40',
    );
    expect(() => _wire('^A@', ['', '', '', 'bad name']), throwsFormatException);
  });

  test('pp. 144–146 ^BX can use the firmware default ECC 200 escape', () {
    expect(_wire('^BX', []), '^BX');
    expect(_wire('^BX', ['N', '3']), '^BXN,3');
    expect(_wire('^BX', ['N', '3', '80', '9', '9']), '^BXN,3,80,9,9');
    expect(_wire('^BX', ['N', '3', '200', '', '', '', '~']), '^BXN,3,200,,,,~');
    // Both examples on p. 146 are embedded images, absent from extracted text.
    expect(_wire('^BX', ['N', '10', '200']), '^BXN,10,200');
    expect(
      _wire('^BX', ['N', '10', '200', '', '', '', '', '2']),
      '^BXN,10,200,,,,,2',
    );
  });

  test('pp. 190, 335 and 339 field limits and optional increments', () {
    final data = 'A' * 3072;
    expect(_wire('^FD', [data]), '^FH_^FD$data');
    expect(() => _wire('^FD', ['${data}A']), throwsFormatException);
    expect(_wire('^SF', ['AAdddd']), '^SFAAdddd');
    expect(_wire('^SF', ['AAdddd', '1']), '^SFAAdddd,1');
    expect(_wire('^SL', ['30']), '^SL30');
    expect(_wire('^SL', ['', '13']), '^SL,13');
    expect(() => _wire('^SL', ['1000']), throwsFormatException);
  });

  test(
    'pp. 78, 111 and 142 PLANET, MicroPDF417 and UPC-A cap height at 9999 dots',
    () {
      for (final id in ['^B5', '^BF', '^BU']) {
        expect(_wire(id, ['N', '9999']), '${id}N,9999');
        expect(() => _wire(id, ['N', '10000']), throwsFormatException);
      }
    },
  );

  // Pairs use explicit handbook values. The generated subset masks exercise
  // every position independently, including holes before later arguments.
  for (final (id, page, fields) in const [
    ('^A@', 62, ['I', '40', '20', 'B:CYRI_UB.FNT']),
    ('^B0', 64, ['I', '3', 'N', '03', 'N', '2', 'ID1']),
    ('^BO', 124, ['R', '2', 'Y', '201', 'Y', '3', 'T1']),
    ('^B1', 66, ['R', 'N', '25', 'Y', 'N']),
    ('^B2', 68, ['B', '30', 'N', 'Y', 'Y']),
    ('^B3', 70, ['I', 'Y', '30', 'Y', 'N']),
    ('^B4', 74, ['I', '4', 'A', '2']),
    ('^B5', 78, ['R', '30', 'Y', 'Y']),
    ('^B7', 79, ['I', '4', '2', '3', '8', 'Y']),
    ('^B8', 83, ['N', '30', 'N', 'N']),
    ('^B9', 85, ['R', '45', 'Y', 'N', 'Y']),
    ('^BA', 87, ['B', '32', 'N', 'Y', 'N']),
    ('^BB', 90, ['I', '8', 'Y', '10', '3', 'E']),
    ('^BC', 94, ['N', '193', 'Y', 'N', 'Y', 'A']),
    ('^BD', 106, ['3', '1', '3']),
    ('^BE', 109, ['N', '30', 'Y', 'N']),
    ('^BF', 111, ['R', '4', '13']),
    ('^BI', 114, ['R', '20', 'Y', 'N']),
    ('^BJ', 116, ['N', '35', 'Y', 'N']),
    ('^BK', 118, ['B', 'N', '40', 'Y', 'N', 'A', 'D']),
    ('^BL', 120, ['R', '32', 'Y']),
    ('^BM', 122, ['B', 'C', '40', 'Y', 'N', 'N']),
    ('^BP', 126, ['I', 'Y', '30', 'N', 'Y']),
    ('^BQ', 128, ['N', '2', '4', 'Q', '7']),
    ('^BR', 135, ['R', '6', '3', '1', '30', '12']),
    ('^BS', 137, ['B', '45', 'Y', 'N']),
    ('^BT', 140, ['N', '2', '2.5', '40', '2', '4']),
    ('^BU', 142, ['N', '30', 'Y', 'N', 'Y']),
    ('^BX', 144, ['N', '3', '80', '9', '9', '6', '_', '1']),
    ('^BY', 148, ['2', '2.5', '193']),
    ('^BZ', 150, ['R', '40', 'N', 'Y', '3']),
    ('^FB', 186, ['120', '3', '-1', 'R', '5']),
    ('^FC', 189, ['!', '@', '#']),
    ('^FE', 191, ['#']),
    ('^FH', 193, ['_']),
    ('^FP', 202, ['V', '5']),
    ('^LH', 293, ['10', '15']),
    ('^SL', 339, ['T', '1']),
    ('^FO', 201, ['20', '30']),
    ('^FT', 205, ['40', '50']),
    ('^FW', 208, ['I', '2']),
    ('^GB', 210, ['45', '32', '2', 'B', '4']),
    ('^GC', 212, ['25', '2', 'W']),
    ('^GD', 213, ['25', '30', '2', 'W', 'L']),
    ('^GE', 214, ['25', '30', '2', 'B']),
    ('^GS', 217, ['R', '30', '40']),
    ('^MF', 302, ['C', 'N']),
    ('^ST', 351, ['02', '29', '2024', '03', '04', '05', 'A']),
    ('^XS', 374, ['N', 'Y']),
    ('^PA', 315, ['1', '1', '1', '1']),
    ('^PQ', 324, ['50', '10', '1', 'Y', 'N']),
    ('^PR', 326, ['4', '6', '2']),
    ('^TB', 356, ['I', '100', '45']),
  ]) {
    test('p. $page $id all omission masks', () => _positions(id, fields));
  }
}
