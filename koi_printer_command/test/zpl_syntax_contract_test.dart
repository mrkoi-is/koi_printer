import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

KoiNativeCommand _zpl(String id) => KoiNativeCommandCatalog.forProtocol(
  KoiCommandProtocol.zpl,
).singleWhere((command) => command.id == id);

void main() {
  test('Zebra ^MU examples encode lengths in dots, millimeters and inches', () {
    for (final (unit, position, box, expected) in const [
      (
        'd',
        ['100', '100'],
        ['1024', '128', '128', '', ''],
        '^MUd^FO100,100^GB1024,128,128^FS',
      ),
      (
        'm',
        ['12.5', '12.5'],
        ['128', '16', '16', '', ''],
        '^MUm^FO12.5,12.5^GB128,16,16^FS',
      ),
      (
        'i',
        ['.493', '.493'],
        ['5.044', '.631', '.631', '', ''],
        '^MUi^FO.493,.493^GB5.044,.631,.631^FS',
      ),
    ]) {
      var syntax = const KoiZplSyntax.standard();
      final wire = <int>[];
      for (final (id, args) in [
        ('^MU', [unit]),
        ('^FO', position),
        ('^GB', box),
        ('^FS', <String>[]),
      ]) {
        final frame = _zpl(id).encodeWithZplSyntax(args, syntax);
        wire.addAll(frame.bytes);
        syntax = frame.syntax;
      }
      expect(ascii.decode(wire), expected);
    }
  });

  test('ZPL length grammar tracks ^MU across syntax changes and DPI forms', () {
    final syntax = _zpl('^MU <dpi>').encodeWithZplSyntax(
      ['I', '150', '300'],
      const KoiZplSyntax.standard(),
    ).syntax;
    expect(syntax.measurementUnit, KoiZplMeasurementUnit.inches);
    final changed = _zpl('^CD').encodeWithZplSyntax(['3B'], syntax).syntax;
    expect(
      _zpl('^FT <align>').encodeWithZplSyntax(['', '.5', '1'], changed).bytes,
      ascii.encode('^FT;.5;1'),
    );
    for (final value in [
      '213.334',
      '-.25',
      '1e2',
      '1.0\n',
      'NaN',
      'Infinity',
    ]) {
      expect(
        () => _zpl('^FO').encodeWithZplSyntax([value, '0'], changed),
        throwsFormatException,
        reason: value,
      );
    }
    expect(
      () => _zpl('^FO').encodeWithZplSyntax(
        ['.5', '0'],
        KoiZplSyntax(
          delimiter: 0x2e,
          measurementUnit: KoiZplMeasurementUnit.inches,
        ),
      ),
      throwsFormatException,
    );
    final reset = _zpl('^MU').encodeWithZplSyntax([''], changed);
    expect(ascii.decode(reset.bytes), '^MU');
    expect(reset.syntax.measurementUnit, KoiZplMeasurementUnit.dots);
    expect(
      () => _zpl('^FO').encodeWithZplSyntax(['.5', '0'], reset.syntax),
      throwsFormatException,
    );
    expect(_zpl('^FO').encode(['32000', '0']), ascii.encode('^FO32000,0'));
    expect(() => _zpl('^FO').encode(['32001', '0']), throwsFormatException);
  });

  test('ZPL graphic and positioning defaults remain omitted on the wire', () {
    for (final (id, args, expected) in const [
      ('^FO', ['', ''], '^FO'),
      ('^FO <align>', ['1', '', ''], '^FO1'),
      ('^FT <align>', ['', '', '1'], '^FT,,1'),
      ('^GB', ['0', '203', '20', '', ''], '^GB0,203,20'),
      ('^GB', ['203', '0', '20', '', ''], '^GB203,0,20'),
      ('^GB', ['300', '200', '10', '', '5'], '^GB300,200,10,,5'),
      ('^GB', ['', '', '20', '', ''], '^GB,,20'),
      ('^GB', ['', '', '', '', ''], '^GB'),
      ('^GS', ['', '', ''], '^GS'),
      ('^GS', ['', '20', ''], '^GS,20'),
      ('^GS', ['R', '', '18'], '^GSR,,18'),
    ]) {
      expect(_zpl(id).encode(args), ascii.encode(expected));
    }
    expect(
      () => _zpl('^GB').encode(['3', '8', '4', '', '']),
      throwsFormatException,
    );
    final metric = KoiZplSyntax(
      measurementUnit: KoiZplMeasurementUnit.millimeters,
    );
    expect(
      () =>
          _zpl('^GB')
              .encodeWithZplSyntax(['2.1', '1.2', '1.3', '', ''], metric),
      throwsFormatException,
    );
  });

  test('format, control and delimiter setters take effect in wire order', () {
    var syntax = const KoiZplSyntax.standard();
    final wire = <int>[];
    for (final (id, arguments) in <(String, List<String>)>[
      ('^XA', []),
      ('^CC', ['2F']),
      ('^CD', ['3B']),
      ('^FO', ['10', '20']),
      ('^CT', ['2B']),
      ('^XZ', []),
      ('~HS', []),
      ('~CD', ['2C']),
      ('~CC', ['5E']),
      ('~CT', ['7E']),
      ('^XA', []),
      ('^FO', ['30', '40']),
      ('^XZ', []),
    ]) {
      final frame = _zpl(id).encodeWithZplSyntax(arguments, syntax);
      syntax = frame.syntax;
      wire.addAll(frame.bytes);
    }
    expect(
      ascii.decode(wire),
      '^XA^CC//CD;/FO10;20/CT+/XZ+HS+CD,+CC^+CT~^XA^FO30,40^XZ',
    );
    expect(
      (syntax.formatPrefix, syntax.controlPrefix, syntax.delimiter),
      (0x5e, 0x7e, 0x2c),
    );
  });

  test('accepts one ASCII byte and uses the given starting syntax', () {
    expect(_zpl('~CC').encode(['01']), [0x7e, 0x43, 0x43, 0x01]);
    for (final invalid in ['', '80', '2f2f', '2g']) {
      expect(() => _zpl('^CC').encode([invalid]), throwsFormatException);
    }
    expect(() => KoiZplSyntax(delimiter: -1), throwsFormatException);
    final syntax = KoiZplSyntax(
      formatPrefix: 0x2f,
      controlPrefix: 0x2b,
      delimiter: 0x3b,
    );
    expect(
      _zpl('^HZ <object>')
          .encodeWithZplSyntax(['R:SAMPLE.GRF', 'N'], syntax)
          .bytes,
      ascii.encode('/HZO;R:SAMPLE.GRF;N'),
    );
    expect(
      _zpl('^CI <remap>').encodeWithZplSyntax(['13', '36,163'], syntax).bytes,
      ascii.encode('/CI13;36;163'),
    );
    expect(
      _zpl('^MI').encodeWithZplSyntax(['R', 'Use ^ and ~'], syntax).bytes,
      ascii.encode('/MIR;Use ^ and ~'),
    );
    expect(
      () => _zpl('^MI').encodeWithZplSyntax(['R', 'Use / and +'], syntax),
      throwsFormatException,
    );
  });

  test('prefix setters reject collisions with either other syntax byte', () {
    for (final (id, markers) in [
      ('CC', ['7E', '2C']),
      ('CT', ['5E', '2C']),
      ('CD', ['5E', '7E']),
    ]) {
      for (final prefix in ['^', '~']) {
        for (final marker in markers) {
          expect(
            () => _zpl('$prefix$id').encode([marker]),
            throwsFormatException,
          );
        }
      }
    }
    expect(() => KoiZplSyntax(delimiter: 0x5e), throwsFormatException);
    expect(() => KoiZplSyntax(delimiter: 0x7e), throwsFormatException);
  });

  test(
    'clock indicators apply the primary default before checking uniqueness',
    () {
      final clock = _zpl('^FC');
      expect(clock.encode(['%', '{', '#']), ascii.encode('^FC%,{,#'));
      expect(clock.encode(['', '', '#']), ascii.encode('^FC,,#'));
      expect(clock.encode(['%', '', '']), ascii.encode('^FC%'));
      for (final markers in [
        ['', '%', ''],
        ['', '', '%'],
        ['%', '#', '#'],
      ]) {
        expect(() => clock.encode(markers), throwsFormatException);
      }
    },
  );

  test(
    'field escapes honor the current indicators and preserve literal text',
    () {
      final syntax = KoiZplSyntax(
        formatPrefix: 0x5f,
        controlPrefix: 0x2b,
        delimiter: 0x3b,
      );
      expect(
        _zpl('^FD').encodeWithZplSyntax([r'^,~_+\'], syntax).bytes,
        ascii.encode(r'_FH\_FD^,~\5F\2B\5C'),
      );
      expect(
        _zpl('^HV')
            .encodeWithZplSyntax(['0', '8', 'EPC;', ']_+', 'L'], syntax)
            .bytes,
        ascii.encode(r'_FH\_HV0;8;EPC\3B;]\5F\2B;L'),
      );
      expect(
        _zpl('^FD <hex>').encodeWithZplSyntax(['00 5F 2B 3B 5C'], syntax).bytes,
        ascii.encode(r'_FH\_FD\00\5F\2B\3B\5C'),
      );
    },
  );

  test(
    'custom headers change without rewriting binary image and font data',
    () {
      final syntax = KoiZplSyntax(
        formatPrefix: 0x2f,
        controlPrefix: 0x2b,
        delimiter: 0x3b,
      );
      final binary = [0x5e, 0x7e, 0x2c, 0x2f, 0x2b, 0x3b];
      const data = '5E 7E 2C 2F 2B 3B';
      expect(
        _zpl('^GF <binary>').encodeWithZplSyntax(['1', data], syntax).bytes,
        [
          ...ascii.encode('/GFB;6;6;1;'),
          ...binary,
        ],
      );
      expect(
        _zpl('~DY <binary font>')
            .encodeWithZplSyntax(['E:FONT.TTF', 'T', data], syntax)
            .bytes,
        [...ascii.encode('+DYE:FONT.TTF;B;T;6;;'), ...binary],
      );
      expect(
        _zpl('~DG')
            .encodeWithZplSyntax(['R:TEST.GRF', '1', 'B64', 'AA 55'], syntax)
            .bytes,
        ascii.encode('+DGR:TEST.GRF;2;1;:B64:qlU=:CC7F'),
      );
    },
  );

  test('Zebra SGD and other protocols ignore ZPL syntax changes', () {
    final syntax = KoiZplSyntax(
      formatPrefix: 0x2f,
      controlPrefix: 0x21,
      delimiter: 0x3b,
    );
    final sgd = KoiNativeCommandCatalog.forZebraSgd(KoiCommandProtocol.zpl)
        .singleWhere(
          (command) => command.id == 'getvar device.languages',
        );
    final tspl = KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.tspl)
        .first;
    for (final command in [sgd, tspl]) {
      final args = [for (final argument in command.arguments) argument.example];
      final frame = command.encodeWithZplSyntax(args, syntax);
      expect(frame.bytes, command.encode(args));
      expect(frame.syntax, same(syntax));
    }
  });
}
