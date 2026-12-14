import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

void main() {
  final forms = KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.zpl);
  KoiNativeCommand form(String id) =>
      forms.singleWhere((item) => item.id == id);
  String text(String id, List<String> args) =>
      ascii.decode(form(id).encode(args));

  test('pp. 298–299 allow units alone and omitted maintenance fields', () {
    expect(text('^MA', ['', '', '', '', 'M']), '^MA,,,,M');
    expect(text('^MA', ['C', 'Y', '5', '1']), '^MAC,Y,5,1');
    expect(text('^MA', ['R', '', '', '10']), '^MAR,,,10');
    expect(text('^MA', ['R']), '^MAR');
    expect(() => text('^MA', ['R', '', '151']), throwsFormatException);
  });

  test('P1134473-11EN pp. 160–161, 276 and 320 respect device options', () {
    for (final alias in ['E,E,R,A', 'B,E,R,E', 'E,E,R,E']) {
      expect(text('^CM', [...alias.split(','), 'M']), '^CM$alias,M');
    }
    expect(() => text('^CM', ['A', 'A', 'R', 'E', 'M']), throwsFormatException);
    expect(text('~JS', ['55']), '~JS55');
    for (final rate in ['9', '91']) {
      expect(() => text('~JS', [rate]), throwsFormatException);
    }
    expect(text('~PM', ['DEMO5']), '~PMDEMO5');
    expect(text('~PM', ['DEMO5', '0']), '~PMDEMO5,0');
  });

  test(
    'pp. 346–347, 352–353 support wildcard and destination-dependent routing',
    () {
      expect(text('^SQ', ['*', '*']), '^SQ*,*');
      expect(text('^SX', ['*', 'B', 'Y', 'Y']), '^SX*,B,Y,Y');
      expect(
        text('^SX', ['A', 'C', 'Y', 'N', 'demo@example.org']),
        '^SXA,C,Y,N,demo@example.org',
      );
      expect(
        text('^SX', ['P', 'E', '', '', '192.0.2.3', '0']),
        '^SXP,E,,,192.0.2.3,0',
      );
      expect(
        () => text('^SX', ['A', 'E', '', '', '192.0.2.3', '65536']),
        throwsFormatException,
      );
    },
  );

  test('pp. 378, 385, 393 keep existing defaults and independent limits', () {
    expect(text('^KC', ['1']), '^KC1');
    expect(text('^WA', ['L']), '^WAL');
    final prefix = ['Shelf', 'Alice', 'Desk'];
    expect(text('^NN', prefix), '^NNShelf,Alice,Desk');
    expect(
      text('^NN', [...prefix, '', '', 'T' * 20]),
      '^NNShelf,Alice,Desk,,,${'T' * 20}',
    );
    for (final (index, limit) in [17, 50, 50, 19, 19, 20].indexed) {
      final args = [...prefix, 'A', 'B', 'C']..[index] = 'X' * (limit + 1);
      expect(() => text('^NN', args), throwsFormatException);
    }
  });

  test('pp. 395, 406 and 408 retain WEP slots and both documented lengths', () {
    for (final (legacy, code, size) in [('40', '02', 5), ('128', '03', 13)]) {
      expect(text('^WE $legacy', ['2']), '^WE$legacy,2');
      for (final key in ['R' * size, 'Z' * (size * 2)]) {
        final args = ['1', 'O', 'S', key, '', '', ''];
        expect(text('^WE $legacy', args), '^WE$legacy,1,O,S,$key');
        expect(text('^WX $code', args), '^WX$code,1,O,S,$key,,,');
      }
      expect(
        () => text('^WX $code', ['1', 'O', 'H', 'Z' * (size * 2), '', '', '']),
        throwsFormatException,
      );
    }
  });

  test(
    'pp. 239, 415–417 and 424–439 use printer defaults for absent fields',
    () {
      expect(text('^HV', ['9']), '^HV9');
      expect(text('^HR <range>', ['OPEN', '', 'B5']), '^HROPEN,,B5');
      expect(text('^RB', ['96']), '^RB96');
      expect(text('^RF', ['R']), '^RFR');
      expect(text('^RS', ['8']), '^RS8');
      expect(text('^RU', ['111']), '^RU111');
    },
  );
}
