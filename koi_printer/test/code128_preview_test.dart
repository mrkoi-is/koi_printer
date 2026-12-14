import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'preview strips the selector and matches Code 128 module counts',
    (tester) async {
      const doc = KoiTicketDocument(
        elements: [
          KoiBarcodeElement(data: '{AAB'),
          KoiBarcodeElement(data: '{B1234'),
          KoiBarcodeElement(data: '{C1234'),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KoiPreviewRenderer.build(document: doc, paperWidthPx: 384),
          ),
        ),
      );
      final widgets = tester
          .widgetList<BarcodeWidget>(find.byType(BarcodeWidget))
          .toList();
      expect(widgets.map((item) => String.fromCharCodes(item.data)), [
        'AB',
        '1234',
        '1234',
      ]);
      expect(
        List.generate(
          widgets.length,
          (i) => tester.getSize(find.byType(BarcodeWidget).at(i)).width.round(),
        ),
        [114, 158, 114],
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('HRI preserves spaces, typographic position and bar height', (
    tester,
  ) async {
    for (final position in KoiBarcodeTextPosition.values) {
      final element = KoiBarcodeElement(
        data: '{A\x00X{Sa{B{{\x7f',
        textPosition: position,
        height: 70,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KoiPreviewRenderer.build(
              document: KoiTicketDocument(elements: [element]),
              paperWidthPx: 384,
            ),
          ),
        ),
      );
      final symbol = find.byType(BarcodeWidget);
      expect(tester.widget<BarcodeWidget>(symbol).drawText, isFalse);
      expect(tester.getSize(symbol), const Size(224, 70));
      final hri = find.text(' Xa{ ');
      final above =
          position == KoiBarcodeTextPosition.above ||
          position == KoiBarcodeTextPosition.both;
      final below =
          position == KoiBarcodeTextPosition.below ||
          position == KoiBarcodeTextPosition.both;
      expect(hri, findsNWidgets((above ? 1 : 0) + (below ? 1 : 0)));
      if (above) {
        expect(
          tester.getBottomLeft(hri.first).dy,
          lessThanOrEqualTo(tester.getTopLeft(symbol).dy),
        );
      }
      if (below) {
        expect(
          tester.getTopLeft(hri.last).dy,
          greaterThanOrEqualTo(tester.getBottomLeft(symbol).dy),
        );
      }
    }
  });

  testWidgets('invalid Code 128 does not show a printable substitute', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KoiPreviewRenderer.build(
            document: const KoiTicketDocument(
              elements: [KoiBarcodeElement(data: '{C123')],
            ),
            paperWidthPx: 384,
          ),
        ),
      ),
    );
    expect(find.byType(BarcodeWidget), findsNothing);
    expect(find.textContaining('条码数据错误'), findsOneWidget);
  });
}
