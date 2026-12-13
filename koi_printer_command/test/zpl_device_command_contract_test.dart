import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

void main() {
  final forms = KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.zpl);
  KoiNativeCommand form(String id) =>
      forms.singleWhere((spec) => spec.id == id);

  String wire(String id, List<String> args) =>
      ascii.decode(form(id).encode(args));

  test(
    'Zebra ^KC retains default slots and validates custom identifier bytes',
    () {
      expect(form('^KC').deviceOperation, isTrue);
      expect(wire('^KC', ['', '', '', '']), '^KC');
      expect(wire('^KC', ['', '0', '', '']), '^KC,0');
      expect(wire('^KC', ['3', '', '', 'AAFF']), '^KC3,,,AAFF');
      expect(wire('^KC', ['2', '', 'ABC', 'ID1']), '^KC2,,ABC,ID1');
      expect(wire('^KC', ['3', '', 'abcdef', 'aaff']), '^KC3,,abcdef,aaff');
      for (final args in const [
        ['2', '', '', 'X'],
        ['3', '', '', '0af'],
        ['3', '', 'xy', 'aaff'],
        ['1', '', '', 'ID'],
      ]) {
        expect(() => wire('^KC', args), throwsFormatException);
      }
    },
  );

  test('every ZPL form has a unique ID and a working editor example', () {
    final ids = <String>{};
    for (final command in forms) {
      expect(ids.add(command.id), isTrue, reason: command.id);
      expect(
        command.encode([
          for (final argument in command.arguments) argument.example,
        ]),
        isNotEmpty,
        reason: command.id,
      );
    }
  });

  test('ZPL ^HV preserves independently omitted parameters', () {
    for (final (parameters, expected) in const [
      (['1', '', '8-byte Tag ID Data:', '', ''], '^HV1,,8-byte Tag ID Data:'),
      (['', '2', '', '', 'L'], '^HV,2,,,L'),
      (['0', '256', '', 'END', ''], '^HV0,256,,END'),
      (['9999', '', '', '', ''], '^HV9999'),
      (['', '', '', '', ''], '^HV'),
    ]) {
      expect(wire('^HV', parameters), expected);
    }
    expect(
      wire('^HV <binary>', ['', '', '', '00 FF', '']),
      '^FH_^HV,,,_00_FF',
    );
    expect(wire('^HV <binary>', ['', '', '', '', 'L']), '^HV,,,,L');
    for (final parameters in const [
      ['10000', '', '', '', ''],
      ['', '0', '', '', ''],
      ['', '257', '', '', ''],
      ['', '', '', '', 'X'],
    ]) {
      expect(() => wire('^HV', parameters), throwsFormatException);
      expect(() => wire('^HV <binary>', parameters), throwsFormatException);
    }
  });

  test(
    'device settings retain case, reserved fields and fixed-width numbers',
    () {
      expect(wire('^JJ', ['1', '4', 'l', 'e', 'e', 'd']), '^JJ1,4,l,e,e,d');
      expect(wire('~NC', ['7']), '~NC007');
      expect(wire('^KP', ['8']), '^KP0008');
      expect(wire('^CM', ['E', 'B', 'R', 'A', '']), '^CME,B,R,A');
      expect(
        () => form('^CM').encode(['E', 'E', 'R', 'A', '']),
        throwsFormatException,
      );
    },
  );

  test(
    'Zebra host query returns data and write query prints the same topics',
    () {
      const topics = [
        'ES',
        'HA',
        'JT',
        'MA',
        'MI',
        'OD',
        'PH',
        'PP',
        'SN',
        'UI',
      ];
      for (final topic in topics) {
        expect(wire('~HQ', [topic]), '~HQ$topic');
        expect(wire('~WQ', [topic]), '~WQ$topic');
      }
      expect(form('~HQ').expectsReply, isTrue);
      expect(form('~WQ').expectsReply, isFalse);
      expect(form('~WQ').deviceOperation, isTrue);
    },
  );

  test('Zebra ~HQES parses its framed error and warning examples', () {
    const example =
        '\x02PRINTER STATUS\r\n'
        'ERRORS:         1 00000000 00000005\r\n'
        'WARNINGS:       1 00000000 00000002\x03';
    expect(KoiZplStatusQuery.queryPrinterStatus(), ascii.encode('~HQES'));
    expect(
      KoiZplStatusQuery.parse(ascii.encode(example)),
      (errors: (0, 5), warnings: (0, 2)),
    );
    for (final bytes in [
      <int>[],
      [2, ...List.filled(2047, 32), 3],
      [0, ...example.codeUnits.skip(1)],
      example.codeUnits.take(example.length - 1).toList(),
      [2, 255, 3],
      example.replaceAll('\r\n', '\n').codeUnits,
      example.replaceFirst('PRINTER', '\x0bPRINTER').codeUnits,
      example.replaceFirst(' STATUS', ' SETTINGS').codeUnits,
      example.replaceFirst('WARNINGS:', 'ERRORS:').codeUnits,
      example.replaceFirst('ERRORS:', 'STATUS:').codeUnits,
      example
          .replaceFirst('1 00000000 00000005', '0 00000000 00000005')
          .codeUnits,
      example.replaceFirst('00000005', '00005').codeUnits,
    ]) {
      expect(KoiZplStatusQuery.parse(bytes), isNull, reason: bytes.toString());
    }
  });

  test('Zebra ~HB decodes complete voltage and temperature replies', () {
    expect(
      KoiZplStatusQuery.parseBatteryStatus(
        '\x0208.25,07.80,-23\x03\r\n'.codeUnits,
      ),
      (headVolts: 8.25, batteryVolts: 7.8, temperatureCelsius: -23),
    );
    expect(
      KoiZplStatusQuery.parseBatteryStatus('\x021.01,2.03,9\x03\r\n'.codeUnits),
      (headVolts: 1.01, batteryVolts: 2.03, temperatureCelsius: 9),
    );
    for (final invalid in [
      '',
      '\x0208.25,07.80,23\x03\r',
      '\x0108.25,07.80,23\x03\r\n',
      '\x0208.25,07.80,23\x04\r\n',
      '\x0208.25,07.80,23\x030\n',
      '\x0208.25,07.80,23\x03\rX',
      '\x0208.25,07.80,\xff23\x03\r\n',
      '\x0208.25,07.80,${'9' * 65}\x03\r\n',
      '\x0208.25,07.80,${'9' * 20}\x03\r\n',
      '\x0208,07.80,123\x03\r\n',
    ]) {
      expect(KoiZplStatusQuery.parseBatteryStatus(invalid.codeUnits), isNull);
    }
  });

  test('Zebra zpl.system_status accepts both documented quote layouts', () {
    const paused = '"1,1,00000000,00000004,0,00000000,00000000"';
    const ready = '"0","0","00000000","00000000","0","00000000","00000000"';
    expect(
      KoiZplStatusQuery.parseSgd(ascii.encode(paused)),
      (paused: true, errors: (0, 4), warnings: (0, 0)),
    );
    expect(
      KoiZplStatusQuery.parseSgd(ascii.encode(ready)),
      (paused: false, errors: (0, 0), warnings: (0, 0)),
    );
    expect(
      KoiZplStatusQuery.parseSgd(
        ascii.encode('"0,1,80000000,0000000b,1,00000001,00000000"'),
      ),
      (paused: false, errors: (0x80000000, 11), warnings: (1, 0)),
    );
    for (final invalid in [
      '"0,0,00000000,00000000,0,00000000"'.codeUnits,
      '"$ready$paused"'.codeUnits,
      paused.replaceFirst('"1,', '"2,').codeUnits,
      paused.replaceFirst('1,00000000', '0,00000000').codeUnits,
      paused.substring(1).codeUnits,
      paused.substring(0, paused.length - 1).codeUnits,
      [34, ...List.filled(127, 48), 34],
      [34, 255, 34],
      [34],
    ]) {
      expect(KoiZplStatusQuery.parseSgd(invalid), isNull);
    }
  });

  test(
    'Zebra RFID forms preserve omitted calibration and setup parameters',
    () {
      expect(
        wire('^HR <range>', [
          'start',
          'end',
          'B20',
          'F42',
          'M',
          '',
          '',
          '',
          '',
        ]),
        '^HRstart,end,B20,F42,M',
      );
      expect(
        wire('^HR <range>', ['', '', '', 'B0', '', '', '25', '', 'B7']),
        '^HR,,,B0,,,25,,B7',
      );
      expect(wire('^HR <range>', List.filled(9, '')), '^HR');
      for (final values in [
        ['', '', 'B10', 'B10', '', '', '', '', ''],
        ['', '', 'F0', 'B0', '', '', '', '', ''],
        ['', '', 'F1000', 'A', '', '', '', '', ''],
        ['', '', 'F0', 'B31', '', '', '', '', ''],
        ['', '', 'F0', 'A', '', '22', '20', '', ''],
        ['', '', 'F0', 'A', '', '', '', 'B4', 'A1'],
      ]) {
        expect(() => wire('^HR <range>', values), throwsFormatException);
      }

      expect(wire('^RS', ['', '520', '', '', '', '', '']), '^RS,520');
      expect(wire('^RS', ['', 'B10', '', '', '', '', '']), '^RS,B10');
      expect(wire('^RS', ['', 'up', '', '', '', '', '1']), '^RS,up,,,,,,1');
      expect(wire('^RS', List.filled(7, '')), '^RS');
      expect(
        form('^RS').encodeWithZplSyntax(
          ['', 'F1', '', '', 'P', '', 'A'],
          KoiZplSyntax(formatPrefix: 0x2f, delimiter: 0x3b),
        ).bytes,
        ascii.encode('/RS;F1;;;P;;;A'),
      );
      expect(
        () => wire('^RS', ['', 'B31', '', '', '', '', '']),
        throwsFormatException,
      );
      expect(
        () => wire('^RS', ['', '', '', '', '', '', 'Z']),
        throwsFormatException,
      );
    },
  );

  test(
    'host verification supports literal delimiters and binary response markers',
    () {
      expect(form('^HV').expectsReply, isTrue);
      expect(
        wire('^HV', ['0', '8', 'EPC[,', ']^_', 'L']),
        '^FH_^HV0,8,EPC[_2C,]_5E_5F,L',
      );
      expect(
        wire('^HV <binary>', ['0', '8', '45 50 43 5B', '5D 0D 0A', 'L']),
        '^FH_^HV0,8,_45_50_43_5B,_5D_0D_0A,L',
      );
    },
  );

  test('wireless modes preserve WEP slots and compact credential layouts', () {
    expect(wire('^WX', []), '^WX01');
    expect(
      wire('^WE 128', ['4', '', 'H', '', '', '', 'A1' * 13]),
      '^WE128,4,,H,,,,${'A1' * 13}',
    );
    expect(
      wire('^WX 02', ['4', 'O', 'S', '', '', '', 'ABCDE']),
      '^WX02,4,O,S,,,,ABCDE',
    );
    expect(wire('^WX 05', ['username', 'secret']), '^WX05,username,secret');
    expect(wire('^WX 10', ['secret']), '^WX10,secret');
    expect(
      wire('^WX 15', ['user', 'secret', 'domain', 'KDC']),
      '^WX15,user,secret,domain,KDC',
    );
    expect(
      () => form('^WX 02').encode(['1', 'O', 'H', 'ABCDE', '', '', '']),
      throwsFormatException,
    );
    expect(() => form('^WX 09').encode(['secret']), throwsFormatException);
    expect(
      () => form('^WX 05').encode(['user^XZ', 'secret']),
      throwsFormatException,
    );
    expect(
      form('^WS').encode(['Café', 'I', 'L', '1', '15', '0x7FF', '0']),
      latin1.encode('^WSCafé,I,L,1,15,0x7FF,0'),
    );
  });

  test('RFID reads, partitions and password writes preserve native fields', () {
    expect(form('~HL').deviceOperation, isTrue);
    expect(form('~HL').expectsReply, isTrue);
    expect(wire('^RB', ['96', '10,26,60']), '^RB96,10,26,60');
    expect(() => form('^RB').encode(['97', '10,26,60']), throwsFormatException);
    expect(wire('^RF', ['R', 'H', '0', '8', '2']), '^RFR,H,0,8,2');
    expect(wire('^RF', ['', '', '', '', '']), '^RF');
    expect(wire('^RF', ['R', '', '0', '', '2']), '^RFR,,0,,2');
    expect(
      wire('^RF <write>', ['W', 'H', '', '', 'A', '1122334455667788']),
      '^RFW,H,,,A^FD1122334455667788^FS',
    );
    expect(
      () => form('^RF <write>').encode(['W', 'H', '', '', 'A', '112233']),
      throwsFormatException,
    );
    expect(
      wire('^RF <write password>', ['', '88887777']),
      '^RFW,H,P^FD,88887777^FS',
    );
    expect(wire('^RF <use password>', ['12345678']), '^RFS,H,P^FD12345678^FS');
    expect(wire('^RLB', ['0', '4']), '^RLB,0,4');
    expect(wire('^RLM', ['', '', '', 'L']), '^RLM,,,,L');
    expect(wire('^RW', ['', '', 'D3']), '^RW,,D3');
  });

  test('RFID partitions preserve explicitly omitted stored parameters', () {
    expect(wire('^RB', ['', '']), '^RB');
    expect(wire('^RB', ['96', '']), '^RB96');
    expect(wire('^RB', ['', '10,26,60']), '^RB,10,26,60');
    expect(wire('^RB', ['96', '10, ,60']), '^RB96,10,,60');
    expect(wire('^RB', ['96', '10,26,']), '^RB96,10,26,');
    expect(
      form('^RB').encodeWithZplSyntax(
        ['', ',16,48'],
        KoiZplSyntax(formatPrefix: 0x2f, delimiter: 0x3b),
      ).bytes,
      ascii.encode('/RB;;16;48'),
    );
    for (final values in [
      ['96', '10,0,86'],
      ['80', '16,65'],
      ['24', '10,,14'],
      ['90', '10,,10'],
      ['97', '10,26,60'],
      ['17', List.filled(17, '1').join(',')],
    ]) {
      expect(
        () => wire('^RB', values),
        throwsFormatException,
        reason: '$values',
      );
    }
  });

  test(
    'RFID writes document serial substitutions and their expanded sizes',
    () {
      const id = '^RF <write>';
      expect(wire('^RU', ['', '']), '^RU');
      expect(wire(id, ['W', 'H', '', '', '', '12#H']), '^RFW,H^FD12#H^FS');
      expect(wire(id, ['W', 'H', '', '', '', '#F']), '^RFW,H^FD#F^FS');
      expect(wire(id, ['', '', '', '', '', 'AA']), '^RF^FDAA^FS');
      expect(wire(id, ['W', 'H', '', '6', '', '12#H']), '^RFW,H,,6^FD12#H^FS');
      expect(wire(id, ['W', 'H', '', '', 'E', '#Q']), '^RFW,H,,,E^FD#Q^FS');
      expect(wire(id, ['W', 'H', '', '', '', '#S']), '^RFW,H^FD#S^FS');
      expect(
        wire(id, ['W', 'E', '', '', '', '1.#P.#E']),
        '^RFW,E^FD1.#P.#E^FS',
      );
      expect(wire(id, ['W', 'A', '', '2', '', '#H']), '^RFW,A,,2^FH_^FD#H^FS');
      expect(
        wire(id, ['W', 'A', '', '11', '', 'P_H', '_']),
        r'^RFW,A,,11^FH\^FDP_H^FS',
      );
      final syntax = KoiZplSyntax(formatPrefix: 0x2f, delimiter: 0x3b);
      expect(
        form('^RU').encodeWithZplSyntax(['10', '!'], syntax).bytes,
        ascii.encode('/RU10;!'),
      );
      expect(
        form(id)
            .encodeWithZplSyntax(['W', 'H', '', '6', '', '12!H', '!'], syntax)
            .bytes,
        ascii.encode('/RFW;H;;6/FD12!H/FS'),
      );
      for (final args in [
        ['W', 'H', '', '2', '', '12#H'],
        ['W', 'H', '', '', '', '1#H'],
        ['W', 'H', '', '', 'E', '00#F'],
        ['W', 'H', '', '', 'A', '00#F'],
        ['W', 'H', '', '8', '', '#S'],
        ['W', 'H', '', '', '', '#T'],
        ['W', 'E', '', '', '', '#H'],
        ['W', 'E', '', '', '', '18446744073709551616'],
        ['W', 'A', '', '', '', '^H', '^'],
      ]) {
        expect(() => wire(id, args), throwsFormatException, reason: '$args');
      }
    },
  );

  test(
    'ZPL device commands reject reserved low values and missing storage',
    () {
      void reject(String id, int field, String value, String message) {
        final command = form(id);
        final args = command.arguments
            .map((argument) => argument.example)
            .toList();
        args[field] = value;
        expect(
          () => command.encode(args),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains(message),
            ),
          ),
        );
      }

      reject('^JH', 8, '99', '100');
      reject('^JI', 0, 'START.BAS', '存储设备');
      reject('^KV', 0, '9', '10');
      reject('^KV', 4, '2', '3');
      reject('^B0', 6, 'BOX~1', '分隔符');
      expect(
        () => wire('^KC', ['2', '', 'PREFIX123456', 'ID']),
        throwsFormatException,
      );
    },
  );
}
