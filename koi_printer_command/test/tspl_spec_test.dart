import 'dart:convert';

import 'package:image/image.dart' as img;
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

KoiLabelDocument _label(
  List<KoiLabelElement> elements, {
  String? codepage,
}) => KoiLabelDocument(
  elements: [
    KoiLabelSetupElement(widthMm: 40, heightMm: 30, codepage: codepage),
    ...elements,
  ],
);

void main() {
  test('TSC BITMAP uses zero for a black dot and pads with white', () {
    final image = img.Image(width: 9, height: 2);
    img.fill(image, color: img.ColorRgb8(255, 255, 255));
    image
      ..setPixelRgb(0, 0, 0, 0, 0)
      ..setPixelRgb(8, 1, 0, 0, 0);
    final document = _label([
      KoiLabelImageElement(x: 3, y: 4, imageBytes: img.encodePng(image)),
      const KoiLabelPrintElement(),
    ]);
    final prefix = ascii.encode('BITMAP 3,4,2,2,0,');
    for (final (oneIsBlack, expected) in [
      (false, [0x7f, 0xff, 0xff, 0x7f]),
      (true, [0x80, 0x00, 0x00, 0x80]),
    ]) {
      final result = KoiTsplRenderer(
        bitmapOneIsBlack: oneIsBlack,
      ).render(document)..throwIfInvalid();
      expect(
        result.chunks,
        contains(equals([...prefix, ...expected, 0x0d, 0x0a])),
      );
    }
  });

  test('TSPL code pages use a canonical declaration and matching data', () {
    const renderer = KoiTsplRenderer();
    for (final (input, wire, text, bytes) in [
      ('cp437', '437', 'é', [0x82]),
      ('UTF8', 'UTF-8', 'é', [0xc3, 0xa9]),
      ('GB18030', '936', '中文', [0xd6, 0xd0, 0xce, 0xc4]),
      (null, '936', '中文', [0xd6, 0xd0, 0xce, 0xc4]),
    ]) {
      final result = renderer.render(
        _label(
          [
            KoiPositionedTextElement(x: 1, y: 2, text: text),
            const KoiLabelPrintElement(),
          ],
          codepage: input,
        ),
      )..throwIfInvalid();
      expect(result.chunks.map(latin1.decode), contains('CODEPAGE $wire\r\n'));
      expect(
        result.chunks,
        contains(
          equals([
            ...ascii.encode('TEXT 1,2,"TSS24.BF2",0,1,1,"'),
            ...bytes,
            ...ascii.encode('"\r\n'),
          ]),
        ),
      );
    }
  });

  test('TSPL accepts aliases and sends native barcode identifiers', () {
    for (final (input, wire, data) in [
      ('codabar', 'CODA', 'A123B'),
      ('CODA', 'CODA', 'A123B'),
      ('I2OF5', '25', '1234'),
      ('ITF', '25', '1234'),
      ('25', '25', '1234'),
    ]) {
      final output = const KoiTsplRenderer().render(
        _label([
          KoiPositionedBarcodeElement(x: 1, y: 2, type: input, data: data),
          const KoiLabelPrintElement(),
        ]),
      )..throwIfInvalid();
      expect(
        output.chunks.map(ascii.decode),
        contains('BARCODE 1,2,"$wire",60,1,0,2,2,"$data"\r\n'),
      );
    }
  });

  test('TSPL sends SOUND and puts sets before copies', () {
    final result = const KoiTsplRenderer().render(
      _label(const [
        KoiLabelBeepElement(level: 9, interval: 4095),
        KoiLabelPrintElement(copies: 2, sets: 3),
      ]),
    )..throwIfInvalid();
    expect(
      result.chunks.map(ascii.decode),
      containsAllInOrder([
        'SOUND 9,4095\r\n',
        'PRINT 3,2\r\n',
      ]),
    );
    final singleSet = const KoiTsplRenderer().render(
      _label(const [
        KoiLabelPrintElement(copies: 2),
      ]),
    )..throwIfInvalid();
    expect(singleSet.chunks.map(ascii.decode), contains('PRINT 1,2\r\n'));
  });

  test(
    'TSPL BLOCK with numbered font preserves both lines for the printer',
    () {
      final result = const KoiTsplRenderer().render(
        _label(const [
          KoiLabelBlockTextElement(
            x: 1,
            y: 2,
            width: 100,
            height: 24,
            font: '1',
            text: 'A\nB',
          ),
          KoiLabelPrintElement(),
        ]),
      )..throwIfInvalid();
      expect(
        result.chunks.map(ascii.decode),
        contains(
          'BLOCK 1,2,100,24,"1",0,1,1,0,0,0,"A\\[L]B"\r\n',
        ),
      );
    },
  );

  test(
    'TSPL reports out-of-range native arguments before emitting anything',
    () {
      for (final element in [
        const KoiLabelBeepElement(level: 10),
        const KoiLabelBeepElement(interval: 4096),
        const KoiLabelFeedElement(dots: 10000),
        const KoiLabelPrintElement(sets: 0),
        const KoiLabelPdf417Element(x: 0, y: 0, data: 'ABC', option: 'E99,W1'),
        KoiPositionedQrCodeElement(x: 0, y: 0, data: 'a' * 487),
        KoiPositionedQrCodeElement(x: 0, y: 0, data: '1' * 1168),
      ]) {
        final result = const KoiTsplRenderer().render(_label([element]));
        expect(result.chunks, isEmpty, reason: element.runtimeType.toString());
        expect(result.diagnostics.first.path, 'elements[1]');
      }
    },
  );

  test('TSPL QR Auto can mix byte and numeric data', () {
    final result = const KoiTsplRenderer().render(
      _label([
        KoiPositionedQrCodeElement(
          x: 0,
          y: 0,
          cellSize: 1,
          data: '${'1' * 500}abc',
        ),
      ]),
    )..throwIfInvalid();
    expect(result.chunks.map(ascii.decode), contains(startsWith('QRCODE ')));
  });
}
