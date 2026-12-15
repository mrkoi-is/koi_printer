import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:koi_printer/koi_printer.dart';
import 'package:material_ui/material_ui.dart';

// A non-byte-aligned diagonal and a mark at the bottom-right corner.
// Derive paper pixels and packet bits independently from coordinates.
bool ink(int x, int y) =>
    x < 9 && y < 25 && (x == y % 9 || (x == 8 && y == 24));
int pack(bool Function(int bit) black) {
  var value = 0;
  for (var i = 0; i < 8; i++) {
    value = value * 2 + (black(i) ? 1 : 0);
  }
  return value;
}

List<int> expected(KoiImageRenderMode mode) {
  final wire = [27, 64, 27, 116, 255, 27, 97, 1];
  if (mode == KoiImageRenderMode.bitImage) {
    wire.addAll([27, 51, 24]);
    for (final y in [0, 24]) {
      wire.addAll([27, 42, 33, 9, 0]);
      for (var x = 0; x < 9; x++) {
        for (final dy in [0, 8, 16]) {
          wire.add(pack((b) => ink(x, y + dy + b)));
        }
      }
      wire.add(10);
    }
    return [...wire, 27, 50];
  }
  for (final y in [0, 7, 14, 21]) {
    final rows = math.min(7, 25 - y);
    if (mode == KoiImageRenderMode.raster) {
      wire.addAll([29, 118, 48, 0, 2, 0, rows, 0]);
    } else {
      wire.addAll([
        29,
        40,
        76,
        10 + rows * 2,
        0,
        48,
        112,
        48,
        1,
        1,
        49,
        9,
        0,
        rows,
        0,
      ]);
    }
    for (var offset = 0; offset < rows; offset++) {
      wire.add(pack((b) => ink(b, y + offset)));
      wire.add(pack((b) => ink(8 + b, y + offset)));
    }
    if (mode == KoiImageRenderMode.graphics)
      wire.addAll([29, 40, 76, 2, 0, 48, 50]);
  }
  return wire;
}

void main() {
  final image = img.Image(width: 9, height: 25);
  for (final pixel in image) {
    final color = ink(pixel.x, pixel.y) ? 0 : 255;
    pixel.setRgb(color, color, color);
  }
  final png = img.encodePng(image);
  for (final target in KoiEpsonApg1013.values) {
    testWidgets('wire and normalized preview pixels for ${target.model}', (
      tester,
    ) async {
      for (final mode in KoiImageRenderMode.values) {
        for (final dither in KoiImageDitherMode.values) {
          final caps = KoiEscPosCapabilities(apg1013: target, maxRasterRows: 7);
          final profile = KoiPrinterProfile(
            id: 'device',
            name: target.model,
            vendor: 'Epson',
            protocols: const [KoiCommandProtocol.escPos],
            connections: const [KoiConnectionType.ble],
            escPosCapabilities: caps,
          );
          final doc = KoiTicketDocument(
            elements: [
              KoiTicketImageElement(
                imageBytes: png,
                renderMode: mode,
                ditherMode: dither,
              ),
            ],
          );
          final preview = await KoiPreviewRenderer.prepare(
            document: doc,
            profile: profile,
          );
          final output = KoiEscPosRenderer(capabilities: caps).render(doc);
          final why = '${target.model} $mode $dither';
          if (mode == KoiImageRenderMode.raster &&
              {'TM-P60', 'TM-U220', 'TM-U230'}.contains(target.model)) {
            expect(output.chunks, isEmpty, reason: why);
            expect(preview.pages, isEmpty, reason: why);
            expect(preview.diagnostics.single.code, 'unsupported', reason: why);
            continue;
          }
          expect(output.chunks.single, expected(mode), reason: why);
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
          final normalized = img.decodePng(
            (widget.image as MemoryImage).bytes,
          )!;
          expect(
            [widget.width, widget.height, normalized.width, normalized.height],
            [9, 25, 9, 25],
            reason: why,
          );
          for (final pixel in normalized) {
            final value = ink(pixel.x, pixel.y) ? 0 : 255;
            expect(
              [pixel.r, pixel.g, pixel.b, pixel.a],
              [value, value, value, 255],
              reason: why,
            );
          }
        }
      }
    });
  }
}
