import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

KoiNativeCommand _cpcl(String id) => KoiNativeCommandCatalog.forProtocol(
  KoiCommandProtocol.cpcl,
).singleWhere((form) => form.id == id);

void main() {
  test('ECC 200 distinguishes malformed escape operands from capacity', () {
    final command = _cpcl('B DATAMATRIX');
    const args = ['0', '0', '6', '200', '10', '10', '6', '5F'];
    for (final (data, message) in [
      ('_d12', '缺少完整'),
      ('_d12X', 'ASCII 数字'),
      ('A_3', '数据开头'),
      ('_3ABC', '矩阵的容量'),
    ]) {
      expect(
        () => command.encode([...args, data]),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains(message),
          ),
        ),
      );
    }
    expect(
      command.encode([...args, '_3AB']),
      ascii.encode(
        'B DATAMATRIX 0 0 H 6 S 200 C 10 R 10 G _\r\n_3AB\r\nENDDATAMATRIX\r\n',
      ),
    );
  });

  test('legacy Data Matrix validates numeric, text, and ASCII capacities', () {
    final command = _cpcl('B DATAMATRIX');
    const base = ['0', '0', '6', '50', '9', '9'];
    for (final (mode, data, length) in [
      ('1', '1', 27),
      ('2', 'A', 20),
      ('4', 'A', 16),
      ('5', 'a', 11),
    ]) {
      final valid = command.encode([...base, mode, '', data * length]);
      expect(
        ascii.decode(valid),
        contains('\r\n${data * length}\r\nENDDATAMATRIX'),
      );
      expect(
        () => command.encode([...base, mode, '', data * (length + 1)]),
        throwsFormatException,
      );
    }
    for (final dimension in ['8', '10', '50']) {
      expect(
        () => command.encode([
          '0',
          '0',
          '6',
          '50',
          dimension,
          dimension,
          '1',
          '',
          '1',
        ]),
        throwsFormatException,
      );
    }
  });

  test(
    'Aztec checks compact and full layer limits, identifiers and ESC flags',
    () {
      final command = _cpcl('B AZTEC <bytes>');
      List<String> args(
        String correction,
        String data, {
        String flags = '0',
        String id = '',
      }) => ['0', '0', '6', correction, flags, '0', '0', id, data];
      for (final correction in ['101', '201']) {
        expect(command.encode(args(correction, '41')), [
          ...ascii.encode('B AZTEC 0 0 XD 6 EC $correction F 0 ME 0\r\n'),
          0x41,
          ...ascii.encode('\r\nENDAZTEC\r\n'),
        ]);
      }
      for (final (input, message) in [
        (args('100', '41'), '层数编号无效'),
        (args('101', '41 ' * 42), '最大容量'),
        (args('101', '41', id: 'A B'), '不能包含空格'),
        (args('101', '41 1B', flags: '1'), '缺少标志编号'),
      ]) {
        expect(
          () => command.encode(input),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains(message),
            ),
          ),
        );
      }
    },
  );

  test(
    'QR manual mode validates segment count, kind, and model-specific limits',
    () {
      final command = _cpcl('B QR MANUAL');
      List<String> args(String model, String data) => [
        '0',
        '0',
        model,
        '6',
        'L',
        '',
        '1',
        '1',
        '00',
        data,
      ];
      for (final (model, data, message) in [
        ('2', List.filled(202, 'N 1').join('\n'), '200 次'),
        ('1', 'N ${'1' * 2000}', '型号 1'),
        ('2', 'X data', 'N、A、B 或 K'),
        ('2', 'K 814081', 'Shift-JIS'),
      ]) {
        expect(
          () => command.encode(args(model, data)),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains(message),
            ),
          ),
        );
      }
      expect(
        ascii.decode(command.encode(args('1', 'N 12\nA AB'))),
        contains('LM,N12,AAB'),
      );
    },
  );

  test('DataBar and MaxiCode diagnose combined size and field boundaries', () {
    final rss = _cpcl('B RSS');
    expect(
      () => rss.encode(['0', '0', '2', '0', '2', '4', '6', 'ABC', 'A' * 8188]),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('8191'),
        ),
      ),
    );
    final maxi = _cpcl('B MAXICODE');
    for (final (fields, message) in [
      ('UNKNOWN 1', '未知'),
      ('CC 65536', '65535'),
      ('POST 12ABC', '须为数字'),
      ('LPMS 12', '指定的字节数'),
    ]) {
      expect(
        () => maxi.encode(['0', '0', fields]),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains(message),
          ),
        ),
      );
    }
  });

  test(
    'PDF417 automatic mode fits mixed segments within the selected matrix',
    () {
      for (final (payload, rows) in const [
        ('12345678901234567890123\xff', '6'),
        ('ABCDEFGHIJKLMNOP\xffQRSTUVWXYZABCDEF', '8'),
        ('ABCD\nEFGH', '4'),
      ]) {
        final hex = latin1
            .encode(payload)
            .map((b) => b.toRadixString(16).padLeft(2, '0'))
            .join();
        final form = _cpcl('BARCODE PDF-417');
        final values = ['10', '10', '2', '6', '3', rows, '1', 'B0', hex];
        expect(
          form.encode(values),
          latin1.encode(
            'BARCODE PDF-417 10 10 XD 2 YD 6 C 3 R $rows S 1 B0\r\n'
            '$payload\r\nENDPDF\r\n',
          ),
        );
        expect(
          () => form.encode([...values]..[7] = 'B1'),
          throwsFormatException,
        );
      }
    },
  );

  test('ECC 200 selects control escapes when d is the escape character', () {
    final command = _cpcl('B DATAMATRIX <bytes>');
    final result = command.encode([
      '60',
      '20',
      '6',
      '200',
      '32',
      '32',
      '6',
      '64',
      '00 0A 0D 1F 64 41 FF',
    ]);
    expect(
      result,
      latin1.encode(
        'B DATAMATRIX 60 20 H 6 S 200 C 32 R 32 G d\r\n'
        'd@dJdMd_ddA\xFF\r\nENDDATAMATRIX\r\n',
      ),
    );
  });

  test('Aztec flags and Rune use the dedicated ENDAZTEC terminator', () {
    final code = _cpcl('VB AZTEC <bytes>');
    const flags = ['25', '180', '6', '65', '1', '0', '2', 'ORDER'];
    expect(code.encode([...flags, '1B 30 1B 32 32 36 1B 1B 41']), [
      ...ascii.encode('VB AZTEC 25 180 XD 6 EC 65 F 1 ME 0 M 2 ID ORDER\r\n'),
      27,
      48,
      27,
      50,
      50,
      54,
      27,
      27,
      65,
      ...ascii.encode('\r\nENDAZTEC\r\n'),
    ]);
    expect(() => code.encode([...flags, '1B 33 31 32']), throwsFormatException);
    const rune = ['0', '0', '5', '300', '0', '0', '0', ''];
    expect(
      _cpcl('BARCODE AZTEC').encode([...rune, '255']),
      ascii.encode(
        'BARCODE AZTEC 0 0 XD 5 EC 300 F 0 ME 0\r\n255\r\nENDAZTEC\r\n',
      ),
    );
    expect(
      () => _cpcl('B AZTEC').encode([...rune, '256']),
      throwsFormatException,
    );
    expect(
      () => _cpcl('B AZTEC').encode([...flags, 'ABC\nENDAZTEC\nPRINT']),
      throwsFormatException,
    );
  });

  test(
    'Data Matrix validates square sizes, structured append and escape bytes',
    () {
      final command = _cpcl('VBARCODE DATAMATRIX');
      const settings = ['60', '20', '6', '200', '32', '32', '6', '7E'];
      expect(
        command.encode([...settings, '~2042001254GS1~~\n~J']),
        ascii.encode(
          'VBARCODE DATAMATRIX 60 20 H 6 S 200 C 32 R 32 G ~\r\n'
          '~2042001254GS1~~\r\n~J\r\nENDDATAMATRIX\r\n',
        ),
      );
      expect(
        _cpcl('B DATAMATRIX <bytes>').encode([...settings, '00 0A 0D 7E FF']),
        ascii.encode(
          'B DATAMATRIX 60 20 H 6 S 200 C 32 R 32 G ~\r\n'
          '~d000~d010~d013~d126~d255\r\nENDDATAMATRIX\r\n',
        ),
      );
      expect(
        _cpcl('B DATAMATRIX <bytes>').encode([
          '0',
          '0',
          '1',
          '200',
          '0',
          '0',
          '6',
          'A0',
          '41',
        ]),
        latin1.encode(
          'B DATAMATRIX 0 0 H 1 S 200 C 0 R 0 G \u00A0\r\n'
          '\u00A0d065\r\nENDDATAMATRIX\r\n',
        ),
      );
      for (final payload in [
        '~d256',
        '~2000001254',
        '~2042001254~7000026',
        'A~3',
        '~',
      ]) {
        expect(
          () => command.encode([...settings, payload]),
          throwsFormatException,
        );
      }
      expect(
        () => command.encode([
          '60',
          '20',
          '6',
          '200',
          '32',
          '36',
          '6',
          '5F',
          'ABC',
        ]),
        throwsFormatException,
      );
      expect(
        () => command.encode([
          '60',
          '20',
          '6',
          '200',
          '10',
          '10',
          '6',
          '5F',
          '1234567',
        ]),
        throwsFormatException,
      );
    },
  );

  test('ECC 200 checks fixed-symbol capacity after parsing wire escapes', () {
    final text = _cpcl('B DATAMATRIX');
    final raw = _cpcl('B DATAMATRIX <bytes>');
    List<String> settings(String size) => [
      '0',
      '0',
      '6',
      '200',
      size,
      size,
      '6',
      '5F',
    ];
    for (final (size, fits, overflows) in [
      ('10', 'ABC', 'ABCD'),
      ('10', '123456', '1234567'),
      ('10', 'AB12', 'AB123'),
      ('12', 'ABCDEF', 'ABCDEFG'),
      ('12', 'abcdef', 'abcdefg'),
      ('14', '*>*>*>*>*>', '*>*>*>*>*>*'),
      ('14', '^^^^^^^^^', '^^^^^^^^^^'),
      ('10', '1_112', '1_1123'),
      ('10', '_7000126A', '_7000127A'),
      ('12', '_7016382AB', '_7016383AB'),
      ('12', '_2015001001A', '_2015001001AB'),
    ]) {
      expect(text.encode([...settings(size), fits]), isNotEmpty, reason: fits);
      expect(
        () => text.encode([...settings(size), overflows]),
        throwsFormatException,
        reason: overflows,
      );
    }
    for (final (size, capacity) in [
      ('10', 1),
      ('12', 3),
      ('64', 278),
      ('96', 694),
    ]) {
      expect(raw.encode([...settings(size), 'FF ' * capacity]), isNotEmpty);
      expect(
        () => raw.encode([...settings(size), 'FF ' * (capacity + 1)]),
        throwsFormatException,
      );
    }
  });

  test('CPCL Data Matrix reproduces the manual with omitted options', () {
    final command = _cpcl('B DATAMATRIX');
    expect(
      command.encode([
        '60',
        '20',
        '',
        '200',
        '',
        '',
        '',
        '',
        'Basic Data Matrix',
      ]),
      ascii.encode(
        'B DATAMATRIX 60 20 S 200\r\nBasic Data Matrix\r\nENDDATAMATRIX\r\n',
      ),
    );
    expect(
      command.encode([
        '60',
        '300',
        '7',
        '200',
        '',
        '',
        '',
        '',
        '_2015001001Structured ',
      ]),
      ascii.encode(
        'B DATAMATRIX 60 300 H 7 S 200\r\n'
        '_2015001001Structured \r\nENDDATAMATRIX\r\n',
      ),
    );
    expect(
      command.encode(['0', '0', '', '', '', '49', '', '', 'ABC']),
      ascii.encode('B DATAMATRIX 0 0 R 49\r\nABC\r\nENDDATAMATRIX\r\n'),
    );
  });

  test(
    'legacy Data Matrix applies the selected format instead of ECC 200 escapes',
    () {
      const settings = ['0', '0', '2', '50', '49', '0', '3', '5F'];
      final command = _cpcl('B DATAMATRIX');
      expect(
        command.encode([...settings, 'A1, B2/3-']),
        ascii.encode(
          'B DATAMATRIX 0 0 H 2 S 50 C 49 R 0 F 3\r\nA1, B2/3-\r\nENDDATAMATRIX\r\n',
        ),
      );
      expect(() => command.encode([...settings, 'a1']), throwsFormatException);
      expect(
        () => _cpcl('B DATAMATRIX <bytes>').encode([...settings, '41 0D 0A']),
        throwsFormatException,
      );
    },
  );

  test(
    'DataBar retains the vendor composite delimiter and GS1 control bytes',
    () {
      final command = _cpcl('VBARCODE RSS');
      const expanded = ['40', '480', '2', '0', '2', '4', '6'];
      expect(
        command.encode([...expanded, 'ABCDEF12345678', '2D Barcode Data']),
        ascii.encode(
          'VBARCODE RSS 40 480 2 0 2 4 6 ABCDEF12345678|2D Barcode Data\r\n',
        ),
      );
      expect(
        _cpcl('B RSS <bytes>').encode([
          '40',
          '20',
          '2',
          '70',
          '2',
          '0',
          '11',
          '31 00 81 32',
          'FF 7C 41',
        ]),
        [
          ...ascii.encode('B RSS 40 20 2 70 2 0 11 1'),
          128,
          129,
          50,
          124,
          255,
          124,
          65,
          13,
          10,
        ],
      );
      expect(
        () => command.encode([
          '40',
          '480',
          '2',
          '0',
          '2',
          '3',
          '6',
          'ABC123',
          '2D',
        ]),
        throwsFormatException,
      );
      expect(
        () => command.encode([...expanded, 'ABC|123', '2D']),
        throwsFormatException,
      );
      expect(
        () => command.encode([...expanded, 'ABC123', 'A' * 673]),
        throwsFormatException,
      );
    },
  );

  test(
    'MaxiCode handles UPS settings, byte controls and the last field value',
    () {
      final command = _cpcl('BARCODE MAXICODE');
      expect(
        command.encode([
          '25',
          '25',
          'POST 000000000\nPOST 555555555\nMSG Test',
        ]),
        ascii.encode(
          'BARCODE MAXICODE 25 25\r\nPOST 555555555\r\n'
          'MSG Test\r\nENDMAXICODE\r\n',
        ),
      );
      const ups =
          'UPS5 1\nCC 840\n'
          r'HEAD 01\x1D96'
          '\nTN 1Z99999999';
      expect(
        command.encode([
          '50',
          '340',
          ups,
        ]),
        ascii.encode(
          'BARCODE MAXICODE 50 340\r\nUPS5 1\r\nCC 840\r\n'
          'HEAD 01\x1D96\r\nTN 1Z99999999\r\nENDMAXICODE\r\n',
        ),
      );
      for (final bad in [
        'UPS5 1\nMSG Test',
        'MSG Test\nENDMAXICODE\nPRINT',
        r'MSG A\x0D\x0APRINT',
      ]) {
        expect(() => command.encode(['0', '0', bad]), throwsFormatException);
      }
    },
  );
}
