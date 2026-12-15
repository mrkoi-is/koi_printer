import 'dart:convert';

import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:material_ui/material_ui.dart';

KoiLabelDocument sample(String type, String data, int narrow, int wide) =>
    KoiLabelDocument(
      elements: [
        const KoiLabelSetupElement(widthMm: 150, heightMm: 30),
        KoiPositionedBarcodeElement(
          x: 5,
          y: 5,
          type: type,
          data: data,
          narrow: narrow,
          wide: wide,
        ),
        const KoiLabelPrintElement(),
      ],
    );

void main() {
  // TSC 3.0, pp. 58–59. Keep the ratio legal on both sides of the ceiling.
  for (final (type, symbol, data, limit, multiplier) in [
    ('128', '128', '123456', 10, 1),
    ('39', '39', 'A', 10, 2),
    ('93', '93', 'ABC', 10, 3),
    ('EAN13', 'EAN13', '401234567890', 8, 1),
    ('EAN8', 'EAN8', '0012345', 8, 1),
    ('UPCA', 'UPCA', '01234567890', 8, 1),
    ('UPCE', 'UPCE', '234567', 8, 1),
    ('ITF', '25', '12', 10, 3),
    ('CODABAR', 'CODA', 'A0B', 10, 2),
  ]) {
    test('structured $type scale boundary', () {
      const renderer = KoiTsplRenderer();
      final width = limit * multiplier;
      final good = renderer.render(sample(type, data, limit, width));
      expect(good.isValid, isTrue, reason: good.diagnostics.join('\n'));
      expect(
        ascii.decode(good.expand((row) => row).toList()),
        contains('BARCODE 5,5,"$symbol",60,1,0,$limit,$width,"$data"\r\n'),
      );
      final bad = renderer.render(
        sample(type, data, limit + 1, width + multiplier),
      );
      expect(bad.isValid, isFalse);
      expect(
        bad.diagnostics.any((d) => d.isError && d.property == 'narrow'),
        isTrue,
      );
    });
  }

  // Including guards and gaps. ITF pair has 4 wide elements, plus stop.
  // Code 39 has 3 per symbol. Codabar A,0,B have 3,2,3 respectively.
  for (final (type, data, pattern) in [
    ('ITF', '12', 'nnnn wnnwnnnnww wnn'),
    ('39', 'A', 'nwnnwnwnn n wnnnnwnnw n nwnnwnwnn'),
    ('CODABAR', 'A0B', 'nnwwnwn n nnnnnww n nwnwnnw'),
  ]) {
    testWidgets('TSPL $type dots and bar runs', (tester) async {
      for (final wide in [4, 5, 6]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: KoiPreviewRenderer.build(
                document: sample(type, data, 2, wide),
                paperWidthPx: 600,
              ),
            ),
          ),
        );
        final finder = find.byType(BarcodeWidget);
        final widths = pattern
            .replaceAll(' ', '')
            .split('')
            .map((c) => c == 'n' ? 2 : wide)
            .toList();
        final dots = widths.reduce((a, b) => a + b).toDouble();
        expect(tester.getSize(finder).width, closeTo(dots * 3.78 / 8, 0.001));
        final runs = tester
            .widget<BarcodeWidget>(finder)
            .barcode
            .make(data, width: dots, height: 60, drawText: false);
        // Only black bars are rendered. Intervening gaps follow from left edges.
        final bars = runs.toList();
        expect(bars, hasLength((widths.length + 1) ~/ 2));
        var left = 0;
        for (final (i, width) in widths.indexed) {
          if (i.isEven) {
            expect(bars[i ~/ 2].left, left);
            expect(bars[i ~/ 2].width, width);
          }
          left += width;
        }
      }
    });
  }
}
