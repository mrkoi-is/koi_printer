import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';
import 'package:zxing2/qrcode.dart' as zxing;

void main() {
  Uint8List image(int width, int height, {int gray = 100}) {
    final source = img.Image(width: width, height: height);
    img.fill(source, color: img.ColorRgb8(gray, gray, gray));
    return Uint8List.fromList(img.encodePng(source));
  }

  test(
    'v2 preserves image processing and cut parameters including print bytes',
    () {
      final png = image(8, 1);
      final before = KoiTicketDocument(
        elements: [
          KoiTicketImageElement(
            imageBytes: png,
            threshold: 50,
            ditherMode: KoiImageDitherMode.floydSteinberg,
          ),
          const KoiCutElement(feedLines: 0),
        ],
      );
      final after =
          koiPrintDocumentFromJson(before.toJson()) as KoiTicketDocument;
      expect((after.elements.first as KoiTicketImageElement).threshold, 50);
      expect(
        (after.elements.first as KoiTicketImageElement).ditherMode,
        KoiImageDitherMode.floydSteinberg,
      );
      expect((after.elements.last as KoiCutElement).feedLines, 0);
      expect(
        const KoiEscPosRenderer().render(after).chunks,
        const KoiEscPosRenderer().render(before).chunks,
      );
      final label = KoiLabelDocument(
        elements: [
          const KoiLabelSetupElement(widthMm: 60, heightMm: 40),
          KoiLabelImageElement(x: 0, y: 0, imageBytes: png, threshold: 50),
          const KoiLabelPrintElement(),
        ],
      );
      final restored =
          koiPrintDocumentFromJson(label.toJson()) as KoiLabelDocument;
      expect((restored.elements[1] as KoiLabelImageElement).threshold, 50);
      expect(
        const KoiTsplRenderer().render(restored).chunks,
        const KoiTsplRenderer().render(label).chunks,
      );
    },
  );
  test(
    'GBK renderer uses reference GBK bytes for non-ASCII Latin characters',
    () {
      final result = const KoiEscPosRenderer().render(
        const KoiTicketDocument(elements: [KoiTextElement(text: 'é×°ü')]),
      );
      expect(result.isValid, isTrue);
      // Python standard-library GBK reference: é × ° ü.
      expect(
        result.chunks.expand((c) => c).join(','),
        contains('168,166,161,193,161,227,168,185'),
      );
    },
  );
  test('column capacity follows the selected text encoding', () {
    const row = KoiTextRowElement(
      columns: [KoiTextColumn(text: 'éé')],
    );
    expect(KoiLayoutPlanner.columns(row, 24), ['é']);
    expect(KoiLayoutPlanner.columns(row, 24, codePage: KoiCodePage.pc437), [
      'éé',
    ]);
  });
  test('image QR supports UTF-8 Chinese and survives independent decode', () {
    final result = const KoiEscPosRenderer().render(
      const KoiTicketDocument(
        elements: [
          KoiQrCodeElement(data: '中文', strategy: KoiQrRenderStrategy.img),
        ],
      ),
    );
    expect(result.isValid, isTrue, reason: result.diagnostics.toString());
    expect(result.chunks, isNotEmpty);
    expect(KoiLayoutPlanner.qrModules('中文'), greaterThan(0));
    // Decode the actual raster with a separate QR reader.
    final bytes = result.chunks.expand((c) => c).toList();
    var start = -1;
    for (var i = 0; i < bytes.length - 3; i++) {
      if (bytes[i] == 29 && bytes[i + 1] == 118 && bytes[i + 2] == 48) {
        start = i;
        break;
      }
    }
    expect(start, greaterThanOrEqualTo(0));
    final wBytes = bytes[start + 4] + 256 * bytes[start + 5];
    final height = bytes[start + 6] + 256 * bytes[start + 7];
    final pixels = Int32List(wBytes * 8 * height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < wBytes * 8; x++) {
        final bit = bytes[start + 8 + y * wBytes + x ~/ 8] & (128 >> (x % 8));
        pixels[y * wBytes * 8 + x] = bit == 0 ? 0xffffffff : 0xff000000;
      }
    }
    final bitmap = zxing.BinaryBitmap(
      zxing.HybridBinarizer(
        zxing.RGBLuminanceSource(wBytes * 8, height, pixels),
      ),
    );
    final decoded = zxing.QRCodeReader().decode(bitmap);
    // zxing2 0.2.4 exposes signed Int8List segments; normalize octets before
    // standard UTF-8 decoding rather than trusting its lossy text convenience.
    final segments =
        decoded.resultMetadata[zxing.ResultMetadataType.byteSegments]! as List;
    final octets = segments
        .cast<List<int>>()
        .expand((b) => b)
        .map((b) => b & 255)
        .toList();
    expect(octets, [228, 184, 173, 230, 150, 135]);
    expect(utf8.decode(octets), '中文');
  });
  test(
    'native QR rejects capacity and printable-width overflow before encoding',
    () {
      for (final data in ['a' * 3000, 'a' * 200]) {
        final result = const KoiEscPosRenderer().render(
          KoiTicketDocument(
            paperSize: KoiPaperSize.mm58,
            elements: [KoiQrCodeElement(data: data, size: KoiQrSize.size8)],
          ),
        );
        expect(result.isValid, isFalse);
        expect(result.chunks, isEmpty);
        expect(
          result.diagnostics.any(
            (d) => d.property == 'data' || d.code == 'qrWidth',
          ),
          isTrue,
        );
      }
    },
  );
  test('protocol boundaries reject overflow instead of truncating to zero', () {
    for (final n in [-1, 256]) {
      final result = const KoiEscPosRenderer().render(
        KoiTicketDocument(
          elements: [
            KoiSpacerElement(lines: n),
            KoiCutElement(feedLines: n),
          ],
        ),
      );
      expect(result.isValid, isFalse);
      expect(result.chunks, isEmpty);
    }
    final valid = const KoiEscPosRenderer().render(
      const KoiTicketDocument(
        elements: [KoiSpacerElement(lines: 255), KoiCutElement(feedLines: 255)],
      ),
    );
    expect(valid.isValid, isTrue);
    expect(valid.chunks.expand((c) => c).join(','), contains('27,100,255'));
    final badImage = const KoiEscPosRenderer().render(
      KoiTicketDocument(
        elements: [
          KoiTicketImageElement(
            imageBytes: image(65536, 1),
            width: 65536,
            renderMode: KoiImageRenderMode.graphics,
          ),
        ],
      ),
    );
    expect(badImage.isValid, isFalse);
    expect(badImage.chunks, isEmpty);
  });
}
