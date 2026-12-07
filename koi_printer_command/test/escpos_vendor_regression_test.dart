import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

const _renderer = KoiEscPosRenderer();
const _qrPrefix = [0x1d, 0x28, 0x6b, 3, 0, 0x31];

void main() {
  test('native and chunked QR issue print without a size response request', () {
    for (final strategy in [
      KoiQrRenderStrategy.normal,
      KoiQrRenderStrategy.legend,
    ]) {
      final output = _renderer.render(
        KoiTicketDocument(
          paperSize: KoiPaperSize.mm58,
          elements: [
            const KoiLeftMarginElement(dots: 12),
            KoiQrCodeElement(data: 'ABC', strategy: strategy),
          ],
        ),
      );
      expect(output.isValid, isTrue, reason: output.diagnostics.join('\n'));
      final bytes = output.chunks.expand((chunk) => chunk).toList();
      final printAt = _indexOf(bytes, [..._qrPrefix, 0x51, 0x30]);
      expect(printAt, greaterThanOrEqualTo(0));
      expect(_indexOf(bytes, [..._qrPrefix, 0x52, 0x30]), -1);
      // 24-dot inset per side with the caller's existing 12-dot margin.
      expect(
        _indexOf(bytes, [0x1d, 0x4c, 36, 0, 0x1d, 0x57, 68, 1]),
        inInclusiveRange(0, printAt - 1),
      );
      expect(
        _indexOf(bytes, [0x1d, 0x4c, 12, 0, 0x1d, 0x57, 116, 1]),
        greaterThan(printAt),
      );
      final verticalFeed = [0x1b, 0x4a, 24];
      expect(_indexOf(bytes, verticalFeed), inInclusiveRange(0, printAt - 1));
      expect(_indexOf(bytes.sublist(printAt), verticalFeed), greaterThan(0));
    }
  });

  test('QR requires four-module quiet zones and raster byte alignment', () {
    const native = KoiTicketDocument(
      elements: [KoiQrCodeElement(data: 'ABC', size: KoiQrSize.size8)],
    );
    // Version 1 (21 modules) plus four modules on each side at eight dots.
    expect(_renderer.render(native, dotsPerLine: 232).isValid, isTrue);
    final narrow = _renderer.render(native, dotsPerLine: 231);
    expect(narrow.chunks, isEmpty);
    expect(narrow.diagnostics.single.code, 'qrWidth');
    final margin = _renderer.render(
      const KoiTicketDocument(
        elements: [
          KoiLeftMarginElement(dots: 1),
          KoiQrCodeElement(data: 'ABC', size: KoiQrSize.size8),
        ],
      ),
      dotsPerLine: 232,
    );
    expect(margin.diagnostics.single.code, 'qrWidth');

    const raster = KoiTicketDocument(
      elements: [
        KoiQrCodeElement(
          data: 'ABC',
          size: KoiQrSize.size1,
          strategy: KoiQrRenderStrategy.img,
        ),
      ],
    );
    expect(_renderer.render(raster, dotsPerLine: 31).isValid, isFalse);
    final output = _renderer.render(raster, dotsPerLine: 32);
    expect(output.isValid, isTrue, reason: output.diagnostics.join('\n'));
    final bytes = output.chunks.single;
    final header = _indexOf(bytes, [0x1d, 0x76, 0x30, 0, 4, 0, 29, 0]);
    expect(header, greaterThanOrEqualTo(0));
    final image = bytes.sublist(header + 8);
    const quietRowsBytes = 4 * 4;
    expect(image.take(quietRowsBytes), everyElement(0));
    expect(image.skip(image.length - quietRowsBytes), everyElement(0));
    for (var row = 0; row < 29; row++) {
      expect(image[row * 4] & 0xf0, 0);
      expect(image[row * 4 + 3] & 0x7f, 0);
    }
  });

  test('Code 128 B width includes start, checksum, stop, and quiet zones', () {
    const doc = KoiTicketDocument(
      elements: [
        KoiBarcodeElement(data: '{Babcdefghijklmnopqrst'),
      ],
    );
    // 255 printed modules and two 10-module quiet zones, each two dots wide.
    final output = _renderer.render(doc, dotsPerLine: 549);
    expect(output.chunks, isEmpty);
    expect(output.diagnostics.single.code, 'barcodeWidth');
    expect(_renderer.render(doc, dotsPerLine: 550).isValid, isTrue);

    final fallback = _renderer.render(
      const KoiTicketDocument(
        paperSize: KoiPaperSize.mm58,
        elements: [
          KoiQrCodeElement(
            data: 'abcdefghijklmnopqrst',
            strategy: KoiQrRenderStrategy.barcode,
          ),
        ],
      ),
    );
    expect(fallback.chunks, isEmpty);
    expect(fallback.diagnostics.single.code, 'barcodeWidth');
  });

  test('UPC-E accepts expanded TP805 data and validates the leading NSC', () {
    KoiRenderResult upce(String data) => _renderer.render(
      KoiTicketDocument(
        elements: [KoiBarcodeElement(type: KoiBarcodeType.upcE, data: data)],
      ),
    );
    for (final data in [
      '123450',
      '0123450',
      '01234505',
      '01200000345',
      '012000003455',
    ]) {
      final output = upce(data);
      expect(output.isValid, isTrue, reason: '$data ${output.diagnostics}');
      expect(
        _indexOf(output.chunks.single, [
          0x1d,
          0x6b,
          66,
          data.length,
          ...data.codeUnits,
        ]),
        greaterThanOrEqualTo(0),
      );
    }
    for (final data in ['1234567', '11200000345', '01234500000']) {
      final output = upce(data);
      expect(output.chunks, isEmpty, reason: data);
      expect(output.diagnostics.single.code, 'barcodeCharacters');
    }
  });

  test('DLE EOT validates framing separately from parsing each status bit', () {
    final recoverable = KoiEscPosStatusQuery.parseErrorStatus(0x16);
    expect(KoiEscPosStatusQuery.isStatusResponse([0x16]), isTrue);
    expect(recoverable.recoverableError, isTrue);
    expect(recoverable.cutterError, isFalse);
    expect(recoverable.unrecoverableError, isFalse);
    expect(recoverable.autoRecoverableError, isFalse);
    for (final invalid in <List<int>>[
      [],
      [0xff],
      [0x12, 0x16],
      [-238],
      [0x112],
    ]) {
      expect(KoiEscPosStatusQuery.isStatusResponse(invalid), isFalse);
    }
  });
}

int _indexOf(List<int> bytes, List<int> wanted) {
  for (var offset = 0; offset <= bytes.length - wanted.length; offset++) {
    if (wanted.asMap().entries.every(
      (entry) => bytes[offset + entry.key] == entry.value,
    )) {
      return offset;
    }
  }
  return -1;
}
