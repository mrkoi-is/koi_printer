import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

const _base = KoiLabelSetupElement(widthMm: 90, heightMm: 75);

// Exercise real JSON values and defaults before encoding. No native encoder
// is used as the oracle for this structured path.
KoiRenderResult _render(
  List<KoiLabelElement> fields, {
  KoiLabelSetupElement setup = _base,
}) {
  final source = [setup, ...fields];
  final stored = jsonDecode(
    jsonEncode(source.map(koiLabelElementToJson).toList()),
  ) as List;
  return const KoiTsplRenderer().render(
    KoiLabelDocument(
      elements: [
        for (final element in stored)
          koiLabelElementFromJson(element as Map<String, dynamic>),
      ],
    ),
  );
}

void main() {
  // TSC manual 3.0 pp. 52, 70, 72, 73, 112, 113. The 16-bit field limit
  // is the SDK native-form boundary, not a physical printhead width.
  test('TSPL structured graphics preserve geometry after JSON round trip', () {
    final result = _render(const [
      KoiLabelLineElement(x: 4, y: 31, width: 8, height: 2),
      KoiLabelBoxElement(x: 6, y: 8, width: 22, height: 38, thickness: 4),
      KoiLabelCircleElement(x: 42, y: 53, diameter: 16, thickness: 3),
      KoiLabelEllipseElement(x: 81, y: 90, width: 30, height: 17),
      KoiLabelReverseElement(x: 46, y: 54, width: 10, height: 12),
      KoiLabelDiagonalElement(x: 30, y: 20, xEnd: 6, yEnd: 34, thickness: 1),
      KoiLabelPrintElement(sets: 2, copies: 3),
      KoiLabelBeepElement(interval: 1),
      KoiLabelFeedElement(dots: 9999),
      KoiLabelCutElement(),
    ])..throwIfInvalid();
    expect(
      result.chunks.map(ascii.decode).skipWhile((line) => line != 'CLS\r\n'),
      [
        'CLS\r\n',
        'BAR 4,31,8,2\r\n',
        'BOX 6,8,28,46,4\r\n',
        'CIRCLE 42,53,16,3\r\n',
        'ELLIPSE 81,90,30,17,2\r\n',
        'REVERSE 46,54,10,12\r\n',
        'DIAGONAL 30,20,6,34,1\r\n',
        'PRINT 2,3\r\n',
        'SOUND 0,1\r\n',
        'FEED 9999\r\n',
        'CUT\r\n',
      ],
    );
  });

  test('TSPL rejects invalid drawing fields before emitting any page', () {
    for (final (field, property) in const <(KoiLabelElement, String)>[
      (KoiLabelLineElement(x: -1, y: 0, width: 4, height: 1), 'x'),
      (KoiLabelLineElement(x: 4, y: 65536, width: 4, height: 1), 'y'),
      (KoiLabelLineElement(x: 4, y: 0, width: 0, height: 1), 'width'),
      (KoiLabelBoxElement(x: 6, y: 8, width: -1, height: 3), 'width'),
      (KoiLabelBoxElement(x: 6, y: 8, width: 65530, height: 3), 'width'),
      (KoiLabelBoxElement(x: 6, y: 8, width: 3, height: 65528), 'height'),
      (
        KoiLabelBoxElement(x: 6, y: 8, width: 3, height: 8, thickness: 0),
        'thickness',
      ),
      (KoiLabelCircleElement(x: 1, y: 2, diameter: 0), 'diameter'),
      (KoiLabelEllipseElement(x: 1, y: 2, width: -1, height: 8), 'width'),
      (KoiLabelReverseElement(x: 1, y: 2, width: 3, height: 65536), 'height'),
      (KoiLabelDiagonalElement(x: 1, y: 2, xEnd: -1, yEnd: 3), 'xEnd'),
      (KoiLabelDiagonalElement(x: 1, y: 2, xEnd: 0, yEnd: 65536), 'yEnd'),
      (KoiPositionedTextElement(x: -1, y: 2, text: 'A'), 'x'),
      (KoiPositionedBarcodeElement(x: 1, y: 65536, data: 'A'), 'y'),
      (
        KoiLabelBlockTextElement(
          x: 12,
          y: 18,
          width: 60,
          height: 60,
          text: 'A\nB',
          rotation: 90,
        ),
        'x',
      ),
    ]) {
      final result = _render([
        const KoiPositionedTextElement(x: 2, y: 8, text: 'First'),
        const KoiLabelPrintElement(),
        field,
      ]);
      expect(result.chunks, isEmpty, reason: '$field.$property');
      expect(result.diagnostics.single.path, 'elements[3]');
      expect(result.diagnostics.single.property, property);
    }
  });

  test('TSPL checks coordinates before applying reference offsets', () {
    final shifted = _base.copyWith(referenceX: 100, referenceY: 100);
    final invalid = _render(const [
      KoiPositionedQrCodeElement(x: -1, y: 0, data: 'QR'),
    ], setup: shifted);
    expect(invalid.chunks, isEmpty);
    expect(invalid.diagnostics.single.property, 'x');
    const block = KoiLabelBlockTextElement(
      x: 4,
      y: 6,
      width: 120,
      height: 80,
      text: 'AB',
    );
    for (final (bad, property) in [
      (block.copyWith(space: -65536), 'space'),
      (block.copyWith(space: 65536), 'space'),
      (block.copyWith(width: 65536), 'width'),
      (block.copyWith(height: 65536), 'height'),
    ]) {
      final result = _render([bad]);
      expect(result.chunks, isEmpty);
      expect(result.diagnostics.single.property, property);
    }
  });

  test('TSPL media and print combinations preserve argument order', () {
    for (final (paper, media) in const [
      (KoiLabelPaperType.gap, 'GAP 7 mm,0 mm'),
      (KoiLabelPaperType.blackMark, 'BLINE 4 mm,0 mm'),
      (KoiLabelPaperType.continuous, 'GAP 0 mm,0 mm'),
    ]) {
      for (final direction in KoiLabelDirection.values) {
        for (final density in [0, 15]) {
          final setup = _base.copyWith(
            paperType: paper,
            gapMm: 7,
            blackMarkMm: 4,
            direction: direction,
            referenceX: 3,
            referenceY: 5,
            speed: 2.5,
            density: density,
          );
          final result = _render(const [
            KoiLabelPrintElement(sets: 999999999, copies: 999999999),
          ], setup: setup)..throwIfInvalid();
          final orientation = direction == KoiLabelDirection.forward ? 0 : 1;
          expect(
            result.chunks.map(ascii.decode),
            containsAllInOrder([
              '$media\r\n',
              'DIRECTION $orientation\r\n',
              'DENSITY $density\r\n',
              'SPEED 2.5\r\n',
              'REFERENCE 3,5\r\n',
              'CLS\r\n',
              'PRINT 999999999,999999999\r\n',
            ]),
          );
        }
      }
    }
  });

  test('TSPL one-dimensional labels preserve ratio and HRI independently', () {
    for (final (type, wire, data, wide) in const [
      ('128', '128', 'Q123', 2),
      ('39', '39', 'ABC', 4),
      ('93', '93', 'AB', 6),
      ('ITF', '25', '0123', 4),
      ('CODABAR', 'CODA', 'A0123B', 4),
      ('EAN8', 'EAN8', '0123456', 2),
      ('EAN13', 'EAN13', '012345678901', 2),
      ('UPCA', 'UPCA', '01234567890', 2),
      ('UPCE', 'UPCE', '123450', 2),
    ]) {
      for (final angle in [0, 90, 180, 270]) {
        for (var hri = 0; hri < 4; hri++) {
          final result = _render([
            KoiPositionedBarcodeElement(
              x: 300,
              y: 300,
              type: type,
              data: data,
              rotation: angle,
              readable: hri,
            ),
          ])..throwIfInvalid();
          expect(
            result.chunks.map(ascii.decode),
            contains(
              'BARCODE 300,300,"$wire",60,$hri,$angle,2,$wide,"$data"\r\n',
            ),
          );
        }
      }
    }
  });
}
