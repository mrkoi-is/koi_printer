import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

const _setup = KoiLabelSetupElement(widthMm: 80, heightMm: 50);
const _renderer = KoiZplRenderer();

KoiLabelDocument _label(KoiLabelSetupElement setup) =>
    KoiLabelDocument(elements: [setup, const KoiLabelPrintElement()]);

String _wire(KoiLabelSetupElement setup) {
  final result = _renderer.render(_label(setup))..throwIfInvalid();
  return ascii.decode(result.chunks.expand((chunk) => chunk).toList());
}

void main() {
  test('P1134473-11EN pp. 54 and 326–327 all ^PR omission positions', () {
    final original = _wire(_setup);
    expect(original, isNot(contains('^PR')));
    for (final (print, slew, back, line) in const [
      (null, null, null, ''),
      ('4', null, null, '^PR4'),
      (null, 'D', null, '^PR,D'),
      (null, null, 'E', '^PR,,E'),
      ('4', 'D', null, '^PR4,D'),
      ('4', null, 'E', '^PR4,,E'),
      (null, 'D', 'E', '^PR,D,E'),
      ('4', 'D', 'E', '^PR4,D,E'),
    ]) {
      final setup = _setup.copyWith(
        zplPrintSpeed: print,
        zplSlewSpeed: slew,
        zplBackfeedSpeed: back,
      );
      expect(
        _wire(setup),
        line.isEmpty ? original : original.replaceFirst('^PQ', '$line\n^PQ'),
      );
      final restored = koiLabelElementFromJson(
        koiLabelElementToJson(setup),
      ) as KoiLabelSetupElement;
      expect(_wire(restored.copyWith(widthMm: 80)), _wire(setup));
      final cleared = restored.copyWith(
        zplPrintSpeed: null,
        zplSlewSpeed: null,
        zplBackfeedSpeed: null,
      );
      expect(koiLabelElementToJson(cleared), koiLabelElementToJson(_setup));
    }
  });

  test('^PR preserves numeric and letter codes across models', () {
    for (final code in [
      for (var i = 2; i <= 14; i++) '$i',
      'A',
      'B',
      'C',
      'D',
      'E',
    ]) {
      final setup = _setup.copyWith(
        zplPrintSpeed: code,
        zplSlewSpeed: code,
        zplBackfeedSpeed: code,
      );
      expect(_wire(setup), contains('^PR$code,$code,$code\n'));
    }
    expect(_wire(_setup.copyWith(zplPrintSpeed: '1')), contains('^PR1\n'));
    expect(
      _wire(
        _setup.copyWith(
          zplPrintSpeed: '',
          zplSlewSpeed: '',
          zplBackfeedSpeed: '',
        ),
      ),
      _wire(_setup),
    );
  });

  test('invalid ^PR slots and generic speed/density fail without output', () {
    for (final bad in ['0', '15', 'F', '4.0', '2,3', '2^XZ', 'a']) {
      final result = _renderer.render(
        _label(_setup.copyWith(zplPrintSpeed: bad)),
      );
      expect(result.chunks, isEmpty);
      expect(result.diagnostics.single.property, 'zplPrintSpeed');
    }
    for (final setup in [
      _setup.copyWith(zplSlewSpeed: '1'),
      _setup.copyWith(zplBackfeedSpeed: '1'),
      _setup.copyWith(speed: 4.0),
      _setup.copyWith(density: 3),
    ]) {
      expect(_renderer.render(_label(setup)).chunks, isEmpty);
    }
  });

  test('explicit ^PR settings do not leak into raw ZPL, CPCL or TSPL', () {
    final setup = _setup.copyWith(
      zplPrintSpeed: '4',
      zplSlewSpeed: '6',
      zplBackfeedSpeed: '2',
    );
    for (final renderer in const <KoiCommandRenderer>[
      KoiCpclRenderer(),
      KoiTsplRenderer(),
    ]) {
      final result = renderer.render(_label(setup));
      expect(result.chunks, isEmpty);
      expect(
        result.diagnostics.map((e) => e.property),
        containsAll(['zplPrintSpeed', 'zplSlewSpeed', 'zplBackfeedSpeed']),
      );
    }
    expect(
      _renderer
          .render(
            KoiLabelDocument(
              elements: [setup, const KoiRawCommandElement('^XA^XZ')],
            ),
          )
          .chunks,
      isEmpty,
    );
  });
}
