import 'dart:convert';

import 'package:image/image.dart' as img;
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

const _setup = KoiLabelSetupElement(widthMm: 40, heightMm: 30);

KoiRenderResult _render(
  List<KoiLabelElement> elements, {
  KoiLabelSetupElement setup = _setup,
  int copies = 1,
}) => const KoiCpclRenderer().render(
  KoiLabelDocument(
    elements: [
      setup,
      ...elements,
      KoiLabelPrintElement(copies: copies),
    ],
  ),
);

List<String> _lines(KoiRenderResult result) {
  expect(result.isValid, isTrue, reason: result.diagnostics.join('\n'));
  return result.chunks.map(String.fromCharCodes).toList();
}

void main() {
  test(
    'P1073699-001 p.289 negative one restores required label coordinates',
    () {
      final forms = KoiNativeCommandCatalog.forProtocol(
        KoiCommandProtocol.cpcl,
      );
      for (final id in ['X', 'Y', 'XY']) {
        final label = forms.singleWhere((c) => c.id == id);
        final line = forms.singleWhere((c) => c.id == '$id (Line Print)');
        expect(
          label.arguments.map((a) => a.label),
          id.split('').map((axis) => '$axis（-1 取消省略）'),
        );
        expect(line.arguments.map((a) => a.label), id.split(''));
      }
    },
  );

  test('CPCL PAGE-WIDTH matches the smallest media or print-head limit', () {
    const renderer = KoiCpclRenderer(maxWidthDots: 576);
    for (final (media, requested, expected) in [
      (80, null, 576),
      (80, 630, 576),
      (40, 400, 320),
      (80, 384, 384),
    ]) {
      final result = renderer.render(
        KoiLabelDocument(
          elements: [
            _setup.copyWith(widthMm: media),
            const KoiLabelPrintElement(),
          ],
        ),
        dotsPerLine: requested,
      );
      expect(_lines(result)[1], 'PAGE-WIDTH $expected\r\n');
      expect(result.layout.widthDots, expected);
    }
  });

  test('CPCL preflight includes rounding down the PAGE-WIDTH field', () {
    const setup = KoiLabelSetupElement(widthMm: 55, heightMm: 40, dpi: 300);
    const qr = KoiPositionedQrCodeElement(
      x: 623,
      y: 40,
      cellSize: 1,
      data: 'A',
    );
    final atEdge = _render([qr], setup: setup);
    expect(_lines(atEdge)[1], 'PAGE-WIDTH 648\r\n');
    expect(atEdge.layout.widthDots, 648);

    final clipped = _render([qr.copyWith(x: 624)], setup: setup);
    expect(clipped.chunks, isEmpty);
    expect(clipped.diagnostics.single.code, 'qrBounds');
  });

  test('CPCL accepts six EAN-8 digits and checks supplied EAN digits', () {
    const barcode = KoiPositionedBarcodeElement(
      x: 40,
      y: 40,
      type: 'EAN8',
      data: '123456',
    );
    expect(
      _lines(_render([barcode])),
      contains(
        'BARCODE EAN8 1 2 60 40 40 123456\r\n',
      ),
    );
    for (final (type, data) in [
      ('EAN8', '55123458'),
      ('EAN13', '4006381333932'),
    ]) {
      final result = _render([barcode.copyWith(type: type, data: data)]);
      expect(result.chunks, isEmpty);
      expect(result.diagnostics.single.code, 'barcodeChecksum');
    }
  });

  test('CPCL permits literal quotes within line-delimited label data', () {
    expect(
      _lines(
        _render(const [
          KoiPositionedTextElement(x: 40, y: 40, text: 'A"B'),
          KoiPositionedBarcodeElement(x: 40, y: 60, data: 'A"B'),
        ]),
      ),
      containsAllInOrder([
        'TEXT 7 0 40 40 A"B\r\n',
        'BARCODE 128 1 2 60 40 60 A"B\r\n',
      ]),
    );
    for (final content in ['A\rB', 'A\nB', 'A\x00B']) {
      final invalid = _render([
        KoiPositionedTextElement(x: 40, y: 40, text: content),
      ]);
      expect(invalid.chunks, isEmpty);
      expect(invalid.diagnostics.single.code, 'invalidText');
    }
  });

  test('CPCL QR validates Model 2 at the emitted encoding and ECC', () {
    KoiRenderResult render(String data, String ecc, {String? codepage}) =>
        _render([
          KoiPositionedQrCodeElement(
            x: 12,
            y: 12,
            data: data,
            cellSize: 1,
            eccLevel: ecc,
          ),
        ], setup: _setup.copyWith(codepage: codepage));

    for (final (ecc, limit) in [('L', 2953), ('H', 1273)]) {
      expect(render('a' * limit, ecc).isValid, isTrue);
      final oversized = render('a' * (limit + 1), ecc);
      expect(oversized.chunks, isEmpty);
      expect(oversized.diagnostics.single.code, 'qrCapacity');
      expect(oversized.diagnostics.single.path, 'elements[1]');
    }
    expect(render('中' * 1000, 'L', codepage: 'gbk').isValid, isTrue);
    expect(
      render('中' * 1000, 'L', codepage: 'UTF8').diagnostics.single.code,
      'qrCapacity',
    );
  });

  test('CPCL QR ink and quiet zone fit all four media edges', () {
    const qr = KoiPositionedQrCodeElement(
      x: 8,
      y: 8,
      data: 'EDGE',
      cellSize: 2,
    );
    // 320×240-dot page, 42-dot symbol, 8-dot quiet zone.
    expect(_render([qr]).isValid, isTrue);
    expect(_render([qr.copyWith(x: 270, y: 190)]).isValid, isTrue);
    for (final invalid in [
      qr.copyWith(x: -1),
      qr.copyWith(x: 7),
      qr.copyWith(y: 7),
      qr.copyWith(x: 271),
      qr.copyWith(y: 191),
    ]) {
      final result = _render([invalid]);
      expect(result.chunks, isEmpty);
      expect(result.diagnostics.single.code, 'qrBounds');
      expect(result.diagnostics.single.path, 'elements[1]');
    }
    final narrowHead = const KoiCpclRenderer().render(
      const KoiLabelDocument(elements: [_setup, qr]),
      dotsPerLine: 57,
    );
    expect(narrowHead.diagnostics.single.code, 'qrBounds');
  });

  test('CPCL preserves non-ASCII QR bytes in manual byte mode', () {
    const symbol = KoiPositionedQrCodeElement(
      x: 16,
      y: 16,
      cellSize: 2,
      data: '中,文',
    );
    for (final (codePage, bytes) in [
      ('GBK', [0xd6, 0xd0, 0x2c, 0xce, 0xc4]),
      ('UTF8', utf8.encode(symbol.data)),
    ]) {
      final result = _render([
        symbol,
      ], setup: _setup.copyWith(codepage: codePage))..throwIfInvalid();
      expect(
        result.chunks,
        contains(
          equals([
            ...ascii.encode('LM,B000${bytes.length}'),
            ...bytes,
            0x0d,
            0x0a,
          ]),
        ),
      );
    }
    expect(
      _lines(_render([symbol.copyWith(data: '1234')])),
      contains('LA,1234\r\n'),
    );
  });

  test(
    'CPCL label QR supports the vertical origin and native module width',
    () {
      const vertical = KoiPositionedQrCodeElement(
        x: 8,
        y: 50,
        data: 'A"B',
        cellSize: 2,
        eccLevel: 'Q',
        rotation: 90,
      );
      expect(
        _lines(_render([vertical])),
        containsAllInOrder([
          'VBARCODE QR 8 50 M 2 U 2\r\n',
          'QA,A"B\r\n',
          'ENDQR\r\n',
        ]),
      );
      expect(
        _render([vertical.copyWith(y: 49)]).diagnostics.single.code,
        'qrBounds',
      );
      expect(_render([vertical.copyWith(y: 232)]).isValid, isTrue);
      expect(
        _render([vertical.copyWith(y: 233)]).diagnostics.single.code,
        'qrBounds',
      );
      expect(
        _render([vertical.copyWith(rotation: 180)]).diagnostics.single.code,
        'unsupported',
      );
      expect(
        _render([vertical.copyWith(data: 'A\nB')]).diagnostics.single.code,
        'invalidText',
      );

      final wide = vertical.copyWith(x: 48, y: 48, cellSize: 12, rotation: 0);
      expect(
        _lines(
          _render([wide], setup: _setup.copyWith(widthMm: 80, heightMm: 80)),
        ),
        contains('BARCODE QR 48 48 M 2 U 12\r\n'),
      );
      final oversized = _render([wide.copyWith(cellSize: 65535)]);
      expect(oversized.diagnostics.single.code, 'qrBounds');
      expect(
        _render([wide.copyWith(cellSize: 65536)]).diagnostics.single.code,
        'invalidQr',
      );
    },
  );

  test('CPCL PDF417 checks fixed and automatic matrices after ECC', () {
    const exact = KoiLabelPdf417Element(
      x: 12,
      y: 12,
      data: 'ABCDEFGH',
      rows: 3,
    );
    expect(_render([exact]).isValid, isTrue);
    expect(
      _render([exact.copyWith(rows: 0, data: 'FIXTURE42')]).isValid,
      isTrue,
    );
    for (final oversized in [
      exact.copyWith(data: 'ABCDEFGHI'),
      exact.copyWith(errorLevel: 2),
      exact.copyWith(data: 'FIXTURE42', rows: 2),
      exact.copyWith(rows: 90, columns: 30),
      exact.copyWith(rows: 0, columns: 1, data: 'a' * 300),
    ]) {
      final result = _render([oversized]);
      expect(result.chunks, isEmpty);
      expect(result.diagnostics.single.code, 'pdf417Capacity');
      expect(result.diagnostics.single.path, 'elements[1]');
    }
  });

  test('CPCL PDF417 preflights numeric and byte segments in UTF-8', () {
    const field = KoiLabelPdf417Element(
      x: 10,
      y: 10,
      rows: 6,
      data: '12345678901234567890123é',
    );
    final setup = _setup.copyWith(codepage: 'UTF-8');
    final result = _render([field], setup: setup);
    expect(result.diagnostics, isEmpty);
    expect(result.chunks.map(utf8.decode), contains('${field.data}\r\n'));
    final forcedBytes = _render([field.copyWith(option: 'B1')], setup: setup);
    expect(forcedBytes.chunks, isEmpty);
    expect(forcedBytes.diagnostics.single.code, 'pdf417Capacity');
  });

  test('CPCL PDF417 preserves module parameters, binary mode and payload', () {
    const pdf = KoiLabelPdf417Element(
      x: 40,
      y: 450,
      rotation: 90,
      columns: 5,
      rows: 53,
      errorLevel: 6,
      option: 'XD3,YD7,B1',
      data: 'A"B\r\nC',
    );
    expect(
      _lines(_render([pdf], setup: _setup.copyWith(widthMm: 80, heightMm: 80))),
      containsAllInOrder([
        'VBARCODE PDF-417 40 450 XD 3 YD 7 C 5 R 53 S 6 B1\r\n',
        'A"B\r\nC\r\n',
        'ENDPDF\r\n',
      ]),
    );
    for (final option in ['E2', 'XD65536', 'B2', 'XD2,XD3']) {
      final result = _render([pdf.copyWith(option: option)]);
      expect(result.diagnostics.single.code, 'invalidParameter');
      expect(result.chunks, isEmpty);
    }
    for (final data in ['A\x00B', 'ENDPDF', 'A\r\nENDPDF\r\nB']) {
      final result = _render([pdf.copyWith(data: data)]);
      expect(result.diagnostics.single.code, 'invalidText');
      expect(result.chunks, isEmpty);
    }
    final small = pdf.copyWith(
      columns: 3,
      rows: 3,
      errorLevel: 1,
      data: 'ABCDEFGH',
      option: 'B0',
    );
    expect(_lines(_render([small])), contains(endsWith('S 1 B0\r\n')));
    final forced = _render([small.copyWith(option: 'B1')]);
    expect(forced.diagnostics.single.code, 'pdf417Capacity');
    expect(forced.chunks, isEmpty);
  });

  test(
    'declares the supported character set that matches the encoded bytes',
    () {
      for (final (page, selector, text, bytes) in [
        ('gbk', 'ENCODING GB18030', '中文', koiGbk.encode('中文')),
        ('UTF8', 'ENCODING UTF-8', '中文', utf8.encode('中文')),
        ('850', 'COUNTRY CP850', 'é', [0x82]),
      ]) {
        final result = _render([
          KoiPositionedTextElement(x: 0, y: 0, text: text),
        ], setup: _setup.copyWith(codepage: page));
        final lines = _lines(result);
        expect(lines, contains('$selector\r\n'));
        final emittedText = result.chunks.singleWhere(
          (chunk) => String.fromCharCodes(chunk).startsWith('TEXT '),
        );
        expect(emittedText.sublist(emittedText.length - bytes.length - 2), [
          ...bytes,
          13,
          10,
        ]);
      }
      expect(
        _render([], setup: _setup.copyWith(codepage: 'CP437')).chunks,
        isEmpty,
      );
      final custom = const KoiCpclRenderer(textEncoding: latin1).render(
        const KoiLabelDocument(
          elements: [
            _setup,
            KoiRawCommandElement('COUNTRY custom'),
            KoiPositionedTextElement(x: 0, y: 0, text: 'é'),
          ],
        ),
      );
      final lines = _lines(custom);
      expect(lines, isNot(contains('ENCODING GB18030\r\n')));
      expect(lines, contains('COUNTRY custom\r\n'));
    },
  );

  test(
    'uses the protocol resolution and separately computes physical dots',
    () {
      final result = _render([], setup: _setup.copyWith(dpi: 300), copies: 7);
      expect(
        _lines(result).take(2),
        ['! 0 200 200 354 7\r\n', 'PAGE-WIDTH 472\r\n'],
      );
      expect(result.layout.dpi, 300);
      expect(result.layout.widthDots, 472);
      expect(_render([], copies: 1025).chunks, isEmpty);
      expect(
        _render([], setup: _setup.copyWith(heightMm: 10000)).chunks,
        isEmpty,
      );
    },
  );

  test('1D barcode uses native width and ratio units and names', () {
    const elements = [
      KoiPositionedBarcodeElement(
        x: 10,
        y: 20,
        data: 'ABC',
        type: '39',
        wide: 6,
        readable: 0,
      ),
      KoiPositionedBarcodeElement(
        x: 10,
        y: 30,
        data: '1234',
        type: 'itf',
        rotation: 90,
        narrow: 10,
        wide: 27,
      ),
      KoiPositionedBarcodeElement(
        x: 10,
        y: 40,
        data: '03600029145',
        type: 'UPCA',
      ),
      KoiPositionedBarcodeElement(x: 10, y: 50, data: 'ABC', type: '39'),
    ];
    expect(
      _lines(_render(elements)),
      containsAllInOrder([
        'BARCODE-TEXT OFF\r\n',
        'BARCODE 39 1 3 60 10 20 ABC\r\n',
        'BARCODE-TEXT 0 0 0\r\n',
        'VBARCODE I2OF5 9 27 60 10 30 1234\r\n',
        'BARCODE UPCA 1 2 60 10 40 036000291452\r\n',
        'BARCODE 39 1 2 60 10 50 ABC\r\n',
      ]),
    );
    for (final invalid in [
      elements.first.copyWith(narrow: 3, wide: 7),
      elements.first.copyWith(x: 65536),
      elements[2].copyWith(type: 'UPCE', data: '12345678'),
    ]) {
      final result = _render([invalid]);
      expect(result.isValid, isFalse);
      expect(result.chunks, isEmpty);
    }
  });

  test('CPCL maps the remaining exact Code 39 ratios and rejects gaps', () {
    const field = KoiPositionedBarcodeElement(
      x: 10,
      y: 20,
      type: '39',
      data: 'A',
    );
    for (final (narrow, wide, ratio) in [
      (2, 3, 0),
      (2, 4, 1),
      (4, 10, 2),
      (2, 7, 4),
    ]) {
      final result = _render([field.copyWith(narrow: narrow, wide: wide)]);
      expect(
        _lines(result),
        contains('BARCODE 39 ${narrow - 1} $ratio 60 10 20 A\r\n'),
      );
    }
    final rejected = _render([field.copyWith(narrow: 2, wide: 8)]);
    expect(rejected.chunks, isEmpty);
    expect(
      rejected.diagnostics.map((e) => e.message),
      contains(contains('CPCL barcode ratio')),
    );
  });

  test('CPCL symbol preflight covers medium QR and unencodable PDF417', () {
    final qr = _render(const [
      KoiPositionedQrCodeElement(
        x: 40,
        y: 40,
        cellSize: 1,
        eccLevel: 'M',
        data: 'A',
      ),
    ]);
    expect(_lines(qr), contains('MA,A\r\n'));
    final unknownCorrection = _render(const [
      KoiPositionedQrCodeElement(x: 40, y: 40, eccLevel: 'X', data: 'A'),
    ]);
    expect(unknownCorrection.chunks, isEmpty);
    final invalid = const KoiCpclRenderer(textEncoding: ascii).render(
      const KoiLabelDocument(
        elements: [
          _setup,
          KoiLabelPdf417Element(x: 40, y: 40, data: 'é'),
        ],
      ),
    );
    expect(invalid.chunks, isEmpty);
    expect(
      invalid.diagnostics.map((e) => e.message),
      contains(contains('PDF417 data cannot be encoded')),
    );
    final excessive = _render([
      KoiLabelPdf417Element(x: 10, y: 10, data: '1' * 2711),
    ]);
    expect(excessive.chunks, isEmpty);
    expect(
      excessive.diagnostics.map((e) => e.code),
      contains('pdf417Capacity'),
    );
    final noSetup = const KoiCpclRenderer().render(
      const KoiLabelDocument(
        elements: [
          KoiPositionedQrCodeElement(x: 40, y: 40, data: 'A'),
        ],
      ),
    );
    expect(noSetup.chunks, isEmpty);
    expect(noSetup.diagnostics.map((e) => e.code), contains('labelSetup'));
  });

  test(
    'PDF417 uses Zebra command boundaries and rejects impossible fields',
    () {
      const barcode = KoiLabelPdf417Element(
        x: 10,
        y: 20,
        data: 'HELLO',
        columns: 5,
        rows: 7,
        errorLevel: 0,
        rotation: 90,
      );
      expect(
        _lines(_render([barcode])),
        containsAllInOrder([
          'VBARCODE PDF-417 10 20 XD 2 YD 6 C 5 R 7 S 0\r\n',
          'HELLO\r\n',
          'ENDPDF\r\n',
          'FORM\r\n',
          'PRINT\r\n',
        ]),
      );
      for (final invalid in [
        barcode.copyWith(columns: 0),
        barcode.copyWith(rows: 91),
        barcode.copyWith(errorLevel: 9),
        barcode.copyWith(data: 'ENDPDF'),
      ]) {
        final result = _render([invalid]);
        expect(result.isValid, isFalse);
        expect(result.chunks, isEmpty);
      }
    },
  );

  test(
    'reports the CPCL text field that cannot use the selected code page',
    () {
      for (final (encoding, element) in <(Encoding, KoiLabelElement)>[
        (ascii, const KoiPositionedTextElement(x: 10, y: 10, text: '中')),
        (
          koiGbk,
          const KoiLabelBlockTextElement(
            x: 10,
            y: 10,
            width: 100,
            height: 60,
            text: 'ASCII\n🙂',
          ),
        ),
      ]) {
        final result = KoiCpclRenderer(textEncoding: encoding).render(
          KoiLabelDocument(elements: [_setup, element]),
        );
        expect(result.chunks, isEmpty);
        final diagnostic = result.diagnostics.single;
        expect(diagnostic.code, 'encoding');
        expect(diagnostic.path, 'elements[1]');
        expect(diagnostic.property, 'text');
      }
    },
  );

  test('validates each encoded TEXT line and its final command origin', () {
    KoiRenderResult render(KoiLabelElement element) =>
        const KoiCpclRenderer(textEncoding: utf8).render(
          KoiLabelDocument(elements: [_setup, element]),
        );
    final text = '中' * 2730;
    final accepted = render(
      KoiPositionedTextElement(x: 10, y: 20, text: '${text}A'),
    );
    expect(accepted.isValid, isTrue);
    expect(
      accepted.chunks,
      contains(equals(utf8.encode('TEXT GBUNSG24.CPF 0 10 20 ${text}A\r\n'))),
    );
    for (final (field, code) in <(KoiLabelElement, String)>[
      (
        KoiPositionedTextElement(x: 10, y: 20, text: '${text}AB'),
        'invalidText',
      ),
      (
        const KoiPositionedTextElement(x: 65536, y: 10, text: 'Row'),
        'invalidPosition',
      ),
      (
        const KoiLabelBlockTextElement(
          x: 10,
          y: 10,
          width: 48,
          height: 100,
          rotation: 180,
          text: 'Row1\nRow2',
        ),
        'invalidPosition',
      ),
    ]) {
      final rejected = render(field);
      expect(rejected.chunks, isEmpty);
      expect(rejected.diagnostics.single.code, code);
      expect(rejected.diagnostics.single.path, 'elements[1]');
    }
    final rotated = render(
      const KoiLabelBlockTextElement(
        x: 100,
        y: 100,
        width: 48,
        height: 60,
        rotation: 90,
        space: -2,
        text: 'Row1\r\nRow2',
      ),
    );
    expect(
      _lines(rotated),
      containsAllInOrder([
        'TEXT90 7 0 100 100 Row1\r\n',
        'TEXT90 7 0 122 100 Row2\r\n',
      ]),
    );
  });

  test('LINE and BOX map physical template sizes to native dot parameters', () {
    final output = _render(const [
      KoiLabelBoxElement(x: 30, y: 30, width: 120, height: 120),
      KoiLabelLineElement(x: 10, y: 20, width: 8, height: 1),
      KoiLabelLineElement(x: 10, y: 30, width: 1, height: 8),
      KoiLabelReverseElement(x: 10, y: 40, width: 1, height: 8),
      KoiLabelDiagonalElement(x: 10, y: 20, xEnd: 15, yEnd: 25, thickness: 3),
    ])..throwIfInvalid();
    expect(
      _lines(output),
      containsAllInOrder([
        'BOX 30 30 149 150 1\r\n',
        'LINE 10 20 17 20 0\r\n',
        'LINE 10 30 10 37 0\r\n',
        'INVERSE-LINE 10 40 10 47 0\r\n',
        'LINE 10 20 15 25 2\r\n',
      ]),
    );
    for (final shape in const <KoiLabelElement>[
      KoiLabelLineElement(x: 65535, y: 0, width: 2, height: 1),
      KoiLabelReverseElement(x: 0, y: 65535, width: 1, height: 2),
      KoiLabelBoxElement(x: 0, y: 65535, width: 1, height: 1),
      KoiLabelBoxElement(x: 0, y: 0, width: 1, height: 1, thickness: 0),
      KoiLabelDiagonalElement(x: 0, y: 0, xEnd: -1, yEnd: 1),
    ]) {
      final invalid = _render([shape]);
      expect(invalid.chunks, isEmpty);
      expect(invalid.diagnostics.single.code, 'invalidSize');
      expect(invalid.diagnostics.single.path, 'elements[1]');
    }
  });

  test('native fonts and SETMAG do not override later element sizes', () {
    final result = _render([
      const KoiPositionedTextElement(x: 0, y: 0, text: 'Text', xScale: 2),
      const KoiPositionedTextElement(
        x: 2,
        y: 3,
        text: 'Native',
        font: '0',
        fontSize: 3,
      ),
      const KoiPositionedTextElement(x: 4, y: 5, text: '中文'),
    ]);
    expect(
      _lines(result),
      containsAllInOrder([
        'SETMAG 0 0\r\n',
        'SETMAG 2 1\r\n',
        'TEXT 7 0 0 0 Text\r\n',
        'SETMAG 0 0\r\n',
        'TEXT 0 3 2 3 Native\r\n',
        String.fromCharCodes(koiGbk.encode('TEXT GBUNSG24.CPF 0 4 5 中文\r\n')),
      ]),
    );
    expect(
      _render([
        const KoiPositionedTextElement(x: 0, y: 0, text: 'A', fontSize: 48),
      ]).chunks,
      isEmpty,
    );
  });

  test('CG sends unescaped bitmap bytes with the same geometry as EG', () {
    final pixels = img.Image(width: 13, height: 2);
    img.fill(pixels, color: img.ColorRgb8(255, 255, 255));
    for (final (x, y) in [(0, 0), (8, 0), (4, 1), (6, 1), (12, 1)]) {
      pixels.setPixelRgb(x, y, 0, 0, 0);
    }
    final document = KoiLabelDocument(
      elements: [
        _setup,
        KoiLabelImageElement(x: 5, y: 7, imageBytes: img.encodePng(pixels)),
      ],
    );
    final legacy = const KoiCpclRenderer().render(document)..throwIfInvalid();
    final binary = const KoiCpclRenderer(
      useBinaryGraphics: true,
    ).render(document)..throwIfInvalid();
    expect(
      legacy.chunks,
      contains(equals(ascii.encode('EG 2 2 5 7 80800A08\r\n'))),
    );
    expect(
      binary.chunks,
      contains(
        equals([
          ...ascii.encode('CG 2 2 5 7 '),
          0x80,
          0x80,
          0x0a,
          0x08,
          0x0d,
          0x0a,
        ]),
      ),
    );
    expect(binary.chunks.last, ascii.encode('PRINT\r\n'));
    final tooWide = const KoiCpclRenderer(
      useBinaryGraphics: true,
      maxWidthDots: 20,
    ).render(document);
    expect(tooWide.chunks, isEmpty);
    expect(tooWide.diagnostics.single.code, 'imageBounds');
  });

  test('EG validates row byte count, page edge, and physical head width', () {
    KoiLabelImageElement image(int width, {int x = 0, int y = 0}) =>
        KoiLabelImageElement(
          x: x,
          y: y,
          imageBytes: img.encodePng(
            img.Image(width: width, height: 1),
          ),
        );

    final widePage = _setup.copyWith(widthMm: 1050);
    expect(
      _lines(_render([image(7992)], setup: widePage)),
      contains(startsWith('EG 999 1 0 0 ')),
    );
    final tooManyBytes = _render([image(7993)], setup: widePage);
    expect(tooManyBytes.chunks, isEmpty);
    expect(tooManyBytes.diagnostics.single.code, 'imageSize');

    final document = KoiLabelDocument(elements: [_setup, image(9, x: 296)]);
    final atEdge = const KoiCpclRenderer(maxImageWidthDots: 312)
        .render(document);
    expect(
      _lines(atEdge),
      containsAll([
        'PAGE-WIDTH 320\r\n',
        startsWith('EG 2 1 296 0 '),
      ]),
    );
    final tooWide = const KoiCpclRenderer(maxImageWidthDots: 311)
        .render(document);
    expect(tooWide.chunks, isEmpty);
    expect(tooWide.diagnostics.single.code, 'imageBounds');
    expect(_render([image(8, y: 240)]).chunks, isEmpty);
  });
}
