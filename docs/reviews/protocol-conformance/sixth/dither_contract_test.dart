import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:koi_printer/koi_printer.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final rows = File(Platform.environment['KOI_DITHER']!).readAsLinesSync();
  final image = img.Image(width: 9, height: 5, numChannels: 4);
  for (final p in image) {
    final x = p.x, y = p.y;
    image.setPixelRgba(
      x,
      y,
      (31 * x + 7 * y) % 256,
      (13 * x + 59 * y) % 256,
      (237 - 15 * x - 37 * y) % 256,
      [0, 1, 96, 127, 128, 193, 254, 255, 255][(x + 2 * y) % 9],
    );
  }
  final png = img.encodePng(image);
  for (final renderer in const <KoiCommandRenderer>[
    KoiEscPosRenderer(),
    KoiCpclRenderer(),
    KoiTsplRenderer(),
    KoiZplRenderer(),
  ]) {
    final protocol = renderer.protocol;
    for (final dither in KoiImageDitherMode.values) {
      testWidgets('RGBA packet and preview $protocol $dither', (tester) async {
        expect(rows, hasLength(256));
        for (final (t, line) in rows.indexed) {
          final parts = line.split('\t');
          expect(parts.first, '$t');
          final hex = parts[dither == KoiImageDitherMode.threshold ? 1 : 2];
          final bits = [
            for (var i = 0; i < 20; i += 2)
              int.parse(hex.substring(i, i + 2), radix: 16),
          ];
          final KoiPrintDocument doc = protocol == KoiCommandProtocol.escPos
              ? KoiTicketDocument(
                  elements: [
                    KoiTicketImageElement(
                      imageBytes: png,
                      renderMode: KoiImageRenderMode.raster,
                      threshold: t,
                      ditherMode: dither,
                    ),
                  ],
                )
              : KoiLabelDocument(
                  elements: [
                    const KoiLabelSetupElement(widthMm: 40, heightMm: 40),
                    KoiLabelImageElement(
                      x: 3,
                      y: 4,
                      imageBytes: png,
                      threshold: t,
                      ditherMode: dither,
                    ),
                  ],
                );
          final packet = switch (protocol) {
            KoiCommandProtocol.escPos => [29, 118, 48, 0, 2, 0, 5, 0, ...bits],
            KoiCommandProtocol.tspl => [
              ...'BITMAP 3,4,2,5,0,'.codeUnits,
              for (final byte in bits) 255 - byte,
              13,
              10,
            ],
            KoiCommandProtocol.zpl => '^FO3,4^GFA,10,10,2,$hex^FS'.codeUnits,
            KoiCommandProtocol.cpcl => 'EG 2 5 3 4 $hex\r\n'.codeUnits,
          };
          expect(
            String.fromCharCodes(
              renderer.render(doc).chunks.expand((chunk) => chunk),
            ),
            contains(String.fromCharCodes(packet)),
            reason: 'threshold $t',
          );
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: KoiPreviewRenderer.build(
                  document: doc,
                  paperWidthPx: 384,
                  labelProtocol: protocol,
                ),
              ),
            ),
          );
          final widget = tester.widget<Image>(find.byType(Image));
          final preview = img.decodePng((widget.image as MemoryImage).bytes)!;
          expect([preview.width, preview.height], [9, 5]);
          for (final p in preview) {
            final black = bits[2 * p.y + p.x ~/ 8] & (128 >> (p.x % 8)) != 0;
            final gray = black ? 0 : 255;
            final alpha = !black && protocol == KoiCommandProtocol.zpl
                ? 0
                : 255;
            if (p.r != gray || p.g != gray || p.b != gray || p.a != alpha)
              fail('threshold $t pixel ${p.x},${p.y} $p expected $gray/$alpha');
          }
        }
      }, timeout: const Timeout(Duration(minutes: 4)));
    }
  }
}
