import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

KoiNativeCommand _cpcl(String id) => KoiNativeCommandCatalog.forProtocol(
  KoiCommandProtocol.cpcl,
).singleWhere((form) => form.id == id);

String _hex(List<int> data) =>
    data.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join(' ');

void main() {
  test('CISDF derives length and both checksums from the exact file data', () {
    final bytes = [0, 10, 13, 255];
    expect(
      _cpcl('! CISDFRCRC16').encode(['SAMPLE.DAT', '1', '1', _hex(bytes)]),
      [
        ...ascii.encode(
          '! CISDFRCRC16\r\nACB5\r\nSAMPLE.DAT\r\n00000004\r\nFEEA\r\n',
        ),
        ...bytes,
      ],
    );
    expect(
      _cpcl('! CISDF').encode(['SAMPLE.DAT', '0', _hex(bytes)]),
      [
        ...ascii.encode('! CISDF\r\nSAMPLE.DAT\r\n00000004\r\n0000\r\n'),
        ...bytes,
      ],
    );
    final zpl = KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.zpl)
        .singleWhere((command) => command.id == '! CISDFCRC16');
    expect(
      zpl.encode(['SAMPLE.DAT', '1', '0', _hex(ascii.encode('123456789'))]),
      ascii.encode(
        '! CISDFCRC16\r\nBEEF\r\nSAMPLE.DAT\r\n00000009\r\n0000\r\n123456789',
      ),
    );
  });

  test('CISDFCRC16 uses the documented filename rules for each entry', () {
    final zpl = KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.zpl)
        .singleWhere((command) => command.id == '! CISDFCRC16');
    final cpcl = _cpcl('! CISDFCRC16');
    for (final name in ['SAMPLE', 'E:FILE', 'Z:TEST.NRD', 'r:TEST.NRD']) {
      final args = [name, '0', '0', '61'];
      expect(() => zpl.encode(args), throwsFormatException, reason: name);
      expect(
        cpcl.encode(args),
        ascii.encode('! CISDFCRC16\r\n0000\r\n$name\r\n00000001\r\n0000\r\na'),
      );
    }
    for (final name in ['privkey.nrd', 'E:TEST.NRD', 'e:TEST.NRD']) {
      expect(
        zpl.encode([name, '0', '0', '61']),
        ascii.encode('! CISDFCRC16\r\n0000\r\n$name\r\n00000001\r\n0000\r\na'),
      );
    }
  });

  test(
    'CISDF accepts both CPCL checksum conventions without changing defaults',
    () {
      // Sum = 0x10001. The guide's formula wraps it at 16 bits, and the
      // worked example takes the two's complement of the wrapped value.
      final data = List.filled(258, 255)..last = 0x02;
      for (final name in ['! CISDF', '! CISDFCRC16', '! CISDFRCRC16']) {
        final form = _cpcl(name);
        final hasCrc = name != '! CISDF';
        final prefix = ['ITEM.DAT', if (hasCrc) '0'];
        final header =
            '$name\r\n${hasCrc ? '0000\r\n' : ''}ITEM.DAT\r\n00000102\r\n';
        expect(form.arguments[prefix.length].example, '1');
        for (final (mode, word) in [
          ('0', '0000'),
          ('1', 'FFFF'),
          ('2', '0001'),
        ]) {
          expect(form.encode([...prefix, mode, _hex(data)]), [
            ...ascii.encode('$header$word\r\n'),
            ...data,
          ]);
        }
        expect(
          () => form.encode([...prefix, '3', '00']),
          throwsFormatException,
        );
      }
    },
  );

  test('SET retains embedded newlines and omits the command terminator', () {
    expect(
      _cpcl('! U1 SET').encode(['A\n', 'TEXT 7 0 0 0 Quote: "']),
      ascii.encode('! U1 SET "A\r\n"="TEXT 7 0 0 0 Quote: \\""'),
    );
    expect(_cpcl('! U1 SET').encode(['', '']), ascii.encode('! U1 SET ""=""'));
    expect(
      _cpcl('SET <bytes>').encode(['1B', 'FF 22']),
      [...ascii.encode('SET "'), 27, ...ascii.encode('"="'), 255, 92, 34, 34],
    );
    expect(() => _cpcl('SET').encode(['', 'invalid']), throwsFormatException);
    expect(
      () => _cpcl('SET').encode(['A' * 4090, 'B' * 2]),
      throwsFormatException,
    );
  });

  test('low battery and magnetic reader commands expose device options', () {
    expect(
      _cpcl('! U1 OLB').encode(['1', 'The battery is low', '1', '24']),
      ascii.encode('! U1 OLB ALARM 24 ALERT "The battery is low"\r\n'),
    );
    expect(_cpcl('OLB NONE').encode([]), ascii.encode('OLB NONE\r\n'));
    final command = _cpcl('! U1 MCR');
    final args = [
      '80',
      '0',
      '1',
      '1',
      'QUERY',
      'SINGLE',
      '',
      'ERRORS',
      'TN',
      '!?',
      'Err:',
      'Data:',
      '',
      '',
    ];
    expect(
      command.encode(args),
      ascii.encode(
        '! U1 MCR 80 T2 T3 QUERY SINGLE ERRORS TN DEL !? '
        'EPREFIX Err: PREFIX Data:\r\n',
      ),
    );
    final missingTracks = [...args]
      ..[2] = '0'
      ..[3] = '0';
    expect(() => command.encode(missingTracks), throwsFormatException);
    expect(_cpcl('! U1 MCR-QUERY').expectsReply, isTrue);
    expect(command.expectsReplyFor(args), isFalse);
    expect(command.expectsReplyFor([...args]..[4] = ''), isTrue);
    expect(command.expectsReplyFor([]), isFalse);
    expect(_cpcl('GET-DATE').expectsReplyFor([]), isTrue);
    expect(_cpcl('TEXT').expectsReplyFor([]), isFalse);
    expect(() => command.encode([...args]..[9] = '!'), throwsFormatException);
    expect(
      () => _cpcl('! U1 OLB').encode(['1', 'A' * 99 + '\n', '0', '0']),
      throwsFormatException,
    );
    expect(KoiCpclStatusReply.tryDecodeSecondary([256]), isNull);
    expect(
      KoiCpclStatusReply.tryDecodeMagneticReaderLines(
        ascii.encode('T2:Sample\n'),
      ),
      isNull,
    );
    expect(
      KoiCpclStatusReply.tryDecodeMagneticReaderLines(
        ascii.encode('T2:Sample\r\nT3:Time-out\r\n'),
      ),
      [ascii.encode('T2:Sample'), ascii.encode('T3:Time-out')],
    );
    expect(
      KoiCpclStatusReply.tryDecodeMagneticReaderLines(
        ascii.encode('T2:Sample\r'),
      ),
      isNull,
    );
    expect(
      KoiCpclStatusReply.tryDecodeFirmwareVerification(ascii.encode('yes')),
      isTrue,
    );
    expect(
      KoiCpclStatusReply.tryDecodeFirmwareVerification(ascii.encode('no')),
      isFalse,
    );
    expect(
      KoiCpclStatusReply.tryDecodeFirmwareVerification(ascii.encode('ye')),
      isNull,
    );
  });

  test(
    'native parameters identify multiline and opaque fields for the editor',
    () {
      expect(_cpcl('! UF <fields>').arguments.last.isMultiline, isTrue);
      expect(_cpcl('PAPER-JAM <alert>').arguments.last.isMultiline, isTrue);
      expect(_cpcl('VCG').arguments.last.isMultiline, isTrue);
      expect(_cpcl('TEXT').arguments.last.isMultiline, isFalse);
    },
  );

  test('CONCAT enforces both segment count and total text length', () {
    final command = _cpcl('CONCAT');
    final segments = List.filled(40, '7 0 0 A').join('\n');
    expect(command.encode(['0', '0', segments]), isNotEmpty);
    expect(
      () => command.encode(['0', '0', '$segments\n7 0 0 B']),
      throwsFormatException,
    );
    final first = 'A' * 1012;
    final last = 'B' * 1012;
    expect(command.encode(['0', '0', '7 0 0 $first\n7 0 0 $last']), isNotEmpty);
    expect(
      () => command.encode(['0', '0', '7 0 0 $first\n7 0 0 ${last}B']),
      throwsFormatException,
    );
  });

  test('binary and ASCII bitmap commands validate and preserve row bytes', () {
    expect(_cpcl('VCG').encode(['2', '2', '10', '20', '00 0D 0A FF']), [
      ...ascii.encode('VCG 2 2 10 20 '),
      0,
      13,
      10,
      255,
      13,
      10,
    ]);
    expect(
      _cpcl('VEXPANDED-GRAPHICS')
          .encode(['2', '2', '10', '20', '00 ff\n1b 2a']),
      ascii.encode('VEXPANDED-GRAPHICS 2 2 10 20 00FF1B2A\r\n'),
    );
    expect(
      () => _cpcl('CG').encode(['2', '2', '10', '20', '00 FF']),
      throwsFormatException,
    );
  });

  test('PCX checks the binary header and complete image before framing', () {
    final header = List<int>.filled(128, 0)
      ..[0] = 10
      ..[1] = 5
      ..[2] = 1
      ..[3] = 1
      ..[8] = 7
      ..[65] = 1
      ..[66] = 2;
    final file = [...header, 0xc1, 0xff, 0];
    expect(_cpcl('PCXMAG').encode(['20', '15', '2', '3', _hex(file)]), [
      ...ascii.encode('PCXMAG 20 15 2 3 '),
      ...file,
      13,
      10,
    ]);
    for (final malformed in [
      [...header, 0xc1],
      [...header, 0xc3, 0xff],
      [...file, 0x41],
      [...file]..[65] = 2,
      [...file]..[8] = 16,
      [...file]..[4] = 9,
      [...file]..[6] = 9,
    ]) {
      expect(
        () => _cpcl('PCX270').encode(['0', '0', _hex(malformed)]),
        throwsFormatException,
      );
    }
  });

  test('encodes TrueType, font groups and scalable text with exact fields', () {
    expect(
      _cpcl('T270 <TrueType>')
          .encode(['FONT.TTF', '35', '45', '10', '20', 'ABC']),
      ascii.encode('T270 FONT.TTF 35 45 10 20 ABC\r\n'),
    );
    expect(
      _cpcl('! U1 FG').encode(['1', '7 0\n0 3']),
      ascii.encode('! U1 FG 1 7 0 0 3\r\n'),
    );
    expect(
      _cpcl('VT FG').encode(['1', '30', '40', 'ORDER']),
      ascii.encode('VT FG 1 30 40 ORDER\r\n'),
    );
    expect(
      _cpcl('ST <bytes>').encode(['A.CSF', '18', '18', '30', '40', 'D6 D0']),
      [
        ...ascii.encode('ST A.CSF 18 18 30 40 '),
        0xd6,
        0xd0,
        13,
        10,
      ],
    );
    expect(
      () =>
          _cpcl('T270 <TrueType>')
              .encode(['A.CSF', '35', '45', '10', '20', 'ABC']),
      throwsFormatException,
    );
  });

  test(
    'text blocks preserve multiline placement and reject early terminators',
    () {
      final multiline = _cpcl('ML <fitted>');
      const style = ['24', 'STF', 'A.TTF', '120', '24', '20', '35'];
      expect(
        multiline.encode([...style, 'LINE 1\nLINE 2']),
        ascii.encode(
          'ML 24 STF A.TTF 120 24 20 35\r\nLINE 1\r\n'
          'LINE 2\r\nENDMULTILINE\r\n',
        ),
      );
      final cr = KoiCpclSyntax(startKey: 0x21, lineMode: KoiCpclLineMode.cr);
      expect(
        multiline.encodeWithCpclSyntax([
          ...style,
          'LINE 1\r\nLINE 2',
        ], cr).bytes,
        ascii.encode(
          'ML 24 STF A.TTF 120 24 20 35\nLINE 1\nLINE 2\nENDMULTILINE\n',
        ),
      );
      for (final end in ['ENDML', 'ENDMULTILINE']) {
        expect(
          () => multiline.encode([...style, 'A\n$end\nPRINT']),
          throwsFormatException,
        );
        expect(
          () => multiline.encodeWithCpclSyntax([
            ...style,
            'A\r\n$end\r\nPRINT',
          ], cr),
          throwsFormatException,
        );
      }
      expect(
        _cpcl('VCONCAT').encode(['20', '30', '7 0 0 Sample\nFG 1 5 Next']),
        ascii.encode(
          'VCONCAT 20 30\r\n7 0 0 Sample\r\nFG 1 5 Next\r\nENDCONCAT\r\n',
        ),
      );
      expect(
        () => _cpcl('CONCAT').encode(['20', '30', '7 0 0 Sample\nPRINT']),
        throwsFormatException,
      );
      expect(
        _cpcl('COUNT').encode(['-12345678901234567890']),
        ascii.encode('COUNT -12345678901234567890\r\n'),
      );
    },
  );
}
