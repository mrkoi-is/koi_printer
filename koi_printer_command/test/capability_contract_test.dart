import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

void main() {
  test('ESC/POS Code 93 preserves counted ASCII and both checksums', () {
    const renderer = KoiEscPosRenderer();
    const element = KoiBarcodeElement(
      type: KoiBarcodeType.code93,
      data: '\x00a\x7f',
    );
    const document = KoiTicketDocument(elements: [element]);
    final exact = renderer.render(document, dotsPerLine: 222);
    expect(exact.diagnostics, isEmpty);
    expect(
      exact.chunks.expand((bytes) => bytes).join(','),
      contains('29,107,72,3,0,97,127'),
    );
    final clipped = renderer.render(document, dotsPerLine: 221);
    expect(clipped.chunks, isEmpty);
    expect(clipped.diagnostics.single.code, 'barcodeWidth');

    final runs = koiBinaryBarcodeRuns(
      KoiBarcodeType.code93,
      'Aa',
      narrow: 1,
      wide: 1,
    );
    final bits = runs.indexed
        .map((entry) => (entry.$1.isEven ? '1' : '0') * entry.$2)
        .join();
    expect(
      bits,
      '1010111101101010001001100101101010001110100101010010001010111101',
    );
  });

  test('rendered jobs retain immutable copies of their bytes and errors', () {
    final source = [1, 255];
    final diagnostics = <KoiDiagnostic>[];
    final result = KoiRenderResult(
      chunks: [source],
      layout: const KoiLayout(widthDots: 576, dpi: 203),
      diagnostics: diagnostics,
    );
    source[0] = 2;
    diagnostics.add(const KoiDiagnostic('other', 'Changed source'));
    expect(result.single, [1, 255]);
    expect(result.diagnostics, isEmpty);
    expect(() => result.length = 0, throwsUnsupportedError);
    expect(() => result[0] = [0], throwsUnsupportedError);
    expect(() => result.first[0] = 0, throwsUnsupportedError);

    final invalid = KoiRenderResult(
      chunks: const [],
      layout: result.layout,
      diagnostics: const [
        KoiDiagnostic(
          'invalidBarcode',
          'Invalid input',
          path: 'elements[1]',
          property: 'data',
        ),
      ],
    );
    expect(
      invalid.throwIfInvalid,
      throwsA(
        isA<FormatException>().having(
          (error) => error.message,
          'message',
          'invalidBarcode at elements[1].data: Invalid input',
        ),
      ),
    );
  });

  test('opts out of ESC/POS transmission for invalid widths and fields', () {
    const renderer = KoiEscPosRenderer();
    const text = KoiTicketDocument(elements: [KoiTextElement(text: 'OK')]);
    expect(
      renderer.render(text, dotsPerLine: 0).diagnostics.single.code,
      'invalidSize',
    );
    const pageLimits = KoiEscPosRenderer(
      capabilities: KoiEscPosCapabilities(
        codePageSlots: {
          KoiCodePage.gbk: 256,
        },
      ),
    );
    expect(pageLimits.render(text).diagnostics.single.code, 'invalidCodePage');

    for (final (field, code) in <(KoiTicketElement, String)>[
      (const KoiQrCodeElement(data: '', rawData: []), 'invalidQr'),
      (const KoiQrCodeElement(data: '', rawData: [-1]), 'invalidQr'),
      (const KoiTextRowElement(columns: []), 'invalidRatio'),
      (const KoiBarcodeElement(data: 'A', width: 7), 'invalidBarcode'),
      (const KoiBarcodeElement(data: '{B'), 'barcodeLength'),
      (
        const KoiBarcodeElement(type: KoiBarcodeType.upcA, data: '123'),
        'barcodeLength',
      ),
      (const KoiRawBytesElement([256]), 'invalidByte'),
    ]) {
      final malformed = renderer.render(KoiTicketDocument(elements: [field]));
      expect(malformed.chunks, isEmpty);
      expect(malformed.diagnostics.map((item) => item.code), contains(code));
      expect(
        malformed.diagnostics.map((item) => item.path),
        contains('elements[0]'),
      );
    }
  });

  test('device-supplied raster and cutter limits are enforced', () {
    const text = KoiTicketDocument(elements: [KoiTextElement(text: 'Sample')]);
    for (final capabilities in const [
      KoiEscPosCapabilities(maxRasterRows: 0),
      KoiEscPosCapabilities(maxImageWidthDots: -1),
    ]) {
      final output = KoiEscPosRenderer(capabilities: capabilities).render(text);
      expect(output.chunks, isEmpty);
      expect(output.diagnostics.single.code, 'invalidSize');
    }
    final output =
        const KoiEscPosRenderer(
          capabilities: KoiEscPosCapabilities(cutModes: {KoiCutMode.full}),
        ).render(
          const KoiTicketDocument(
            elements: [
              KoiTextElement(text: 'Cut test'),
              KoiCutElement(mode: KoiCutMode.partial),
            ],
          ),
        );
    expect(output.chunks, isEmpty);
    expect(output.diagnostics.single.property, 'mode');
  });

  test('label numeric and font fields report indexed protocol diagnoses', () {
    const setup = KoiLabelSetupElement(widthMm: 50, heightMm: 50);
    for (final (protocol, element, code)
        in const <(KoiCommandProtocol, KoiLabelElement, String)>[
          (
            KoiCommandProtocol.tspl,
            KoiLabelSetupElement(widthMm: 50, heightMm: 50, density: 16),
            'invalidParameter',
          ),
          (
            KoiCommandProtocol.tspl,
            KoiLabelBlockTextElement(
              x: 10,
              y: 10,
              width: 0,
              height: 60,
              text: 'A',
            ),
            'invalidParameter',
          ),
          (
            KoiCommandProtocol.tspl,
            KoiLabelPdf417Element(x: 10, y: 10, width: 0, data: 'A'),
            'invalidParameter',
          ),
          (
            KoiCommandProtocol.cpcl,
            KoiPositionedTextElement(
              x: 10,
              y: 10,
              text: 'A',
              font: 'CUSTOM.CSF',
            ),
            'unsupported',
          ),
          (
            KoiCommandProtocol.cpcl,
            KoiPositionedTextElement(x: 10, y: 10, text: 'A', fontSize: -1),
            'invalidTextSize',
          ),
          (
            KoiCommandProtocol.cpcl,
            KoiPositionedBarcodeElement(x: 10, y: 10, data: 'A', rotation: 180),
            'unsupported',
          ),
        ]) {
      final isSetup = element is KoiLabelSetupElement;
      final document = KoiLabelDocument(
        elements: [if (!isSetup) setup, element],
      );
      final renderer = switch (protocol) {
        KoiCommandProtocol.tspl => const KoiTsplRenderer(),
        _ => const KoiCpclRenderer(),
      };
      final output = renderer.render(document);
      expect(output.chunks, isEmpty);
      final path = isSetup ? 'elements[0]' : 'elements[1]';
      expect(
        output.diagnostics
            .where((item) => item.path == path)
            .map((item) => item.code),
        contains(code),
      );
    }
  });

  test('QR variants reject unsupported payload and encoding combinations', () {
    const renderer = KoiEscPosRenderer();
    for (final (element, code, property) in [
      (
        KoiQrCodeElement(data: '', rawData: List.filled(7090, 65)),
        'qrLength',
        'data',
      ),
      (
        KoiQrCodeElement(
          data: 'A' * 256,
          strategy: KoiQrRenderStrategy.original,
          size: KoiQrSize.size1,
        ),
        'unsupported',
        'data',
      ),
      (
        const KoiQrCodeElement(data: 'QR', strategy: KoiQrRenderStrategy.zk),
        'unsupported',
        'encoding',
      ),
      (
        const KoiQrCodeElement(
          data: '中',
          strategy: KoiQrRenderStrategy.img,
          encoding: KoiQrEncoding.gbk,
        ),
        'unsupported',
        'encoding',
      ),
      (
        const KoiQrCodeElement(
          data: 'A',
          rawData: [65],
          strategy: KoiQrRenderStrategy.img,
        ),
        'unsupported',
        'rawData',
      ),
    ]) {
      final output = renderer.render(KoiTicketDocument(elements: [element]));
      expect(output.chunks, isEmpty);
      expect(
        output.diagnostics.any(
          (item) =>
              item.code == code &&
              item.property == property &&
              item.path == 'elements[0]',
        ),
        isTrue,
        reason: output.diagnostics.join('\n'),
      );
    }
  });

  test('legacy 1D QR fallback applies barcode validation before emission', () {
    for (final element in [
      const KoiQrCodeElement(data: '中文', strategy: KoiQrRenderStrategy.barcode),
      const KoiQrCodeElement(
        data: '{Babc',
        strategy: KoiQrRenderStrategy.barcode,
      ),
      KoiQrCodeElement(data: 'A' * 254, strategy: KoiQrRenderStrategy.barcode),
      const KoiQrCodeElement(
        data: 'ABC',
        strategy: KoiQrRenderStrategy.barcode,
        correction: KoiQrCorrection.high,
      ),
    ]) {
      final output = const KoiEscPosRenderer().render(
        KoiTicketDocument(elements: [element]),
      );
      expect(output.isValid, isFalse);
      expect(output.chunks, isEmpty);
    }
    final output = const KoiEscPosRenderer().render(
      KoiTicketDocument(
        elements: [
          KoiQrCodeElement(
            data: 'A' * 253,
            strategy: KoiQrRenderStrategy.barcode,
          ),
        ],
      ),
      dotsPerLine: 5676, // Exact 253-character Code B width with quiet zones.
    );
    expect(output.isValid, isTrue);
    expect(
      output.expand((c) => c).every((byte) => byte >= 0 && byte <= 255),
      isTrue,
    );
  });
  test('render result rejects empty and invalid custom renderer output', () {
    const layout = KoiLayout(widthDots: 576, dpi: 203);
    final empty = KoiRenderResult(chunks: [<int>[]], layout: layout);
    expect(empty.isValid, isFalse);
    expect(empty.chunks, isEmpty);
    expect(empty.diagnostics.single.code, 'emptyOutput');
    final invalid = KoiRenderResult(
      chunks: [
        [-1, 256],
      ],
      layout: layout,
    );
    expect(invalid.isValid, isFalse);
    expect(invalid.chunks, isEmpty);
    expect(invalid.diagnostics.single.code, 'invalidByte');
    final error = KoiRenderResult(
      chunks: [
        [1],
      ],
      layout: layout,
      diagnostics: [const KoiDiagnostic('custom', 'Rejected')],
    );
    expect(error.chunks, isEmpty);
  });
  test(
    'barcode symbol contracts reject invalid start/stop, length and dialects',
    () {
      for (final element in [
        const KoiBarcodeElement(data: '123', type: KoiBarcodeType.codabar),
        const KoiBarcodeElement(data: 'A12~B', type: KoiBarcodeType.codabar),
        const KoiBarcodeElement(data: '{Cxyz'),
        const KoiBarcodeElement(data: '{Aabc'),
      ]) {
        final output = const KoiEscPosRenderer().render(
          KoiTicketDocument(elements: [element]),
        );
        expect(output.isValid, isFalse);
        expect(output.chunks, isEmpty);
      }
      final valid = const KoiEscPosRenderer().render(
        const KoiTicketDocument(
          elements: [
            KoiBarcodeElement(data: 'A123B', type: KoiBarcodeType.codabar),
            KoiBarcodeElement(data: '{BABC123'),
          ],
        ),
      );
      expect(valid.isValid, isTrue);
      for (final element in [
        const KoiPositionedBarcodeElement(
          x: 0,
          y: 0,
          data: '123',
          type: 'EAN13',
        ),
        const KoiPositionedBarcodeElement(
          x: 0,
          y: 0,
          data: '123',
          type: 'I2OF5',
        ),
        const KoiPositionedBarcodeElement(x: 0, y: 0, data: 'bad~', type: '39'),
        const KoiPositionedBarcodeElement(
          x: 0,
          y: 0,
          data: '123',
          type: 'CODABAR',
        ),
      ]) {
        final output = const KoiTsplRenderer().render(
          KoiLabelDocument(
            elements: [
              const KoiLabelSetupElement(widthMm: 40, heightMm: 30),
              element,
            ],
          ),
        );
        expect(output.chunks, isEmpty);
        expect(output.diagnostics.first.path, 'elements[1]');
      }
    },
  );
  test('ESC/POS rejects control characters in ordinary text before layout', () {
    for (final code in [...List.generate(32, (i) => i), 127]) {
      final control = String.fromCharCode(code);
      for (final (element, property) in <(KoiTicketElement, String)>[
        if (code != 10) (KoiTextElement(text: 'A${control}B'), 'text'),
        (
          KoiTextRowElement(
            columns: [
              const KoiTextColumn(text: 'first'),
              KoiTextColumn(text: '${'x' * 80}$control'),
            ],
          ),
          'columns[1].text',
        ),
        (KoiDividerElement(char: control), 'char'),
      ]) {
        final result = const KoiEscPosRenderer().render(
          KoiTicketDocument(
            elements: [
              const KoiTextElement(text: 'valid'),
              element,
            ],
          ),
        );
        expect(result.chunks, isEmpty, reason: 'code $code in $property');
        final diagnostic = result.diagnostics.single;
        expect(diagnostic.code, 'invalidText');
        expect(diagnostic.path, 'elements[1]');
        expect(diagnostic.property, property);
      }
    }
  });
  test('ESC/POS keeps text line breaks and explicitly supplied raw bytes', () {
    final result = const KoiEscPosRenderer().render(
      const KoiTicketDocument(
        elements: [
          KoiTextElement(text: 'A\nB\r\nC'),
          KoiRawBytesElement([0x1b, 0x40, 0x1d, 0x56, 0x30]),
        ],
      ),
    )..throwIfInvalid();
    final output = String.fromCharCodes(result.expand((chunk) => chunk));
    expect(output, contains('A\nB\r\nC'));
    expect(output, endsWith('\x1b@\x1dV0'));
  });
  test('TSPL counts spacing between lines only and clips excess rows', () {
    for (final (height, scale, rotation, second) in [
      (50, 1, 0, '100,46'),
      (98, 2, 90, '50,20'),
    ]) {
      final result = const KoiTsplRenderer().render(
        KoiLabelDocument(
          elements: [
            const KoiLabelSetupElement(widthMm: 40, heightMm: 30),
            KoiLabelBlockTextElement(
              x: 100,
              y: 20,
              width: 60,
              height: height,
              text: 'A\nB\nC',
              yScale: scale,
              rotation: rotation,
              space: 2,
            ),
          ],
        ),
      )..throwIfInvalid();
      final blocks = result.chunks
          .map(String.fromCharCodes)
          .where((line) => line.startsWith('BLOCK '))
          .toList();
      expect(blocks, hasLength(2));
      expect(blocks.first, endsWith('"A"\r\n'));
      expect(blocks.last, startsWith('BLOCK $second,60,${24 * scale},'));
      expect(blocks.last, endsWith('"B"\r\n'));
    }
  });
  test('multiline block text creates closed parameter lines in TSPL', () {
    final result = const KoiTsplRenderer().render(
      const KoiLabelDocument(
        elements: [
          KoiLabelSetupElement(widthMm: 40, heightMm: 30),
          KoiLabelBlockTextElement(
            x: 10,
            y: 20,
            width: 60,
            height: 120,
            text: 'ABCDE\nPRINT',
          ),
        ],
      ),
    )..throwIfInvalid();
    final bytes = result.expand((c) => c).toList();
    final output = String.fromCharCodes(bytes);
    expect(output, contains('BLOCK 10,20,60,24'));
    expect(output, contains('BLOCK 10,44,60,24'));
    expect(output.split('\r\n').where((line) => line == 'PRINT'), isEmpty);
    expect(KoiLayoutPlanner.blockLines('AB中文C', 48, 1), ['AB中', '文C']);
    expect(() => KoiLayoutPlanner.blockLines('x', 0, 1), throwsFormatException);
  });
  test('unrepresentable native properties fail before emitting any bytes', () {
    for (final (renderer, element) in <(KoiCommandRenderer, KoiLabelElement)>[
      (
        const KoiTsplRenderer(),
        const KoiPositionedTextElement(x: 0, y: 0, text: 'A', bold: true),
      ),
      (
        const KoiTsplRenderer(),
        const KoiPositionedTextElement(x: 0, y: 0, text: 'A', fontSize: 48),
      ),
      (
        const KoiCpclRenderer(),
        const KoiLabelBlockTextElement(
          x: 0,
          y: 0,
          width: 100,
          height: 100,
          text: 'A',
          align: 1,
        ),
      ),
      (
        const KoiCpclRenderer(),
        const KoiLabelBlockTextElement(
          x: 0,
          y: 0,
          width: 100,
          height: 100,
          text: 'A',
          fit: 1,
        ),
      ),
      (const KoiCpclRenderer(), const KoiLabelPrintElement(sets: 2)),
      (const KoiCpclRenderer(), const KoiLabelBeepElement(level: 2)),
      (
        const KoiCpclRenderer(),
        const KoiLabelPdf417Element(x: 0, y: 0, data: 'A', width: 300),
      ),
      (
        const KoiCpclRenderer(),
        const KoiLabelPdf417Element(x: 0, y: 0, data: 'A', rotation: 180),
      ),
    ]) {
      final result = renderer.render(
        KoiLabelDocument(
          elements: [
            const KoiLabelSetupElement(widthMm: 40, heightMm: 30),
            element,
          ],
        ),
      );
      expect(result.chunks, isEmpty, reason: '$element');
      expect(result.diagnostics.first.code, 'unsupported');
      expect(result.diagnostics.first.path, 'elements[1]');
      expect(result.diagnostics.first.property, isNotEmpty);
    }
    for (final setup in [
      const KoiLabelSetupElement(
        widthMm: 40,
        heightMm: 30,
        direction: KoiLabelDirection.backward,
      ),
      const KoiLabelSetupElement(widthMm: 40, heightMm: 30, referenceX: 1),
      const KoiLabelSetupElement(
        widthMm: 40,
        heightMm: 30,
        paperType: KoiLabelPaperType.blackMark,
      ),
      const KoiLabelSetupElement(
        widthMm: 40,
        heightMm: 30,
        paperType: KoiLabelPaperType.continuous,
      ),
    ]) {
      final result = const KoiCpclRenderer().render(
        KoiLabelDocument(elements: [setup]),
      );
      expect(result.chunks, isEmpty);
      expect(result.diagnostics.first.code, 'unsupported');
    }
  });

  test('CPCL and TSPL setup values follow the native command ranges', () {
    const setup = KoiLabelSetupElement(widthMm: 80, heightMm: 50);
    KoiRenderResult render(
      KoiCommandRenderer renderer,
      KoiLabelSetupElement s,
    ) => renderer.render(
      KoiLabelDocument(elements: [s, const KoiLabelPrintElement()]),
    );
    const cpcl = KoiCpclRenderer();
    for (final (tone, speed) in [(-100, 0.0), (200, 5.0), (-25, 3.0)]) {
      final result = render(
        cpcl,
        setup.copyWith(density: tone, speed: speed, codepage: 'ASCII'),
      )..throwIfInvalid();
      expect(
        result.chunks.map(String.fromCharCodes),
        containsAllInOrder([
          'ENCODING ASCII\r\n',
          'SPEED ${speed.toInt()}\r\n',
          'TONE $tone\r\n',
        ]),
      );
    }
    for (final value in [double.nan, double.infinity, -1.0, 2.5, 6.0]) {
      final invalid = render(cpcl, setup.copyWith(speed: value));
      expect(invalid.chunks, isEmpty);
      expect(invalid.diagnostics.single.property, 'speed');
    }
    for (final value in [-101, 201]) {
      final invalid = render(cpcl, setup.copyWith(density: value));
      expect(invalid.chunks, isEmpty);
      expect(invalid.diagnostics.single.property, 'density');
    }
    final unknown = render(cpcl, setup.copyWith(codepage: '1252'));
    expect(unknown.diagnostics.single.code, 'invalidCodePage');
    expect(unknown.diagnostics.single.property, 'codepage');
    expect(unknown.chunks, isEmpty);

    const tspl = KoiTsplRenderer();
    final manualSpeed = render(
      tspl,
      setup.copyWith(speed: 3.5, codepage: 'ASCII'),
    );
    expect(
      manualSpeed.chunks.map(String.fromCharCodes),
      containsAllInOrder([
        'SPEED 3.5\r\n',
        'CODEPAGE 437\r\n',
      ]),
    );
    for (final (settings, field) in [
      (setup.copyWith(speed: 4.5), 'speed'),
      (setup.copyWith(speed: 19.0), 'speed'),
      (setup.copyWith(referenceX: -1), 'reference'),
      (setup.copyWith(referenceY: 65536), 'reference'),
      (setup.copyWith(gapMm: -1), 'paperType'),
      (
        setup.copyWith(paperType: KoiLabelPaperType.blackMark, blackMarkMm: -1),
        'paperType',
      ),
    ]) {
      final invalid = render(tspl, settings);
      expect(invalid.chunks, isEmpty);
      expect(invalid.diagnostics.single.property, field);
    }
  });
  test(
    'ordinary label parameters cannot inject commands or invalid symbols',
    () {
      for (final element in <KoiLabelElement>[
        const KoiPositionedTextElement(
          x: 0,
          y: 0,
          text: 'A',
          font: '0"\nPRINT',
        ),
        const KoiPositionedTextElement(x: 0, y: 0, text: 'A', rotation: 45),
        const KoiLabelBlockTextElement(
          x: 0,
          y: 0,
          width: 100,
          height: 100,
          text: 'A',
          xScale: 0,
        ),
        const KoiPositionedBarcodeElement(
          x: 0,
          y: 0,
          data: 'abc',
          type: 'EAN13',
        ),
        const KoiPositionedBarcodeElement(x: 0, y: 0, data: 'A', height: 0),
        const KoiPositionedBarcodeElement(
          x: 0,
          y: 0,
          data: 'A',
          type: 'UNKNOWN',
        ),
        const KoiPositionedQrCodeElement(x: 0, y: 0, data: 'A', eccLevel: 'X'),
        const KoiLabelPdf417Element(x: 0, y: 0, data: 'A', errorLevel: 9),
        const KoiLabelPdf417Element(x: 0, y: 0, data: 'A', option: 'E2\nPRINT'),
      ]) {
        final result = const KoiTsplRenderer().render(
          KoiLabelDocument(
            elements: [
              const KoiLabelSetupElement(widthMm: 40, heightMm: 30),
              element,
            ],
          ),
        );
        expect(result.isValid, isFalse, reason: '$element');
        expect(result.chunks, isEmpty);
      }
    },
  );
}
