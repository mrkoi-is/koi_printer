import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

KoiNativeCommand _cpcl(String id) =>
    KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.cpcl)
        .singleWhere((command) => command.id == id);

void main() {
  test('SETFF excludes zero in all units but direct SGD still permits it', () {
    for (final form in ['SETFF', '! U1 SETFF']) {
      final command = _cpcl(form);
      for (final value in ['0', '0.0000']) {
        expect(() => command.encode(['120', value]), throwsFormatException);
      }
      for (final value in ['0.125', '4', '5', '50']) {
        expect(
          command.encode(['120', value]),
          ascii.encode('$form 120 $value\r\n'),
        );
      }
    }
    final sgd = KoiNativeCommandCatalog.forZebraSgd(KoiCommandProtocol.cpcl)
        .singleWhere((form) => form.id == 'setvar media.feed_skip');
    expect(
      sgd.encode(['0']),
      ascii.encode('! U1 setvar "media.feed_skip" "0"\r\n'),
    );
  });

  test('Zebra SGD retains its own framing with CPCL syntax in the SDK', () {
    final command = KoiNativeCommandCatalog.forZebraSgd(KoiCommandProtocol.cpcl)
        .singleWhere((command) => command.id == 'getvar device.languages');
    final syntax = KoiCpclSyntax(startKey: 0, lineMode: KoiCpclLineMode.cr);
    final result = command.encodeWithCpclSyntax([], syntax);
    expect(result.bytes, ascii.encode('! U1 getvar "device.languages"\r\n'));
    expect(result.syntax, same(syntax));
  });

  test(
    'changes the first byte of label, utility and stored-format sessions',
    () {
      final write = _cpcl('<ESC>}W1').encodeWithCpclSyntax(
        ['35'],
        const KoiCpclSyntax.standard(),
      );
      expect(write.bytes, [0x1b, 0x7d, 0x57, 0x31, 0x23]);
      expect(write.syntax.startKey, 0x23);
      for (final (id, arguments, expected) in const [
        ('!', ['0', '200', '200', '400', '1'], '# 0 200 200 400 1\r\n'),
        ('! U', <String>[], '# U\r\n'),
        ('! UTILITIES', <String>[], '# UTILITIES\r\n'),
        ('! DF', ['E:STORED.FMT'], '# DF E:STORED.FMT\r\n'),
        ('FILE <crc16>', ['E:STORED.FMT'], '# U1 FILE E:STORED.FMT CRC16\r\n'),
      ]) {
        final frame = _cpcl(id).encodeWithCpclSyntax(arguments, write.syntax);
        expect(ascii.decode(frame.bytes), expected);
        expect(frame.syntax, same(write.syntax));
      }
      expect(_cpcl('! U').encode([]), ascii.encode('! U\r\n'));
    },
  );

  test(
    'recognizes fractional label offsets and sends unit heights verbatim',
    () {
      final label = _cpcl('!');
      final syntax = KoiCpclSyntax(
        startKey: 0x23,
        lineMode: KoiCpclLineMode.cr,
      );
      for (final offset in ['.56', '+.56', '0.56', '+0.56']) {
        final values = [offset, '100', '200', '12.3456', '1'];
        expect(
          label.encode(values),
          ascii.encode('! 0.56 100 200 12.3456 1\r\n'),
        );
        expect(
          label.encodeWithCpclSyntax(values, syntax).bytes,
          ascii.encode('# 0.56 100 200 12.3456 1\n'),
        );
      }
      for (final offset in ['-0', '-0.1', '.12345', '65535.0001']) {
        expect(
          () => label.encode([offset, '100', '200', '12.3456', '1']),
          throwsFormatException,
        );
      }
      expect(
        () => label.encode(['0', '100', '200', '12.34567', '1']),
        throwsFormatException,
      );
    },
  );

  test(
    'utility and stored-format sessions use their documented line framing',
    () {
      final utility = [
        ..._cpcl('! UTILITIES').encode([]),
        ..._cpcl('CONTRAST').encode(['0']),
        ..._cpcl('BEEP').encode(['8']),
        ..._cpcl('END').encode([]),
      ];
      expect(
        utility,
        ascii.encode('! UTILITIES\r\nCONTRAST 0\r\nBEEP 8\r\nEND\r\n'),
      );
      final syntax = KoiCpclSyntax(
        startKey: 0x23,
        lineMode: KoiCpclLineMode.cr,
      );
      const values = ['TEST.FMT', '75 5\r\n7\n\n  Text\n'];
      for (final verb in ['UF', 'USE-FORMAT']) {
        final format = _cpcl('! $verb <fields>');
        expect(
          format.encode(values),
          ascii.encode('! $verb TEST.FMT\r\n75 5\r\n7\r\n\r\n  Text\r\n\r\n'),
        );
        expect(
          format.encodeWithCpclSyntax(values, syntax).bytes,
          ascii.encode('# $verb TEST.FMT\n75 5\n7\n\n  Text\n\n'),
        );
        expect(
          () => format.encode(['TEST.FMT', 'A\rB']),
          throwsFormatException,
        );
        expect(() => format.encode(['bad name', 'ABC']), throwsFormatException);
      }
    },
  );

  test('preserves macro and length-delimited payload bytes', () {
    final syntax = KoiCpclSyntax(startKey: 0xff);
    expect(
      _cpcl('! U1 SET').encodeWithCpclSyntax(['!<DATE', '!>B'], syntax).bytes,
      [0xff, ...ascii.encode(' U1 SET "!<DATE"="!>B"')],
    );
    final image = _cpcl('! CISDF');
    final args = ['E:DATA.DAT', '0', '21 0D 0A FF'];
    final standard = image.encode(args);
    final keyed = image.encodeWithCpclSyntax(args, syntax).bytes;
    expect(keyed.first, 0xff);
    expect(keyed.skip(1), standard.skip(1));
    expect(keyed.sublist(keyed.length - 4), [0x21, 0x0d, 0x0a, 0xff]);
    expect(
      _cpcl('LINE PRINT TEXT').encodeWithCpclSyntax(['! U'], syntax).bytes,
      ascii.encode('! U\r\n'),
    );
  });

  test('rejects sessions with key zero and still permits a key change', () {
    final syntax = KoiCpclSyntax.tryDecode([0])!;
    expect(syntax.startKey, 0);
    expect(KoiCpclSyntax.tryDecode([0, 0x0a]), isNull);
    expect(KoiCpclSyntax.tryDecode([256]), isNull);
    expect(() => KoiCpclSyntax(startKey: -1), throwsFormatException);
    expect(
      () => _cpcl('! U').encodeWithCpclSyntax([], syntax),
      throwsFormatException,
    );
    expect(
      _cpcl('<ESC>}R1').encodeWithCpclSyntax([], syntax).bytes,
      [0x1b, 0x7d, 0x52, 0x31],
    );
    expect(
      _cpcl('<ESC>}W1').encodeWithCpclSyntax(['33'], syntax).syntax.startKey,
      0x21,
    );
  });

  test('LT updates subsequent line framing and preserves opaque binary', () {
    final change = _cpcl('! U1 LT').encodeWithCpclSyntax(
      ['CR'],
      KoiCpclSyntax(startKey: 0x23),
    );
    final syntax = change.syntax;
    expect(change.bytes, ascii.encode('# U1 LT CR\r\n'));
    expect(syntax.lineMode, KoiCpclLineMode.cr);
    expect(
      _cpcl('! U').encodeWithCpclSyntax([], syntax).bytes,
      ascii.encode('# U\n'),
    );
    final graphic = _cpcl('CG').encodeWithCpclSyntax(
      ['2', '2', '10', '20', '21 0D 0A FF'],
      syntax,
    );
    expect(graphic.bytes, [
      ...ascii.encode('CG 2 2 10 20 '),
      33,
      13,
      10,
      255,
      10,
    ]);
    final qr = _cpcl('BARCODE QR').encodeWithCpclSyntax(
      ['10', '20', '2', '6', 'M', '', '1', '1', '00', 'SAMPLE'],
      syntax,
    );
    expect(
      ascii.decode(qr.bytes),
      'BARCODE QR 10 20 M 2 U 6\nMA,SAMPLE\r\nENDQR\r\n',
    );
    expect(
      _cpcl('LINE PRINT TEXT').encodeWithCpclSyntax(['READY'], syntax).bytes,
      ascii.encode('READY\r\n'),
    );
    final restore = _cpcl('LT').encodeWithCpclSyntax(['CR-LF'], syntax);
    expect(restore.bytes, ascii.encode('LT CR-LF\n'));
    expect(restore.syntax.lineMode, KoiCpclLineMode.crLf);
    expect(restore.syntax.startKey, 0x23);
  });

  test(
    'QR auto mode validates Shift-JIS and the selected correction limit',
    () {
      final qr = _cpcl('BARCODE QR BYTES');
      final options = ['10', '20', '2', '6', 'H', '', '1', '1', '00'];
      expect(
        qr.encode([...options, '81 40']),
        [
          ...ascii.encode('BARCODE QR 10 20 M 2 U 6\r\nHA,'),
          0x81,
          0x40,
          ...ascii.encode('\r\nENDQR\r\n'),
        ],
      );
      expect(() => qr.encode([...options, '8140' * 784]), returnsNormally);
      for (final bytes in ['8140' * 785, 'FF', '81', '81 7F']) {
        expect(() => qr.encode([...options, bytes]), throwsFormatException);
      }
      expect(
        () => _cpcl('BARCODE QR MANUAL').encode([...options, 'B FF 81 7F']),
        returnsNormally,
      );
    },
  );
}
