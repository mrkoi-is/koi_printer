import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:koi_printer/koi_printer.dart';

void main() {
  test('all 65536 gray/threshold pairs agree on paper and wire', () {
    final image = img.Image(width: 256, height: 1);
    for (final pixel in image) {
      pixel.setRgb(pixel.x, pixel.x, pixel.x);
    }
    final png = img.encodePng(image);
    for (var t = 0; t <= 255; t++) {
      final normalized = img.decodePng(
        koiPreviewImageBytes(png, threshold: t),
      )!;
      final doc = KoiTicketDocument(
        elements: [
          KoiTicketImageElement(
            imageBytes: png,
            renderMode: KoiImageRenderMode.raster,
            threshold: t,
          ),
        ],
      );
      final output = KoiEscPosRenderer().render(doc).chunks.single;
      final expected = <int>[
        27,
        64,
        27,
        116,
        255,
        27,
        97,
        1,
        29,
        118,
        48,
        0,
        32,
        0,
        1,
        0,
      ];
      for (var i = 0; i < 256; i += 8) {
        final black = (t - i).clamp(0, 8);
        expected.add(256 - (1 << (8 - black)));
      }
      expect(output, expected, reason: 'threshold $t');
      final bits = expected.skip(16).toList();
      final hex = bits
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join()
          .toUpperCase();
      final label = KoiLabelDocument(
        elements: [
          const KoiLabelSetupElement(widthMm: 40, heightMm: 40),
          KoiLabelImageElement(x: 3, y: 4, imageBytes: png, threshold: t),
        ],
      );
      void check(KoiCommandRenderer renderer, List<int> packet) {
        final result = renderer.render(label);
        expect(
          String.fromCharCodes(result.chunks.expand((c) => c)),
          contains(String.fromCharCodes(packet)),
          reason: '${renderer.protocol} $t ${result.diagnostics}',
        );
      }

      check(const KoiZplRenderer(), '^FO3,4^GFA,32,32,32,$hex^FS'.codeUnits);
      check(const KoiCpclRenderer(), 'EG 32 1 3 4 $hex\r\n'.codeUnits);
      check(const KoiCpclRenderer(useBinaryGraphics: true), [
        ...'CG 32 1 3 4 '.codeUnits,
        ...bits,
        13,
        10,
      ]);
      for (final positive in [true, false]) {
        check(KoiTsplRenderer(bitmapOneIsBlack: positive), [
          ...'BITMAP 3,4,32,1,0,'.codeUnits,
          for (final b in bits) positive ? b : 255 - b,
          13,
          10,
        ]);
      }
      expect(normalized.map((p) => p.r), [
        for (var i = 0; i < 256; i++) i < t ? 0 : 255,
      ], reason: 'threshold $t');
    }
  });
}
