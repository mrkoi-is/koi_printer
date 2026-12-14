import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

KoiNativeCommand _tspl(String id) =>
    KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.tspl)
        .singleWhere((command) => command.id == id);

void main() {
  test('Manual Code 128 validates subsets before quoting TSPL bytes', () {
    // TSC pp. 56 and 61–62. B is the default and SHIFT changes one symbol.
    for (final sym in ['128M', 'EAN128M']) {
      final bytes = _tspl('BARCODE <bytes>');
      final fields = ['10', '20', sym, '64', '1', '90', '2', '2', ''];
      final header = 'BARCODE 10,20,"$sym",64,1,90,2,2,';
      expect(
        bytes.encode([...fields, '21 30 39 38 0d 61']),
        ascii.encode('$header"!098\\[R]a"\r\n'),
      );
      for (final invalid in [
        '0d', // CR in B
        '21 31 30 33 60', // A stops at 0x5f
        '21 30 39 38 0d 0d', // SHIFT already ended
        '21 31 30 35 31 32 33', // unmatched digit in C
        '21 31 30 35 21 30 39 36 31 32', // no FNC3 in C
      ]) {
        expect(() => bytes.encode([...fields, invalid]), throwsFormatException);
      }
      final dedicated = _tspl('BARCODE $sym');
      final basic = [...fields]..removeAt(2);
      for (final value in [
        'Sale!',
        '!104!096ABCD!101EFGH',
        '!105!10200!100z',
      ]) {
        expect(
          dedicated.encode([...basic, value]),
          ascii.encode('$header"$value"\r\n'),
        );
      }
      for (final value in ['!105!09612', '!103!098ab', '!104A!10501']) {
        expect(
          () => dedicated.encode([...basic, value]),
          throwsFormatException,
        );
        expect(
          () => _tspl('BARCODE').encode([...fields, value]),
          throwsFormatException,
        );
      }
    }
  });

  test('RSS UPCE keeps short data and checks the four 12-digit rules', () {
    // TSC pp. 107–110. A composite suffix is not part of the numeric data.
    const fields = ['10', '10', '0', '2', '2'];
    final upce = _tspl('RSS UPCE');
    for (final value in [
      '000|ABCDEFG',
      '1234567|ABCDEFG',
      '001220000456',
      '001230000045',
      '001234000005',
      '001234500009|ABCDEFG',
    ]) {
      expect(
        upce.encode([...fields, value]),
        ascii.encode('RSS 10,10,"UPCE",0,2,2,"$value"\r\n'),
      );
    }
    for (final value in ['123456789012|A', '001230000456', '001234500004']) {
      expect(() => upce.encode([...fields, value]), throwsFormatException);
      expect(
        () =>
            _tspl('RSS')
                .encode(['10', '10', 'UPCE', '0', '2', '2', '2', '1', value]),
        throwsFormatException,
      );
    }
  });

  test(
    'TSPL Data Matrix retains control escapes and rejects truncated ones',
    () {
      final command = _tspl('DMATRIX');
      const args = ['10', '20', '100', '100', '126', '0', '0', '0', '10', '10'];
      expect(
        command.encode([...args, '~@A']),
        ascii.encode('DMATRIX 10,20,100,100,c126,a0,10,10,"~@A"\r\n'),
      );
      for (final input in ['A~', '~Z~e']) {
        expect(() => command.encode([...args, input]), throwsFormatException);
      }
    },
  );

  test('TSPL Data Matrix fits X12 triplets and mixed ASCII at capacity', () {
    final command = _tspl('DMATRIX');
    const args = ['10', '20', '100', '100', '0', '0', '0', '1', '16', '48'];
    for (final length in [70, 71, 72]) {
      expect(command.encode([...args, '>' * length]), isNotEmpty);
    }
    for (final run in ['A', 'a']) {
      expect(command.encode([...args, run * 71]), isNotEmpty);
    }
    expect(() => command.encode([...args, '>' * 73]), throwsFormatException);
  });

  test('MaxiCode splits US ZIP+4 but keeps other postal fields quoted', () {
    final command = _tspl('MAXICODE <postal>');
    expect(
      ascii.decode(
        command.encode(['10', '20', '3', '30', '124', 'K1A0B1', 'A']),
      ),
      'MAXICODE 10,20,3,030,124,"K1A0B1","A"\r\n',
    );
  });

  test('text fields preserve font, alignment, and documented escapes', () {
    expect(
      _tspl('TEXT')
          .encode(['10', '20', 'ROMAN.TTF', '90', '4.5', '8', '3', 'A"B']),
      ascii.encode(
        r'TEXT 10,20,"ROMAN.TTF",90,4.5,8,3,"A\["]B"'
        '\r\n',
      ),
    );
    expect(
      _tspl('BLOCK').encode([
        '10',
        '20',
        '180',
        '200',
        '3',
        '270',
        '1',
        '2',
        '4',
        '2',
        '1',
        'A\nB',
      ]),
      ascii.encode(
        r'BLOCK 10,20,180,200,"3",270,1,2,4,2,1,"A\[L]B"'
        '\r\n',
      ),
    );
    final text = _tspl('TEXT');
    final textFields = text.arguments
        .map((argument) => argument.example)
        .toList();
    expect(() => text.encode(textFields..[2] = '3'), throwsFormatException);
    final block = _tspl('BLOCK');
    final blockFields = block.arguments
        .map((argument) => argument.example)
        .toList();
    expect(
      () => block.encode(blockFields..[11] = '\n' * 1024),
      throwsFormatException,
    );
  });

  test(
    'BARCODE applies native ratio, numeric length, and check-digit forms',
    () {
      final barcode = _tspl('BARCODE 25C');
      final params = ['10', '20', '50', '3', '270', '2', '5', '2', '12345'];
      expect(
        barcode.encode(params),
        ascii.encode('BARCODE 10,20,"25C",50,3,270,2,5,2,"12345"\r\n'),
      );
      expect(() => barcode.encode(params..[8] = '1234'), throwsFormatException);
      expect(
        () => barcode.encode(
          params
            ..[8] = '12345'
            ..[6] = '3',
        ),
        throwsFormatException,
      );
    },
  );

  test('Data Matrix handles rectangles and literal bytes independently', () {
    final matrix = _tspl('DMATRIX <bytes>');
    final params = [
      '10',
      '20',
      '100',
      '100',
      '126',
      '4',
      '90',
      '1',
      '16',
      '48',
      '41 7E 00 FF',
    ];
    expect(
      matrix.encode(params),
      ascii.encode(
        'DMATRIX 10,20,100,100,c126,x4,r90,a1,16,48,"A~~~d000~d255"\r\n',
      ),
    );
    expect(() => matrix.encode(params..[9] = '12'), throwsFormatException);
    expect(
      () => _tspl('DMATRIX').encode(
        params
          ..[9] = '48'
          ..[10] = '~d256',
      ),
      throwsFormatException,
    );
  });

  test(
    'TSPL Data Matrix checks fixed ECC 200 square and rectangle capacity',
    () {
      final text = _tspl('DMATRIX');
      const square = [
        '10',
        '20',
        '100',
        '100',
        '126',
        '0',
        '0',
        '0',
        '10',
        '10',
      ];
      const rectangle = [
        '10',
        '20',
        '100',
        '100',
        '126',
        '0',
        '0',
        '1',
        '8',
        '18',
      ];
      expect(
        text.encode([...square, 'AB12']),
        ascii.encode('DMATRIX 10,20,100,100,c126,a0,10,10,"AB12"\r\n'),
      );
      expect(
        () => text.encode([...square, 'ABCD']),
        throwsFormatException,
      );
      expect(text.encode([...square, '1~112']), isNotEmpty);
      expect(() => text.encode([...square, '1~1123']), throwsFormatException);
      expect(text.encode([...rectangle, 'abcdef']), isNotEmpty);
      expect(
        () => text.encode([...rectangle, 'abcdefg']),
        throwsFormatException,
      );
      final raw = _tspl('DMATRIX <bytes>');
      expect(raw.encode([...rectangle, 'FF FF FF']), isNotEmpty);
      expect(
        () => raw.encode([...rectangle, 'FF FF FF FF']),
        throwsFormatException,
      );
    },
  );

  test(
    'Aztec and QR length counts include control bytes and segment headers',
    () {
      expect(
        _tspl(
          'AZTEC <bytes>',
        ).encode(['10', '20', '270', '4', '1', '1', '0', '1', '1', '1B 30 FF']),
        [
          ...ascii.encode('AZTEC 10,20,270,4,1,1,0,1,1,3,'),
          0x1b,
          0x30,
          0xff,
          13,
          10,
        ],
      );
      expect(
        () => _tspl('AZTEC')
            .encode(['10', '20', '0', '4', '300', '0', '0', '1', '0', '256']),
        throwsFormatException,
      );
      final qr = _tspl('QRCODE <manual>');
      final options = ['10', '20', 'H', '5', '90', '5', '2', '5', '100'];
      expect(
        qr.encode([...options, 'A ABC\nB 00 21 0A\nN 123']),
        [
          ...ascii.encode('QRCODE 10,20,H,5,M,90,J5,M2,S5,X100,L18,AABC!B0003'),
          0,
          0x21,
          10,
          ...ascii.encode('!N123\r\n'),
        ],
      );
      expect(() => qr.encode([...options, 'K 7F 40']), throwsFormatException);
      expect(
        _tspl('RMQR').encode(['250', '50', 'H', '6', '32', '90', '123456789']),
        ascii.encode('RMQR 250,50,H,6,32,90,"123456789"\r\n'),
      );
    },
  );

  test(
    'PDF417 checks rotated area, truncation, ECC, and counted binary data',
    () {
      final pdf = _tspl('PDF417 <bytes>');
      final params = [
        '50',
        '60',
        '40',
        '400',
        '90',
        '1',
        '2',
        '1',
        '50',
        '300',
        '50',
        '2',
        '6',
        '60',
        '4',
        '1',
        '41 0A 00 FF',
      ];
      expect(pdf.encode(params), [
        ...ascii.encode(
          'PDF417 50,60,40,400,90,P1,E2,M1,U50,300,50,W2,H6,R60,C4,T1,L4,',
        ),
        0x41,
        10,
        0,
        0xff,
        13,
        10,
      ]);
      expect(() => pdf.encode(params..[4] = '0'), throwsFormatException);
      expect(
        () => pdf.encode(
          params
            ..[4] = '90'
            ..[6] = '8',
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'composite barcode variants render documented options and leading zeros',
    () {
      expect(
        _tspl('TLC39').encode([
          '310',
          '50',
          '90',
          '80',
          '3',
          '6',
          '3',
          '4',
          '123',
          'SN00000001,00601,01501',
        ]),
        ascii.encode(
          'TLC39 310,50,90,80,3,6,3,4,"000123,SN00000001,00601,01501"\r\n',
        ),
      );
      expect(
        _tspl('CODABLOCK').encode(['10', '50', '180', '16', '1', 'SAMPLE']),
        ascii.encode('CODABLOCK 10,50,180,16,1,"SAMPLE"\r\n'),
      );
      expect(
        _tspl(
          'MAXICODE <postal>',
        ).encode(['110', '100', '2', '3', '840', '06810-7317', 'USA MAXICODE']),
        ascii.encode(
          'MAXICODE 110,100,2,003,840,06810,7317,"USA MAXICODE"\r\n',
        ),
      );
      expect(
        _tspl('MPDF417').encode(['10', '50', '270', '1', '10', '4', 'SAMPLE']),
        ascii.encode('MPDF417 10,50,270,W1,H10,C4,"SAMPLE"\r\n'),
      );
      expect(
        _tspl(
          'RSS UCC128CCC',
        ).encode(['300', '300', '270', '2', '2', '25', '1234567890|ABCDEFG']),
        ascii.encode(
          'RSS 300,300,"UCC128CCC",270,2,2,25,"1234567890|ABCDEFG"\r\n',
        ),
      );
      expect(
        () => _tspl('RSS RSSEXP')
            .encode(['300', '300', '90', '2', '2', '21', '1234567890|ABCDEFG']),
        throwsFormatException,
      );
    },
  );
}
