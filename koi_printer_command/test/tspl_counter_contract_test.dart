import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

KoiNativeCommand _form(String id) => KoiNativeCommandCatalog.forProtocol(
  KoiCommandProtocol.tspl,
).singleWhere((form) => form.id == id);

List<int> _text(
  String data, {
  String id = 'TEXT <expression>',
  String align = '',
}) => _form(id).encode(['10', '10', '3', '0', '1', '1', align, data]);

const _field = KoiPositionedTextElement(
  x: 10,
  y: 10,
  text: '@1',
  font: '3',
  tsplDeviceExpression: true,
);

KoiLabelDocument _label(KoiPositionedTextElement field) => KoiLabelDocument(
  elements: [
    const KoiLabelSetupElement(widthMm: 50, heightMm: 25),
    field,
    const KoiLabelPrintElement(),
  ],
);

void main() {
  // TSC TSPL/TSPL2 guide, PRINT, p. 31. Expected bytes do not use the encoder.
  test('TSPL TEXT emits counter operands only when explicitly requested', () {
    expect(_text('@1'), ascii.encode('TEXT 10,10,"3",0,1,1,@1\r\n'));
    for (final (id, input) in [('TEXT', '@1'), ('TEXT <bytes>', '4031')]) {
      expect(
        _text(input, id: id),
        ascii.encode('TEXT 10,10,"3",0,1,1,"@1"\r\n'),
      );
    }
    final result = const KoiTsplRenderer().render(_label(_field))
      ..throwIfInvalid();
    expect(
      result.chunks,
      contains(equals(ascii.encode('TEXT 10,10,"3",0,1,1,@1\r\n'))),
    );
  });

  // TSC guide, SET COUNTER, pp. 269–270.
  test('all 61 counter indices, bounds, assignment and increment', () {
    for (var i = 0; i <= 60; i++) {
      expect(_text('@$i'), ascii.encode('TEXT 10,10,"3",0,1,1,@$i\r\n'));
      expect(
        _form('@n=').encode(['$i', '0001']),
        ascii.encode('@$i="0001"\r\n'),
      );
      for (final step in ['-999999999', '0', '1', '999999999']) {
        expect(
          _form('SET COUNTER').encode(['$i', step]),
          ascii.encode('SET COUNTER @$i $step\r\n'),
        );
      }
    }
    for (final args in [
      ['-1', '0'],
      ['61', '0'],
      ['0', '-1000000000'],
      ['0', '1000000000'],
    ]) {
      expect(() => _form('SET COUNTER').encode(args), throwsFormatException);
    }
    expect(
      _form('@n=').encode(['60', 'a' * 101]),
      ascii.encode('@60="${'a' * 101}"\r\n'),
    );
    expect(() => _form('@n=').encode(['60', 'a' * 102]), throwsFormatException);
  });

  // TSC programming guide pp. 334–335 and 356–358.
  test('printed count and device identity are read-only TEXT operands', () {
    for (final variable in ['@LABEL', r'_MODEL$', r'_SERIAL$', r'_VERSION$']) {
      final expected = ascii.encode('TEXT 10,10,"3",0,1,1,$variable\r\n');
      expect(_text(variable), expected);
      final result = const KoiTsplRenderer().render(
        _label(_field.copyWith(text: variable)),
      )..throwIfInvalid();
      expect(result.chunks, contains(equals(expected)));
    }
    final labels = KoiTsplDeviceExpression.parse('@LABEL');
    for (final value in ['0', '999999999']) {
      expect(labels.simulate({'@LABEL': value}), value);
    }
    for (final value in ['-1', '1000000000', '0.5', 'A']) {
      expect(labels.simulate({'@LABEL': value}), isNull);
    }
    const identity = r'"Model: " + _MODEL$ + " " + _SERIAL$ + " " + _VERSION$';
    final parsed = KoiTsplDeviceExpression.parse(identity);
    expect(
      parsed.simulate({
        r'_MODEL$': 'Demo',
        r'_SERIAL$': '012',
        r'_VERSION$': '6.91 EZ',
      }),
      'Model: Demo 012 6.91 EZ',
    );
    expect(
      KoiTsplDeviceExpression.simulationError(r'_MODEL$', '\n'),
      isNotNull,
    );
    expect(KoiTsplDeviceExpression.simulationError('@61', '0'), isNotNull);
  });

  test('embedded quote escape belongs strictly inside a string operand', () {
    const source = r'"a\["]b" + @1';
    final bytes = ascii.encode('TEXT 10,10,"3",0,1,1,$source\r\n');
    expect(_text(source), bytes);
    final result = const KoiTsplRenderer().render(
      _label(_field.copyWith(text: source)),
    )..throwIfInvalid();
    expect(result.chunks, contains(equals(bytes)));
    final parsed = KoiTsplDeviceExpression.parse(source);
    expect(parsed.simulate({'@1': '0007'}), 'a"b0007');
    expect(_text('@1+"${'A' * 8186}"'), isNotEmpty);
  });

  // TSC programming guide pp. 349–355, read and literal examples.
  test('each TSPL2 RTC field retains width and documented range', () {
    for (final (field, low, high, invalid) in [
      ('@YEAR', '00', '99', ['5', '100', '-1']),
      ('@MONTH', '01', '12', ['00', '13', '1']),
      ('@DATE', '01', '31', ['00', '32', '1']),
      ('@DAY', '1', '7', ['0', '8', '01']),
      ('@HOUR', '00', '23', ['-1', '24', '0']),
      ('@MINUTE', '00', '59', ['-1', '60', '0']),
      ('@SECOND', '00', '59', ['-1', '60', '0']),
    ]) {
      final bytes = ascii.encode('TEXT 10,10,"3",0,1,1,$field\r\n');
      expect(_text(field), bytes);
      expect(
        _text(field, id: 'TEXT'),
        ascii.encode('TEXT 10,10,"3",0,1,1,"$field"\r\n'),
      );
      final rendered = const KoiTsplRenderer().render(
        _label(_field.copyWith(text: field)),
      )..throwIfInvalid();
      expect(rendered.chunks, contains(equals(bytes)));
      final read = KoiTsplDeviceExpression.parse(field);
      expect(read.references, [field]);
      for (final sample in [low, high]) {
        expect(read.simulate({field: sample}), sample);
      }
      for (final sample in [...invalid, 'A', 'xx', '', ' 1']) {
        expect(read.simulate({field: sample}), isNull);
      }
    }
    final mixed = KoiTsplDeviceExpression.parse(
      '@YEAR+"-"+@MONTH+"-"+@DATE+" #"+@1',
    );
    expect(
      mixed.simulate({
        '@YEAR': '26',
        '@MONTH': '12',
        '@DATE': '13',
        '@1': '0007',
      }),
      '26-12-13 #0007',
    );
    final counter = KoiTsplDeviceExpression.parse('@1');
    expect(counter.simulate({'@1': 'A' * 101}), 'A' * 101);
    expect(counter.simulate({'@1': 'A' * 102}), isNull);
  });

  test('quoted literals, repeated registers, spacing and alignment', () {
    const expression = '@0+ " " +@1+ " " +@2';
    expect(
      _text(expression, align: '3'),
      ascii.encode('TEXT 10,10,"3",0,1,1,3,@0+ " " +@1+ " " +@2\r\n'),
    );
    final parsed = KoiTsplDeviceExpression.parse(
      '"@0+" + @1 + "-" + @1 + @60',
    );
    expect(parsed.references, ['@1', '@60']);
    expect(parsed.simulate({'@1': '0007'}), isNull);
    expect(parsed.simulate({'@1': '0007', '@60': 'AB'}), '@0+0007-0007AB');
    for (final align in ['0', '1', '2', '3']) {
      expect(
        _text('@1', align: align),
        ascii.encode('TEXT 10,10,"3",0,1,1,$align,@1\r\n'),
      );
    }
  });

  test(
    'counter syntax cannot add statements, transforms or arbitrary BASIC',
    () {
      for (final invalid in [
        '',
        '@',
        '@61',
        '@YEAR1',
        '_MODEL',
        r'_OTHER$',
        r'_VERSION$=1',
        r'_SERIAL$+',
        r'@1+\["]',
        r'@1+"\[""',
        r'@1+"\[L]"',
        r'@1+"\"',
        '@NOW',
        '@month',
        '@DAY="1"',
        '@YEAR+@DATE+',
        '@-1',
        '@00',
        '@01',
        '@1+',
        '@1 @2',
        '+@1',
        '@1++@2',
        '"@1"',
        '@1+"broken',
        '@1+"bad\n"',
        r'@1+NOW$()',
        '@1,1',
        '@1:PRINT 9',
        '@1\r\nPRINT 9',
        '@1\x00',
        r' @1 +"\[R]"',
        '@1+"é"',
        '@1${' ' * 8190}',
      ]) {
        expect(() => _text(invalid), throwsFormatException, reason: invalid);
        final result = const KoiTsplRenderer().render(
          _label(_field.copyWith(text: invalid)),
        );
        expect(result.chunks, isEmpty, reason: invalid);
        expect(
          result.diagnostics.any(
            (d) =>
                d.code == 'invalidDeviceExpression' &&
                d.path == 'elements[1]' &&
                d.property == 'text',
          ),
          isTrue,
          reason: invalid,
        );
      }
      expect(_field.mapText((_) => '@60'), same(_field));
      expect(
        (_field.translated(
          10,
          20,
        ) as KoiPositionedTextElement).tsplDeviceExpression,
        isTrue,
      );
    },
  );

  test('legacy JSON stays literal and counter mode survives round trip', () {
    final original = koiLabelElementToJson(_field);
    final updated =
        koiLabelElementFromJson(original) as KoiPositionedTextElement;
    expect(updated.tsplDeviceExpression, isTrue);
    expect(koiLabelElementToJson(updated), original);
    final legacy = {...original}..remove('tsplDeviceExpression');
    final literal = koiLabelElementFromJson(legacy) as KoiPositionedTextElement;
    expect(literal.tsplDeviceExpression, isFalse);
    expect(koiLabelElementToJson(literal), legacy);
    expect(
      koiLabelElementToJson(updated.copyWith(tsplDeviceExpression: false)),
      legacy,
    );
    final output = const KoiTsplRenderer().render(_label(literal))
      ..throwIfInvalid();
    expect(
      output.chunks,
      contains(equals(ascii.encode('TEXT 10,10,"3",0,1,1,"@1"\r\n'))),
    );
  });

  // TSC guide, TEXT pp. 114–117.
  test('literal and variable alignment survives translation and JSON', () {
    for (final expression in [true, false]) {
      final text = _field.copyWith(tsplDeviceExpression: expression);
      for (final angle in [0, 90, 180, 270]) {
        for (final align in [null, 0, 1, 2, 3]) {
          final field = text.copyWith(tsplAlignment: align, rotation: angle);
          final json = koiLabelElementToJson(field);
          if (align == null) {
            expect(json.containsKey('tsplAlignment'), isFalse);
          } else {
            expect(json['tsplAlignment'], align);
          }
          final decoded = koiLabelElementFromJson(
            json,
          ).translated(10, 10) as KoiPositionedTextElement;
          final result = const KoiTsplRenderer().render(_label(decoded))
            ..throwIfInvalid();
          final alignment = align == null ? '' : '$align,';
          final payload = expression ? '@1' : '"@1"';
          expect(
            result.chunks.map(ascii.decode),
            contains('TEXT 20,20,"3",$angle,1,1,$alignment$payload\r\n'),
          );
          expect(decoded.copyWith(tsplAlignment: null).tsplAlignment, isNull);
        }
      }
    }
    for (final invalid in [-1, 4]) {
      final result = const KoiTsplRenderer().render(
        _label(_field.copyWith(tsplAlignment: invalid)),
      );
      expect(result.chunks, isEmpty);
      expect(result.diagnostics.single.property, 'tsplAlignment');
      expect(() => _text('@1', align: '$invalid'), throwsFormatException);
    }
  });

  test('other label protocols reject the expression', () {
    for (final renderer in <KoiCommandRenderer>[
      const KoiCpclRenderer(),
      const KoiZplRenderer(),
    ]) {
      final result = renderer.render(_label(_field));
      expect(result.chunks, isEmpty);
      expect(
        result.diagnostics.any((d) => d.property == 'tsplDeviceExpression'),
        isTrue,
        reason: result.diagnostics.toString(),
      );
    }
  });
}
