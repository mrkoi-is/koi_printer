import 'dart:typed_data';

import 'package:barcode_widget/barcode_widget.dart';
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
Future<_Raster> _capture(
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

// ISO/IEC 15417 symbol character table. This small reverse lookup covers
// the fixture words and their check digits, independent of the SDK encoder.
const _words = {
  '212222': 0,
  '222122': 1,
  '112232': 12,
  '123221': 17,
  '321221': 26,
  '111323': 33,
  '131123': 34,
  '131321': 35,
  '113123': 45,
  '312113': 57,
  '332111': 59,
  '314111': 60,
  '111224': 63,
  '111422': 64,
  '121124': 65,
  '121421': 66,
  '141122': 67,
  '121142': 81,
  '412121': 91,
  '111143': 92,
  '114113': 95,
  '114311': 96,
  '411113': 97,
  '411311': 98,
  '114131': 100,
  '411131': 102,
  '211412': 103,
  '211214': 104,
  '211232': 105,
};

bool _ink(int pixel) => ((pixel >> 8) & 255) < 128;

List<int> _readCode128(_Raster image, int y, int module, int dataWords) {
  // Ignore only the outer paper border. The white spaces before and after
  // the first/last bars must still contain the ten-module quiet zones.
  final line = image.argb.sublist(
    y * image.width + 4,
    (y + 1) * image.width - 4,
  );
  final start = line.indexWhere(_ink);
  final end = line.lastIndexWhere(_ink);
  expect(start, greaterThanOrEqualTo(10 * module));
  expect(line.length - end - 1, greaterThanOrEqualTo(10 * module));
  // Start, data and checksum each occupy 11 modules, stop occupies 13.
  final groups = dataWords + 2;
  expect(end - start + 1, (11 * groups + 13) * module);
  final runs = <int>[];
  var left = start;
  for (var x = start + 1; x <= end + 1; x++) {
    if (x > end || _ink(line[x]) != _ink(line[left])) {
      expect((x - left) % module, 0, reason: 'fractional module at x=$left');
      runs.add((x - left) ~/ module);
      left = x;
    }
  }
  expect(runs, hasLength(groups * 6 + 7));
  expect(runs.skip(groups * 6).join(), '2331112', reason: 'stop pattern');
  final values = <int>[];
  for (var i = 0; i < groups * 6; i += 6) {
    final key = runs.sublist(i, i + 6).join();
    expect(_words, contains(key), reason: 'unknown word at run $i');
    values.add(_words[key]!);
  }
  expect(values.first, anyOf(103, 104, 105));
  var check = values.first;
  for (var i = 1; i <= dataWords; i++) {
    check += i * values[i];
  }
  expect(values.last, check % 103, reason: 'weighted modulo 103');
  return values.sublist(0, values.length - 1);
}

void main() {
  for (final protocol in KoiCommandProtocol.values) {
    final ticket = protocol == KoiCommandProtocol.escPos;
    for (final module in [2, 3]) {
      testWidgets(
        '${protocol.name} Code 128 decodes at $module dots per module',
        (
          tester,
        ) async {
          final image = await _capture(
            tester,
            protocol,
            ticket
                ? KoiTicketDocument(
                    paperSize: KoiPaperSize.mm58,
                    elements: [
                      KoiBarcodeElement(
                        data: 'ABC',
                        width: module,
                        textPosition: KoiBarcodeTextPosition.none,
                      ),
                    ],
                  )
                : KoiLabelDocument(
                    elements: [
                      _setup,
                      KoiPositionedBarcodeElement(
                        x: 56,
                        y: 48,
                        data: 'ABC',
                        narrow: module,
                        wide: module,
                        readable: 0,
                      ),
                    ],
                  ),
          );
          for (final y in [52, 64, 72]) {
            final words = _readCode128(image, y, module, 3);
            expect(words.first, anyOf(103, 104));
            expect(
              String.fromCharCodes(words.skip(1).map((v) => v + 32)),
              'ABC',
            );
          }
        },
      );
    }

    testWidgets('${protocol.name} QR payload decodes from the rendered paper', (
      tester,
    ) async {
      final image = await _capture(
        tester,
        protocol,
        ticket
            ? const KoiTicketDocument(
                paperSize: KoiPaperSize.mm58,
                elements: [KoiQrCodeElement(data: _payload)],
              )
            : const KoiLabelDocument(
                elements: [
                  _setup,
                  KoiPositionedQrCodeElement(x: 72, y: 80, data: _payload),
                ],
              ),
      );
      final decoded = zxing.QRCodeReader().decode(
        zxing.BinaryBitmap(
          zxing.HybridBinarizer(
            zxing.RGBLuminanceSource(image.width, image.height, image.argb),
          ),
        ),
      );
      expect(decoded.text, _payload);
    });
  }

  // Epson GS k, function B, m=73. Code switches and SHIFT have no HRI.
  // Function characters and ASCII controls each consume one blank.
  for (final (name, source, caption, words) in const [
    ('leading zero pairs', '{C0012', '0012', [105, 0, 12]),
    ('set C to B', '{C12{Babc', '12abc', [105, 12, 100, 65, 66, 67]),
    ('literal brace', '{B{{', '{', [104, 91]),
    ('FNC1', '{B{1AB', ' AB', [104, 102, 33, 34]),
    ('FNC2', '{B{2AB', ' AB', [104, 97, 33, 34]),
    ('FNC3', '{B{3AB', ' AB', [104, 96, 33, 34]),
    ('FNC4', '{B{4AB', ' AB', [104, 100, 33, 34]),
    ('NUL', '{AA\x00B', 'A B', [103, 33, 64, 34]),
    ('DEL', '{BA\x7fB', 'A B', [104, 33, 95, 34]),
    ('SHIFT', '{AA{SaB', 'AaB', [103, 33, 98, 65, 34]),
  ]) {
    for (final position in KoiBarcodeTextPosition.values) {
      testWidgets('ESC/POS Code 128 $name with HRI ${position.name}', (
        tester,
      ) async {
        final image = await _capture(
          tester,
          KoiCommandProtocol.escPos,
          KoiTicketDocument(
            paperSize: KoiPaperSize.mm58,
            elements: [
              KoiBarcodeElement(data: source, textPosition: position),
            ],
          ),
        );
        final bars = tester.getRect(find.byType(BarcodeWidget));
        expect(bars.height, 60);
        for (final y in [bars.top + 2, bars.center.dy, bars.bottom - 2]) {
          expect(_readCode128(image, y.floor(), 2, words.length - 1), words);
        }
        final above =
            position == KoiBarcodeTextPosition.above ||
            position == KoiBarcodeTextPosition.both;
        final below =
            position == KoiBarcodeTextPosition.below ||
            position == KoiBarcodeTextPosition.both;
        final hri = find.text(caption);
        expect(hri, findsNWidgets((above ? 1 : 0) + (below ? 1 : 0)));
        // Check the paper outside the bars as well. Visible text can be
        // clipped or duplicated by a painter even with correct widget bounds.
        expect(
          image.argb.take(bars.top.floor() * image.width).any(_ink),
          above,
        );
        expect(
          image.argb.skip(bars.bottom.ceil() * image.width).any(_ink),
          below,
        );
        if (above) {
          expect(tester.getRect(hri.first).bottom, lessThanOrEqualTo(bars.top));
        }
        if (below) {
          expect(
            tester.getRect(hri.last).top,
            greaterThanOrEqualTo(bars.bottom),
          );
        }
      });
    }
  }
}
