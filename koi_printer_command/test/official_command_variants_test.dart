import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

KoiNativeCommand _command(KoiCommandProtocol protocol, String id) =>
    KoiNativeCommandCatalog.forProtocol(protocol)
        .singleWhere((form) => form.id == id);

void main() {
  test('Epson DLE EOT and GS I include model-specific query operands', () {
    const protocol = KoiCommandProtocol.escPos;
    for (final (form, query, selector) in const [
      ('DLE EOT <n=7>', 7, '1'),
      ('DLE EOT <n=7>', 7, '2'),
      ('DLE EOT <n=18>', 18, '1'),
      ('DLE EOT <n=18>', 18, '2'),
    ]) {
      expect(_command(protocol, form).encode([selector]), [
        16,
        4,
        query,
        int.parse(selector),
      ]);
    }
    expect(
      () => _command(protocol, 'DLE EOT <n=18>').encode(['3']),
      throwsFormatException,
    );
    for (final id in [33, 35, 36, 96, 110, 111, 112]) {
      expect(_command(protocol, 'GS I').encode(['$id']), [29, 73, id]);
    }
  });

  test(
    'TSC Bluetooth examples and label counter forms encode as documented',
    () {
      const protocol = KoiCommandProtocol.tspl;
      for (final (id, args, wire) in const [
        ('BT PAIRMODE <unquoted>', ['LEGACY'], 'BT PAIRMODE LEGACY\r\n'),
        ('BT PAIRMODE', ['LEGACY'], 'BT PAIRMODE "LEGACY"\r\n'),
        ('BT MODE <wlan>', ['BT4.0'], 'BT MODE "BT4.0"\r\n'),
        ('WLAN MODULE SAVECFG', <String>[], 'WLAN MODULE SAVECFG\r\n'),
        ('@LABEL <quoted>', ['999999999'], '@LABEL="999999999"\r\n'),
        ('LABEL <read string>', [r'A$'], 'A\$=STR\$(LABEL)\r\n'),
      ]) {
        expect(
          _command(protocol, id).encode(args),
          ascii.encode(wire),
          reason: id,
        );
      }
      expect(
        () => _command(protocol, 'LABEL <read string>').encode(['A']),
        throwsFormatException,
      );
    },
  );

  test(
    'CPCL utility controls support single-command sessions and active syntax',
    () {
      const protocol = KoiCommandProtocol.cpcl;
      for (final (id, args, wire) in const [
        ('CONTRAST', ['2'], 'CONTRAST 2'),
        ('SETSP', ['20'], 'SETSP 20'),
        ('ON-FEED', ['FEED'], 'ON-FEED FEED'),
        ('PREFEED', ['50'], 'PREFEED 50'),
        ('PRESENT-AT', ['24', '2'], 'PRESENT-AT 24 2'),
        ('SET-TOF', ['-50'], 'SET-TOF -50'),
        ('TONE', ['-100'], 'TONE -100'),
        ('SPEED', ['5'], 'SPEED 5'),
      ]) {
        final form = _command(protocol, '! U1 $id');
        expect(form.deviceOperation, isTrue);
        expect(form.encode(args), ascii.encode('! U1 $wire\r\n'), reason: id);
        final syntax = KoiCpclSyntax(
          startKey: 0x40,
          lineMode: KoiCpclLineMode.lf,
        );
        final frame = form.encodeWithCpclSyntax(args, syntax);
        expect(frame.bytes, ascii.encode('@ U1 $wire\n'), reason: id);
        expect(frame.syntax, same(syntax));
      }
      expect(
        () => _command(protocol, '! U1 SPEED').encode(['6']),
        throwsFormatException,
      );
    },
  );

  test('Zebra ^BX emits an editable ECC 200 escape character', () {
    final form = _command(KoiCommandProtocol.zpl, '^BX');
    const fields = ['N', '3', '200', '0', '0', '6'];
    expect(
      form.encode([...fields, '~', '1']),
      ascii.encode('^BXN,3,200,0,0,6,~,1'),
    );
    expect(
      form.encode([...fields, '!', '1']),
      ascii.encode('^BXN,3,200,0,0,6,!,1'),
    );
    expect(() => form.encode([...fields, ',', '1']), throwsFormatException);
    // P1134473-11EN p. 146 explicitly leaves the ECC 200 escape blank.
    expect(
      form.encode([...fields, '', '1']),
      ascii.encode('^BXN,3,200,0,0,6,,1'),
    );
    expect(() => form.encode([...fields, '^', '1']), throwsFormatException);
    final syntax = KoiZplSyntax(formatPrefix: 0x2f, delimiter: 0x3b);
    expect(
      form.encodeWithZplSyntax([...fields, ',', '1'], syntax).bytes,
      ascii.encode('/BXN;3;200;0;0;6;,;1'),
    );
    expect(
      () => form.encodeWithZplSyntax([...fields, ';', '1'], syntax),
      throwsFormatException,
    );
  });

  test('Zebra ^BX preserves omitted fields and documented dimensions', () {
    final form = _command(KoiCommandProtocol.zpl, '^BX');
    expect(form.encode(List.filled(8, '')), ascii.encode('^BX'));
    expect(
      form.encode(['', '', '', '9', '49', '', '', '']),
      ascii.encode('^BX,,,9,49'),
    );
    expect(
      form.encode(['', '', '200', '144', '144', '', '_', '']),
      ascii.encode('^BX,,200,144,144,,_'),
    );
    expect(
      form.encode(['', '0', '200', '', '12', '', '_', '2']),
      ascii.encode('^BX,0,200,,12,,_,2'),
    );
    expect(
      form.encodeWithZplSyntax(
        ['', '0', '200', '32', '8', '', '~', '2'],
        KoiZplSyntax(formatPrefix: 0x2f, delimiter: 0x3b),
      ).bytes,
      ascii.encode('/BX;0;200;32;8;;~;2'),
    );
    for (final invalid in [
      ['', '', '', '10', '', '', '', ''],
      ['', '', '', '', '', '', '', '2'],
      ['', '', '200', '8', '32', '', '_', '2'],
      ['', '', '200', '10', '12', '', '_', ''],
    ]) {
      expect(() => form.encode(invalid), throwsFormatException);
    }
  });

  test('Epson Data Matrix 666 encodes all documented symbol dimensions', () {
    final form = _command(KoiCommandProtocol.escPos, 'GS ( k <fn=666>');
    const fixedHeader = [0x1d, 0x28, 0x6b, 0x05, 0, 54, 66];
    const squares = [
      0,
      10,
      12,
      14,
      16,
      18,
      20,
      22,
      24,
      26,
      32,
      36,
      40,
      44,
      48,
      52,
      64,
      72,
      80,
      88,
      96,
      104,
      120,
      132,
      144,
    ];
    const rectangles = [
      (8, 0),
      (8, 18),
      (8, 32),
      (12, 0),
      (12, 26),
      (12, 36),
      (16, 0),
      (16, 36),
      (16, 48),
    ];
    for (final (mode, columns, rows) in [
      for (final mode in [0, 48])
        for (final size in squares) (mode, size, size),
      for (final mode in [1, 49])
        for (final (columns, rows) in rectangles) (mode, columns, rows),
    ]) {
      expect(form.encode(['$mode', '$columns', '$rows']), [
        ...fixedHeader,
        mode,
        columns,
        rows,
      ]);
    }
    for (final values in [
      ['0', '10', '0'],
      ['48', '30', '30'],
      ['1', '0', '0'],
      ['49', '36', '12'],
    ]) {
      expect(() => form.encode(values), throwsFormatException);
    }
  });

  test('Zebra CPCL display and diagnostic options emit documented bytes', () {
    const protocol = KoiCommandProtocol.cpcl;
    const message = 'This is a line of text.';
    for (final id in ['DISPLAY TEXT', 'DISPLAY T']) {
      expect(
        _command(protocol, id).encode([message]),
        ascii.encode('! U1 $id $message\r\n'),
      );
    }
    expect(
      _command(protocol, 'DUMP <session>').encode([]),
      ascii.encode('DUMP\r\n'),
    );
    expect(
      _command(protocol, 'DUMP-IMAGE <first row>').encode(['BYTES', '25']),
      ascii.encode('DUMP-IMAGE BYTES 25\r\n'),
    );
    expect(
      _command(
        protocol,
        '! U1 PAPER-JAM <alert>',
      ).encode(['INDEX', 'ALERT', 'Paper jam\r\nOpen the "cover".']),
      ascii.encode(
        '! U1 PAPER-JAM INDEX ALERT "Paper jam\r\nOpen the \\"cover\\"."\r\n',
      ),
    );
  });
}
