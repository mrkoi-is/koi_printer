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
  test('TSPL reports the location of an unencodable symbol or block', () {
    const renderer = KoiTsplRenderer();
    for (final (field, property) in [
      (
        const KoiPositionedQrCodeElement(x: 40, y: 40, data: '🙂'),
        'data',
      ),
      (
        const KoiLabelPdf417Element(x: 40, y: 40, data: '中文'),
        'data',
      ),
      (
        const KoiLabelBlockTextElement(
          x: 40,
          y: 40,
          width: 160,
          height: 80,
          text: '🙂',
        ),
        'text',
      ),
    ]) {
      final result = renderer.render(_label([field], codepage: 'ASCII'));
      expect(result.chunks, isEmpty);
      expect(result.diagnostics.single.code, 'encoding');
      expect(result.diagnostics.single.path, 'elements[1]');
      expect(result.diagnostics.single.property, property);
    }
  });

  test('TSPL nominal DPI defines the same physical bounds as SIZE', () {
    const renderer = KoiTsplRenderer();
    for (final (dpi, width) in [(203, 320), (300, 480), (600, 960)]) {
      final setup = KoiLabelSetupElement(widthMm: 40, heightMm: 40, dpi: dpi);
      final qr = KoiPositionedQrCodeElement(
        x: width - 100,
        y: 40,
        data: 'QR',
        cellSize: 4,
      );
      KoiRenderResult render(KoiPositionedQrCodeElement field) =>
          renderer.render(
            KoiLabelDocument(elements: [setup, field]),
            dotsPerLine: width + 50,
          );
      final exact = render(qr)..throwIfInvalid();
      expect(exact.layout.widthDots, width);
      expect(
        exact.chunks.map(String.fromCharCodes),
        contains(
          'QRCODE ${width - 100},40,L,4,A,0,"QR"\r\n',
        ),
      );
      final clipped = render(qr.copyWith(x: qr.x + 1));
      expect(clipped.chunks, isEmpty);
      expect(clipped.diagnostics.single.code, 'qrBounds');
    }
  });

  test('TSPL template and native forms agree on the metric sensor range', () {
    const renderer = KoiTsplRenderer();
    final commands = KoiNativeCommandCatalog.forProtocol(
      KoiCommandProtocol.tspl,
    );
    for (final (id, type) in [
      ('GAP', KoiLabelPaperType.gap),
      ('BLINE', KoiLabelPaperType.blackMark),
    ]) {
      KoiRenderResult render(int mark) => renderer.render(
        KoiLabelDocument(
          elements: [
            KoiLabelSetupElement(
              widthMm: 80,
              heightMm: 200,
              paperType: type,
              gapMm: mark,
              blackMarkMm: mark,
            ),
          ],
        ),
      );
      final native = commands.singleWhere((command) => command.id == id);
      expect(
        native.encode(['mm', '127', '0']),
        ascii.encode('$id 127 mm,0 mm\r\n'),
      );
      expect(
        render(127).chunks,
        contains(equals(native.encode(['mm', '127', '0']))),
      );
      expect(() => native.encode(['mm', '128', '0']), throwsFormatException);
      final invalid = render(128);
      expect(invalid.chunks, isEmpty);
      expect(invalid.diagnostics.single.property, 'paperType');
    }
  });

  test('TSPL label data escapes quotes and documented line breaks', () {
    const renderer = KoiTsplRenderer();
    final result = renderer.render(
      _label(const [
        KoiPositionedTextElement(x: 40, y: 40, text: 'A"B'),
        KoiPositionedBarcodeElement(x: 40, y: 45, data: 'A"B'),
        KoiPositionedQrCodeElement(
          x: 40,
          y: 50,
          cellSize: 2,
          data: 'A"B\r\nC',
        ),
        KoiLabelBlockTextElement(
          x: 40,
          y: 80,
          width: 160,
          height: 80,
          font: '1',
          text: 'A"B\r\nC',
        ),
      ]),
    )..throwIfInvalid();
    expect(
      result.chunks.map(ascii.decode),
      containsAllInOrder([
        'TEXT 40,40,"TSS24.BF2",0,1,1,"A\\["]B"\r\n',
        'BARCODE 40,45,"128",60,1,0,2,2,"A\\["]B"\r\n',
        'QRCODE 40,50,L,2,A,0,"A\\["]B\\[R]\\[L]C"\r\n',
        'BLOCK 40,80,160,80,"1",0,1,1,0,0,0,"A\\["]B\\[R]\\[L]C"\r\n',
      ]),
    );
    for (final payload in ['A\x00B', r'A\[R]B', r'A\["]B']) {
      final invalid = renderer.render(
        _label([KoiPositionedQrCodeElement(x: 40, y: 40, data: payload)]),
      );
      expect(invalid.chunks, isEmpty);
      expect(invalid.diagnostics.single.code, 'invalidText');
      expect(invalid.diagnostics.single.path, 'elements[1]');
    }
  });

  test('structured TSPL declares the reference origin on every page', () {
    const setup = KoiLabelSetupElement(widthMm: 40, heightMm: 30);
    const text = KoiPositionedTextElement(x: 16, y: 16, text: 'LABEL');
    const renderer = KoiTsplRenderer();
    final shifted = renderer.render(
      KoiLabelDocument(
        elements: [
          setup.copyWith(referenceX: 12, referenceY: 48),
          text,
        ],
      ),
    )..throwIfInvalid();
    expect(shifted.chunks.map(ascii.decode), contains('REFERENCE 12,48\r\n'));

    final defaults = renderer.render(
      const KoiLabelDocument(
        elements: [
          setup,
          text,
          KoiLabelPrintElement(),
          text,
        ],
      ),
    )..throwIfInvalid();
    expect(
      defaults.chunks
          .map(ascii.decode)
          .where((line) => line.startsWith('REFERENCE')),
      ['REFERENCE 0,0\r\n', 'REFERENCE 0,0\r\n'],
    );
  });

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
        contains('BARCODE 1,2,"$wire",60,1,0,2,4,"$data"\r\n'),
      );
    }
  });

  test('TSPL retail templates send the native data digits only', () {
    const renderer = KoiTsplRenderer();
    final native = KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.tspl)
        .singleWhere((command) => command.id == 'BARCODE');
    for (final (type, full, body) in [
      ('EAN13', '4006381333931', '400638133393'),
      ('EAN8', '55123457', '5512345'),
      ('UPCA', '036000291452', '03600029145'),
      ('UPCE', '04252614', '425261'),
      ('UPCE', '0425261', '425261'),
      ('UPCE', '04235634', '423563'),
      ('UPCE', '04234647', '423464'),
      ('UPCE', '04234562', '423456'),
    ]) {
      final barcode = KoiPositionedBarcodeElement(
        x: 40,
        y: 40,
        type: type,
        data: full,
      );
      final result = renderer.render(_label([barcode]))..throwIfInvalid();
      expect(
        result.chunks,
        contains(
          equals(
            native.encode([
              '40',
              '40',
              type,
              '60',
              '1',
              '0',
              '2',
              '2',
              '',
              body,
            ]),
          ),
        ),
      );
    }
    for (final (type, data, code) in [
      ('EAN13', '4006381333932', 'barcodeChecksum'),
      ('EAN8', '55123458', 'barcodeChecksum'),
      ('UPCA', '036000291453', 'barcodeChecksum'),
      ('UPCE', '04252615', 'barcodeChecksum'),
      ('UPCE', '1425261', 'barcodeCharacters'),
    ]) {
      final result = renderer.render(
        _label([
          KoiPositionedBarcodeElement(x: 40, y: 40, type: type, data: data),
        ]),
      );
      expect(result.chunks, isEmpty);
      expect(result.diagnostics.single.code, code);
      expect(result.diagnostics.single.property, 'data');
    }
  });

  test(
    'TSPL positioned bars use documented ratios and readable text modes',
    () {
      const barcode = KoiPositionedBarcodeElement(x: 40, y: 40, data: 'ABC');
      const renderer = KoiTsplRenderer();
      final native = KoiNativeCommandCatalog.forProtocol(
        KoiCommandProtocol.tspl,
      ).singleWhere((command) => command.id == 'BARCODE');
      for (final (type, wide, mode) in [
        ('128', 2, 0),
        ('39', 4, 1),
        ('93', 6, 2),
        ('128', 2, 3),
      ]) {
        final element = barcode.copyWith(type: type, readable: mode);
        final nativeBytes = native.encode([
          '40',
          '40',
          type,
          '60',
          '$mode',
          '0',
          '2',
          '$wide',
          '',
          'ABC',
        ]);
        final result = renderer.render(_label([element]))..throwIfInvalid();
        expect(result.chunks, contains(equals(nativeBytes)));
        expect(KoiTsplRenderer.barcodeWideDots(element), wide);
      }
      final incompatible = renderer.render(
        _label([barcode.copyWith(type: '39', narrow: 3, wide: 4)]),
      );
      expect(incompatible.chunks, isEmpty);
      expect(incompatible.diagnostics.single.property, 'wide');
      final invalidHri = renderer.render(
        _label([barcode.copyWith(readable: 4)]),
      );
      expect(invalidHri.chunks, isEmpty);
      expect(invalidHri.diagnostics.single.code, 'invalidBarcode');
    },
  );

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

  test('TSPL repeats a buffered label before clearing for new drawing', () {
    final result = const KoiTsplRenderer().render(
      _label(const [
        KoiPositionedTextElement(x: 1, y: 2, text: 'FIRST'),
        KoiLabelPrintElement(copies: 2),
        KoiLabelFeedElement(dots: 8),
        KoiLabelPrintElement(sets: 3),
        KoiPositionedTextElement(x: 1, y: 2, text: 'NEXT'),
        KoiLabelPrintElement(),
      ]),
    )..throwIfInvalid();
    final lines = result.chunks.map(ascii.decode).map((line) => line.trim());
    expect(
      lines.where(
        (line) =>
            line == 'CLS' ||
            line.startsWith('TEXT ') ||
            line.startsWith('PRINT ') ||
            line.startsWith('FEED '),
      ),
      [
        'CLS',
        'TEXT 1,2,"TSS24.BF2",0,1,1,"FIRST"',
        'PRINT 1,2',
        'FEED 8',
        'PRINT 3',
        'CLS',
        'TEXT 1,2,"TSS24.BF2",0,1,1,"NEXT"',
        'PRINT 1',
      ],
    );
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
    'BLOCK alignment maps template intent without changing raw commands',
    () {
      const renderer = KoiTsplRenderer();
      const block = KoiLabelBlockTextElement(
        x: 1,
        y: 2,
        width: 100,
        height: 24,
        text: 'A',
      );
      const raw = KoiRawCommandElement('BLOCK 1,2,100,24,"1",0,1,1,0,1,0,"a"');
      for (final (model, wire) in [(0, 0), (1, 2), (2, 3)]) {
        final result = renderer.render(
          _label([block.copyWith(align: model), raw]),
        );
        expect(result.isValid, isTrue, reason: '${result.diagnostics}');
        expect(
          result.chunks.map(ascii.decode),
          containsAll([
            'BLOCK 1,2,100,24,"TSS24.BF2",0,1,1,0,$wire,0,"A"\r\n',
            '${raw.command}\r\n',
          ]),
        );
      }
      final unsupported = renderer.render(_label([block.copyWith(align: 3)]));
      expect(unsupported.chunks, isEmpty);
      expect(unsupported.diagnostics.single.path, 'elements[1]');
      expect(unsupported.diagnostics.single.property, 'align');
    },
  );

  test('BLOCK limit counts encoded bytes and expanded hard newlines', () {
    const renderer = KoiTsplRenderer();
    const block = KoiLabelBlockTextElement(
      x: 1,
      y: 2,
      width: 100,
      height: 24,
      text: '',
      font: '1',
    );
    for (final (accepted, rejected) in [
      ('a' * 4092, 'a' * 4093),
      ('中' * 2046, '中' * 2047),
      ('"' * 1023, '"' * 1024),
      ('${'a' * 4088}\n', '${'a' * 4089}\n'),
    ]) {
      expect(
        renderer.render(_label([block.copyWith(text: accepted)])).isValid,
        isTrue,
      );
      final result = renderer.render(_label([block.copyWith(text: rejected)]));
      expect(result.chunks, isEmpty);
      expect(result.diagnostics.single.code, 'textLength');
      expect(result.diagnostics.single.property, 'text');
    }
  });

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
          x: 4,
          y: 4,
          cellSize: 1,
          data: '${'1' * 500}abc',
        ),
      ]),
    )..throwIfInvalid();
    expect(result.chunks.map(ascii.decode), contains(startsWith('QRCODE ')));
  });

  test('TSPL PDF417 distinguishes automatic and forced byte capacity', () {
    const field = KoiLabelPdf417Element(
      x: 10,
      y: 10,
      width: 240,
      height: 24,
      option: 'P0,E1,W2,H4,R6,C3',
      data: '12345678901234567890123é',
    );
    const renderer = KoiTsplRenderer();
    final result = renderer.render(_label([field], codepage: 'UTF-8'));
    expect(result.diagnostics, isEmpty);
    expect(
      result.chunks.map(utf8.decode),
      contains(
        'PDF417 10,10,240,24,0,P0,E1,W2,H4,R6,C3,"${field.data}"\r\n',
      ),
    );

    final forcedBytes = renderer.render(
      _label([
        field.copyWith(option: 'P1,E1,W2,H4,R6,C3'),
      ], codepage: 'UTF-8'),
    );
    expect(forcedBytes.chunks, isEmpty);
    expect(forcedBytes.diagnostics.single.code, 'pdf417Capacity');
  });
}
