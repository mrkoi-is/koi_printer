import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

// Zebra P1134473-11EN pp. 94, 104, 148–149: the ^BC height may inherit
// the current ^BY value. Keep the authored height for switching back.
const _setup = KoiLabelSetupElement(
  widthMm: 80,
  heightMm: 50,
  zplBarcodeHeight: 193,
);
const _bar = KoiPositionedBarcodeElement(
  x: 40,
  y: 40,
  data: '1234',
  readable: 0,
  inheritZplHeight: true,
);
const _renderer = KoiZplRenderer();

KoiLabelDocument _label(
  KoiLabelSetupElement setup,
  KoiPositionedBarcodeElement bar,
) => KoiLabelDocument(elements: [setup, bar]);

String _wire(KoiLabelSetupElement setup, KoiPositionedBarcodeElement bar) {
  final result = _renderer.render(_label(setup, bar))..throwIfInvalid();
  return ascii.decode(result.chunks.expand((c) => c).toList());
}

void main() {
  test('^BY height follows the label while explicit bars remain fixed', () {
    for (final dots in [193, 120, 1, 193]) {
      final setup = _setup.copyWith(zplBarcodeHeight: dots);
      expect(_wire(setup, _bar), contains('^BY2,2.0,$dots^BCN,,N,N,N,N'));
      expect(
        KoiZplRenderer.linearBarcodeLayout(_bar, setup: setup).heightDots,
        dots,
      );
      expect(
        _wire(setup, _bar.copyWith(inheritZplHeight: false)),
        contains('^BY2,2.0^BCN,60,N,N,N,N'),
      );
    }
  });

  test('all SDK linear fields leave their own height position empty', () {
    for (final (type, data, expected) in const [
      ('128', '1234', '^BCN,,N,N,N,N'),
      ('39', 'ABC', '^B3N,N,,N,N'),
      ('93', 'ABC', '^BAN,,N,N,N'),
      ('EAN13', '123456789012', '^BEN,,N,N'),
      ('EAN8', '1234567', '^B8N,,N,N'),
      ('UPCA', '12345678901', '^BUN,,N,N,Y'),
      ('UPCE', '123450', '^B9N,,N,N,Y'),
      ('ITF', '1234', '^B2N,,N,N,N'),
      ('CODABAR', 'A12B', '^BKN,N,,N,N,A,B'),
    ]) {
      final bar = _bar.copyWith(type: type, data: data);
      expect(_wire(_setup, bar), contains('^BY2,2.0,193$expected'));
    }
  });

  test(
    'missing defaults, invalid sizes and rotated overflow emit no bytes',
    () {
      for (final dots in [null, 0, -1, 32001, 361]) {
        final result = _renderer.render(
          _label(_setup.copyWith(zplBarcodeHeight: dots), _bar),
        );
        expect(result.isValid, isFalse, reason: 'height=$dots');
        expect(result.chunks, isEmpty);
      }
      final missing = _renderer.render(
        _label(_setup.copyWith(zplBarcodeHeight: null), _bar),
      );
      expect(missing.diagnostics.first.property, 'inheritZplHeight');
      final vertical = _bar.copyWith(rotation: 90, x: 100);
      expect(_renderer.render(_label(_setup, vertical)).chunks, isEmpty);
      expect(
        _wire(_setup.copyWith(zplBarcodeHeight: 60), vertical),
        contains('^BY2,2.0,60^BCR,,N,N,N,N'),
      );
      expect(
        () => KoiZplRenderer.linearBarcodeLayout(_bar),
        throwsFormatException,
      );
    },
  );

  test(
    'JSON and copyWith preserve the toggle and independent fixed height',
    () {
      final setupJson = koiLabelElementToJson(_setup);
      final barJson = koiLabelElementToJson(_bar.copyWith(height: 57));
      expect(setupJson['zplBarcodeHeight'], 193);
      expect(barJson['inheritZplHeight'], isTrue);
      final setup = koiLabelElementFromJson(setupJson) as KoiLabelSetupElement;
      final bar =
          koiLabelElementFromJson(barJson) as KoiPositionedBarcodeElement;
      expect(_wire(setup, bar), contains('^BY2,2.0,193^BCN,,N,N,N,N'));
      final cleared = setup.copyWith(zplBarcodeHeight: null);
      final fixed = bar.copyWith(inheritZplHeight: false);
      expect(
        koiLabelElementToJson(cleared),
        isNot(contains('zplBarcodeHeight')),
      );
      expect(koiLabelElementToJson(fixed), isNot(contains('inheritZplHeight')));
      expect(_wire(cleared, fixed), contains('^BY2,2.0^BCN,57,N,N,N,N'));
      final legacy = koiLabelElementFromJson({
        'type': 'positionedBarcode',
        'x': 40,
        'y': 40,
        'data': '1234',
      }) as KoiPositionedBarcodeElement;
      expect(legacy.inheritZplHeight, isFalse);
      expect(legacy.height, 60);
    },
  );

  test('TSPL and CPCL reject ZPL settings without transmitting a fallback', () {
    for (final renderer in const <KoiCommandRenderer>[
      KoiTsplRenderer(),
      KoiCpclRenderer(),
    ]) {
      final result = renderer.render(_label(_setup, _bar));
      expect(result.chunks, isEmpty);
      expect(
        result.diagnostics.map((d) => d.property),
        containsAll(['zplBarcodeHeight', 'inheritZplHeight']),
      );
    }
  });
}
