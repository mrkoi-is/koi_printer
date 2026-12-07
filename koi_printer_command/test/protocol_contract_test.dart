import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

Uint8List png(int width, int height, {int gray = 0, int alpha = 255}) {
  final image = img.Image(width: width, height: height, numChannels: 4);
  img.fill(image, color: img.ColorRgba8(gray, gray, gray, alpha));
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  test(
    'job QR override outranks element strategy; profile defaults do not',
    () {
      const document = KoiTicketDocument(
        elements: [
          KoiQrCodeElement(data: 'QR', strategy: KoiQrRenderStrategy.img),
        ],
      );
      const renderer = KoiEscPosRenderer();
      final job = renderer.render(
        document,
        qrStrategy: KoiQrRenderStrategy.normal,
      );
      final profile = renderer.render(
        document,
        context: const KoiRenderContext(qrStrategy: KoiQrRenderStrategy.normal),
      );
      job.throwIfInvalid();
      profile.throwIfInvalid();
      expect(job.expand((c) => c).join(','), contains('29,40,107'));
      expect(profile.expand((c) => c).join(','), contains('29,118,48'));
    },
  );
  test('label advertised CP437 encodes text as CP437 rather than GBK', () {
    final result = const KoiTsplRenderer().render(
      const KoiLabelDocument(
        elements: [
          KoiLabelSetupElement(widthMm: 40, heightMm: 30, codepage: '437'),
          KoiPositionedTextElement(x: 0, y: 0, text: 'é'),
        ],
      ),
    )..throwIfInvalid();
    final text = result.chunks.singleWhere(
      (chunk) => latin1.decode(chunk).startsWith('TEXT '),
    );
    expect(text, contains(0x82));
  });

  for (final width in [1, 8, 9, 16, 576]) {
    test('CMD-01 independent GS(L decoder validates $width dot image', () {
      final result = const KoiEscPosRenderer().render(
        KoiTicketDocument(
          elements: [
            KoiTicketImageElement(
              imageBytes: png(width, 3),
              renderMode: KoiImageRenderMode.graphics,
            ),
          ],
        ),
      )..throwIfInvalid();
      final bytes = result.expand((c) => c).toList();
      final i = bytes.indexOf(0x4c) - 2;
      final size = bytes[i + 3] + bytes[i + 4] * 256;
      expect(bytes[i + 11] + bytes[i + 12] * 256, width);
      expect(bytes[i + 13] + bytes[i + 14] * 256, 3);
      expect(size, 10 + ((width + 7) ~/ 8) * 3);
      expect(bytes.skip(i + 15).take(size - 10).length, size - 10);
    });
  }
  test('CMD-01 large graphics split on scanline boundaries with '
      'valid 16-bit lengths', () {
    final result = const KoiEscPosRenderer().render(
      KoiTicketDocument(
        elements: [
          KoiTicketImageElement(
            imageBytes: png(576, 1000),
            renderMode: KoiImageRenderMode.graphics,
          ),
        ],
      ),
    )..throwIfInvalid();
    final bytes = result.expand((c) => c).toList();
    var rows = 0;
    var blocks = 0;
    for (var i = 0; i + 15 < bytes.length; i++) {
      if (bytes[i] == 29 &&
          bytes[i + 1] == 40 &&
          bytes[i + 2] == 76 &&
          bytes[i + 6] == 112) {
        final n = bytes[i + 3] + 256 * bytes[i + 4];
        final height = bytes[i + 13] + 256 * bytes[i + 14];
        expect(n, 10 + 72 * height);
        rows += height;
        blocks++;
        i += n + 4;
      }
    }
    expect(rows, 1000);
    expect(blocks, 2);
  });
  test('CMD-04 raw QR bytes and UTF8 text are retained exactly', () {
    for (final element in [
      const KoiQrCodeElement(data: '运单123'),
      const KoiQrCodeElement(data: '', rawData: [0, 128, 255]),
    ]) {
      final result = const KoiEscPosRenderer().render(
        KoiTicketDocument(elements: [element]),
      )..throwIfInvalid();
      final bytes = result.expand((c) => c).toList();
      final data = element.rawData ?? utf8.encode(element.data);
      expect(bytes.join(','), contains(data.join(',')));
    }
  });
  test('CMD-04 text code page encoder emits actual CP437 bytes', () {
    final result = const KoiEscPosRenderer().render(
      const KoiTicketDocument(
        codePage: KoiCodePage.pc437,
        elements: [KoiTextElement(text: 'é')],
      ),
    )..throwIfInvalid();
    expect(result.expand((c) => c), contains(0x82));
  });
  test('CMD-09 all protocols composite transparent pixels on white '
      'and honor dithering', () {
    final source = png(8, 1, alpha: 0);
    for (final renderer in [const KoiTsplRenderer(), const KoiCpclRenderer()]) {
      final result = renderer.render(
        KoiLabelDocument(
          elements: [
            const KoiLabelSetupElement(widthMm: 40, heightMm: 30),
            KoiLabelImageElement(x: 0, y: 0, imageBytes: source),
          ],
        ),
      )..throwIfInvalid();
      final command = renderer.protocol == KoiCommandProtocol.cpcl
          ? 'EG '
          : 'BITMAP ';
      final payload = result.chunks.singleWhere(
        (chunk) => latin1.decode(chunk).startsWith(command),
      );
      if (renderer.protocol == KoiCommandProtocol.cpcl) {
        expect(ascii.decode(payload), endsWith('00\r\n'));
      } else {
        expect(payload[payload.length - 3], 0xff);
      }
    }
    final preview = koiPreviewImageData(png(8, 1), width: 16);
    expect(preview.widthDots, 8);
    expect(preview.heightDots, 1);
    expect(ByteData.sublistView(preview.bytes).getUint32(16), 8);
    expect(
      ByteData.sublistView(koiPreviewImageBytes(png(8, 1))).getUint32(20),
      1,
    );
    final low = koiNormalizeImage(png(8, 1, gray: 100), threshold: 50);
    final high = koiNormalizeImage(png(8, 1, gray: 100), threshold: 150);
    expect(low.getPixel(0, 0).r, 255);
    expect(high.getPixel(0, 0).r, 0);
  });
  test('CMD-05/06/08 invalid input reports location and emits no bytes', () {
    final results = [
      const KoiEscPosRenderer().render(
        const KoiTicketDocument(
          elements: [KoiBarcodeElement(data: 'BAD', type: KoiBarcodeType.itf)],
        ),
      ),
      const KoiTsplRenderer().render(
        const KoiLabelDocument(
          elements: [
            KoiLabelSetupElement(widthMm: 40, heightMm: 30),
            KoiPositionedTextElement(x: 0, y: 0, text: 'A\r\nPRINT 9'),
          ],
        ),
      ),
      const KoiCpclRenderer().render(
        const KoiLabelDocument(
          elements: [
            KoiLabelSetupElement(widthMm: 40, heightMm: 30),
            KoiLabelCircleElement(x: 0, y: 0, diameter: 20),
          ],
        ),
      ),
    ];
    for (final result in results) {
      expect(result.isValid, isFalse);
      expect(result.chunks, isEmpty);
      expect(result.diagnostics.first.path, startsWith('elements['));
    }
  });
}

// Additional public-API invariants are registered through this top-level suite.
