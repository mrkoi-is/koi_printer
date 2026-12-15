import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zxing2/qrcode.dart' as zxing;

const _setup = KoiLabelSetupElement(widthMm: 40, heightMm: 40);
const _payload = 'koi/QR-42';

typedef _Raster = ({Int32List argb, int width, int height});

// Capture the composed paper, including any clipping, image filtering or
// scaling in the public preview. Never ask a barcode widget for its payload.
Future<_Raster> capturePaper(
  WidgetTester tester,
  KoiCommandProtocol protocol,
  KoiPrintDocument document,
) async {
  final key = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          key: key,
          child: KoiPreviewRenderer.build(
            document: document,
            paperWidthPx: 384,
            labelProtocol: protocol,
          ),
        ),
      ),
    ),
  );
  await tester.runAsync(() async {
    for (final element in find.byType(Image).evaluate()) {
      await precacheImage((element.widget as Image).image, element);
    }
  });
  await tester.pumpAndSettle();
  final raster = await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    // A 58 mm ticket is already at 384 dots. Render a 40 mm label at
    // eight dots per mm, independently of the screen preview width.
    final width = document is KoiTicketDocument ? 384 : 320;
    final image = await boundary.toImage(
      pixelRatio: width / boundary.size.width,
    );
    try {
      final rgba = (await image.toByteData())!;
      final pixels = Int32List(image.width * image.height);
      for (var i = 0; i < pixels.length; i++) {
        final value = rgba.getUint32(i * 4);
        pixels[i] = ((value & 255) << 24) | (value >> 8);
      }
      return (width: image.width, height: image.height, argb: pixels);
    } finally {
      image.dispose();
    }
  });
  return raster!;
}

// The finder centers are reported bottom-left, top-left, top-right in symbol
// space. Check orientation on paper rather than reading rotation properties.
void main() {
  for (final (sym, value, pattern) in [
    ('ITF', '12', 'nnnn wnnwnnnnww wnn'),
    ('39', 'A', 'nwnnwnwnn n wnnnnwnnw n nwnnwnwnn'),
    ('CODABAR', 'A0B', 'nnwwnwn n nnnnnww n nwnwnnw'),
  ]) {
    for (final rotation in [0, 90, 180, 270]) {
      for (final wide in [4, 5, 6]) {
        for (final reverse in [false, true]) {
          testWidgets('TSPL $sym $rotation 2/$wide reverse=$reverse paper', (
            tester,
          ) async {
            const protocol = KoiCommandProtocol.tspl;
            final doc = KoiLabelDocument(
              elements: [
                KoiLabelSetupElement(
                  widthMm: 40,
                  heightMm: 40,
                  referenceX: 7,
                  referenceY: 13,
                  direction: reverse
                      ? KoiLabelDirection.backward
                      : KoiLabelDirection.forward,
                ),
                KoiPositionedBarcodeElement(
                  x: 150,
                  y: 144,
                  type: sym,
                  data: value,
                  readable: 0,
                  rotation: rotation,
                  wide: wide,
                  height: 32,
                ),
                const KoiLabelPrintElement(),
              ],
            );
            final prepared = await KoiPreviewRenderer.prepare(
              document: doc,
              options: const KoiPrintOptions(protocol: protocol),
            );
            expect(
              prepared.pages,
              hasLength(1),
              reason: prepared.diagnostics.toString(),
            );
            final paper = await capturePaper(
              tester,
              protocol,
              prepared.pages.single,
            );
            final columns = [
              for (final (i, kind)
                  in pattern.replaceAll(' ', '').split('').indexed)
                ...List.filled(kind == 'n' ? 2 : wide, i.isEven),
            ];
            // Include the white columns flanking the symbol. Map each dot
            // center through clockwise rotation followed by paper reversal.
            for (final row in [2, 16, 29]) {
              for (var u = -2; u < columns.length + 2; u++) {
                final (dx, dy) = switch (rotation) {
                  0 => (u, row),
                  90 => (-row - 1, u),
                  180 => (-u - 1, -row - 1),
                  _ => (row, -u - 1),
                };
                final x = reverse ? 319 - (157 + dx) : 157 + dx;
                final y = reverse ? 319 - (157 + dy) : 157 + dy;
                final dark =
                    ((paper.argb[y * paper.width + x] >> 8) & 255) < 128;
                expect(
                  dark,
                  u >= 0 && u < columns.length && columns[u],
                  reason: 'at $x,$y column $u',
                );
              }
            }
          });
        }
      }
    }
  }
  for (final (level, correction) in [
    ('L', KoiQrCorrection.low),
    ('M', KoiQrCorrection.medium),
    ('Q', KoiQrCorrection.quartile),
    ('H', KoiQrCorrection.high),
  ]) {
    for (final protocol in KoiCommandProtocol.values) {
      final ticket = protocol == KoiCommandProtocol.escPos;
      final cpcl = protocol == KoiCommandProtocol.cpcl;
      final rotations = ticket
          ? [0]
          : cpcl
          ? [0, 90]
          : [0, 90, 180, 270];
      for (final rotation in rotations) {
        for (final strategy
            in ticket
                ? [KoiQrRenderStrategy.normal, KoiQrRenderStrategy.img]
                : [null]) {
          testWidgets('${protocol.name} $level $rotation $strategy paper QR', (
            tester,
          ) async {
            final doc = ticket
                ? KoiTicketDocument(
                    paperSize: KoiPaperSize.mm58,
                    elements: [
                      KoiQrCodeElement(
                        data: _payload,
                        correction: correction,
                        strategy: strategy,
                      ),
                    ],
                  )
                : KoiLabelDocument(
                    elements: [
                      _setup,
                      KoiPositionedQrCodeElement(
                        x: 150,
                        y: 150,
                        cellSize: 4,
                        data: _payload,
                        eccLevel: level,
                        rotation: rotation,
                      ),
                      const KoiLabelPrintElement(),
                    ],
                  );
            final prepared = await KoiPreviewRenderer.prepare(
              document: doc,
              options: KoiPrintOptions(protocol: protocol),
            );
            expect(
              prepared.pages,
              hasLength(1),
              reason: prepared.diagnostics.toString(),
            );
            final image = await capturePaper(
              tester,
              protocol,
              prepared.pages.single,
            );
            final decoded = zxing.QRCodeReader().decode(
              zxing.BinaryBitmap(
                zxing.HybridBinarizer(
                  zxing.RGBLuminanceSource(
                    image.width,
                    image.height,
                    image.argb,
                  ),
                ),
              ),
            );
            expect(decoded.text, _payload);
            expect(
              decoded.resultMetadata[zxing
                  .ResultMetadataType
                  .errorCorrectionLevel],
              level,
            );
            final points = decoded.resultPoints;
            final dx = points[2].x - points[1].x;
            final dy = points[2].y - points[1].y;
            final angle = dx.abs() > dy.abs()
                ? (dx > 0 ? 0 : 180)
                : (dy > 0 ? 90 : 270);
            expect(angle, cpcl && rotation == 90 ? 270 : rotation);
          });
        }
      }
    }
  }
}
