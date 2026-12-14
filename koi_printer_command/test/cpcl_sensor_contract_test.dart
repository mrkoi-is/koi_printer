import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

const _setup = KoiLabelSetupElement(widthMm: 50, heightMm: 25);

KoiLabelDocument _document(KoiLabelSetupElement setup) => KoiLabelDocument(
  elements: [setup, const KoiLabelPrintElement()],
);

String _wire(KoiLabelSetupElement setup) {
  final result = const KoiCpclRenderer().render(_document(setup))
    ..throwIfInvalid();
  return ascii.decode(result.chunks.expand((part) => part).toList());
}

void main() {
  test('P1073699-001 pp.212,216 sensor, threshold and legacy setup', () {
    expect(_wire(_setup), isNot(contains('-SENSE')));
    for (final (sensor, id) in [
      (KoiCpclSensor.gap, 'GAP-SENSE'),
      (KoiCpclSensor.bar, 'BAR-SENSE'),
    ]) {
      for (final threshold in [null, 0, 50, 70, 255]) {
        final setup = _setup.copyWith(
          cpclSensor: sensor,
          cpclSensorThreshold: threshold,
        );
        final json = koiLabelElementToJson(setup);
        final restored = koiLabelElementFromJson(json) as KoiLabelSetupElement;
        final expected = threshold == null ? id : '$id $threshold';
        expect(_wire(restored), contains('PAGE-WIDTH 400\r\n$expected\r\n'));
        expect(
          _wire(restored.copyWith(cpclSensor: null, cpclSensorThreshold: null)),
          _wire(_setup),
        );
        expect(
          const KoiTsplRenderer().render(_document(restored)).chunks,
          isEmpty,
        );
        expect(
          const KoiZplRenderer().render(_document(restored)).chunks,
          isEmpty,
        );
      }
    }
  });
  test('invalid or unbound sensor threshold fails before transmission', () {
    for (final setup in [
      _setup.copyWith(cpclSensorThreshold: 0),
      _setup.copyWith(cpclSensor: KoiCpclSensor.gap, cpclSensorThreshold: -1),
      _setup.copyWith(cpclSensor: KoiCpclSensor.bar, cpclSensorThreshold: 256),
    ]) {
      final result = const KoiCpclRenderer().render(_document(setup));
      expect(result.chunks, isEmpty);
      expect(result.diagnostics.first.code, 'invalidSensorThreshold');
    }
  });
}
