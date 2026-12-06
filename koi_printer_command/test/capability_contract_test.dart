import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

void main() {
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
        const KoiTsplRenderer(),
        const KoiLabelPdf417Element(x: 0, y: 0, data: 'A', errorLevel: 4),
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
        const KoiLabelPdf417Element(x: 0, y: 0, data: 'A', option: 'E2'),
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
