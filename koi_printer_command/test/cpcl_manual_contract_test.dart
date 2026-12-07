import 'dart:convert';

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
}
