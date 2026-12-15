import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:koi_printer/koi_printer.dart';
import 'package:material_ui/material_ui.dart';

bool dark(int x, int y, int w, int h) =>
    x < w && y < h && (x == w - 1 && y == h - 1 || (x * 7 + y * 3) % 11 < 4);
List<int> wire(int w, int h, KoiImageRenderMode mode) {
  final out = [27, 64, 27, 116, 255, 27, 97, 1];
  int group(int x, int y, bool column) {
    var byte = 0;
    for (int i = 0; i < 8; i++) {
      if (dark(x + (column ? 0 : i), y + (column ? i : 0), w, h))
        byte |= 128 >> i;
    }
    return byte;
  }

  if (mode == KoiImageRenderMode.bitImage) {
    out.addAll([27, 51, 24]);
    for (int y = 0; y < h; y += 24) {
      out.addAll([27, 42, 33, w, 0]);
      for (int x = 0; x < w; x++) {
        for (int b = 0; b < 24; b += 8) {
          out.add(group(x, y + b, true));
        }
      }
      out.add(10);
    }
    return [...out, 27, 50];
  }
  final stride = (w + 7) ~/ 8;
  for (int y = 0; y < h; y += 7) {
    final rows = math.min(7, h - y);
    final raster = mode == KoiImageRenderMode.raster;
    out.addAll(
      raster
          ? [29, 118, 48, 0, stride, 0, rows, 0]
          : [
              29,
              40,
              76,
              10 + stride * rows,
              0,
              48,
              112,
              48,
              1,
              1,
              49,
              w,
              0,
              rows,
              0,
            ],
    );
    for (int j = y; j < y + rows; j++) {
      for (int x = 0; x < w; x += 8) {
        out.add(group(x, j, false));
      }
    }
    if (!raster) out.addAll([29, 40, 76, 2, 0, 48, 50]);
  }
  return out;
}

void main() {
  for (final mode in KoiImageRenderMode.values) {
    testWidgets('independent dot grid and packets $mode', (tester) async {
      final caps = KoiEscPosCapabilities(maxRasterRows: 7);
      final profile = KoiPrinterProfile(
        id: 'preview',
        name: 'software',
        vendor: 'Epson',
        protocols: const [KoiCommandProtocol.escPos],
        connections: const [KoiConnectionType.ble],
        escPosCapabilities: caps,
      );
      for (final w in [1, 7, 8, 9, 15, 16, 17]) {
        for (final h in [1, 6, 7, 8, 23, 24, 25]) {
          final image = img.Image(width: w, height: h);
          for (final pixel in image) {
            final value = dark(pixel.x, pixel.y, w, h) ? 0 : 255;
            pixel.setRgb(value, value, value);
          }
          final input = img.encodePng(image);
          for (final dither in KoiImageDitherMode.values) {
            final doc = KoiTicketDocument(
              elements: [
                KoiTicketImageElement(
                  imageBytes: input,
                  renderMode: mode,
                  ditherMode: dither,
                ),
              ],
            );
            final result = KoiEscPosRenderer(capabilities: caps).render(doc);
            expect(
              result.chunks.single,
              wire(w, h, mode),
              reason: '$w $h $dither',
            );
            final preview = await KoiPreviewRenderer.prepare(
              document: doc,
              profile: profile,
            );
            await tester.pumpWidget(
              MaterialApp(
                home: Scaffold(
                  body: KoiPreviewRenderer.build(
                    document: preview.pages.single,
                    paperWidthPx: 576,
                    profile: profile,
                  ),
                ),
              ),
            );
            final widget = tester.widget<Image>(find.byType(Image));
            final actual = img.decodePng((widget.image as MemoryImage).bytes)!;
            expect(
              [widget.width, widget.height, actual.width, actual.height],
              [w, h, w, h],
            );
            expect(widget.filterQuality, FilterQuality.none);
            for (final p in actual) {
              final value = dark(p.x, p.y, w, h) ? 0 : 255;
              if (p.r != value || p.g != value || p.b != value || p.a != 255)
                fail('pixel ${p.x},${p.y} $mode $w $h $dither');
            }
          }
        }
      }
    });
  }
}
