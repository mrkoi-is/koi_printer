import 'dart:convert';
import 'dart:typed_data';

import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

void main() {
  testWidgets('prints preview rows on separate label canvases', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KoiPreviewRenderer.build(
            document: const KoiLabelDocument(
              elements: [
                KoiLabelSetupElement(widthMm: 40, heightMm: 30),
                KoiPositionedTextElement(x: 1, y: 1, text: 'Row A'),
                KoiLabelPrintElement(),
                KoiPositionedTextElement(x: 1, y: 1, text: 'Row B'),
              ],
            ),
            paperWidthPx: 400,
            labelProtocol: KoiCommandProtocol.cpcl,
          ),
        ),
      ),
    );
    Stack labelCanvas(String text) => tester
        .widgetList<Stack>(
          find.ancestor(
            of: find.text(text),
            matching: find.byType(Stack),
          ),
        )
        .first;
    expect(labelCanvas('Row A'), isNot(same(labelCanvas('Row B'))));
    expect(
      tester.getTopLeft(find.text('Row B')).dy,
      greaterThan(tester.getTopLeft(find.text('Row A')).dy),
    );
    expect(tester.takeException(), isNull);
  });
  testWidgets('label QR module count follows the selected byte encoding', (
    tester,
  ) async {
    const data = '测试中文运单';
    for (final page in [null, 'UTF-8', '437']) {
      final document = KoiLabelDocument(
        elements: [
          KoiLabelSetupElement(widthMm: 40, heightMm: 30, codepage: page),
          const KoiPositionedQrCodeElement(
            x: 0,
            y: 0,
            data: data,
            cellSize: 4,
            eccLevel: 'M',
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KoiPreviewRenderer.build(
              document: document,
              paperWidthPx: 400,
            ),
          ),
        ),
      );
      if (page == '437') {
        expect(find.text('二维码编码不支持'), findsOneWidget);
        expect(find.byType(QrImageView), findsNothing);
        continue;
      }
      final bytes = page == null ? koiGbk.encode(data) : utf8.encode(data);
      final code = QrCode.fromUint8List(
        data: Uint8List.fromList(bytes),
        errorCorrectLevel: QrErrorCorrectLevel.M,
      );
      final view = tester.widget<QrImageView>(find.byType(QrImageView));
      expect(
        view.size,
        closeTo(4 * code.moduleCount * 3.78 * 25.4 / 203, 0.001),
      );
    }
  });
  testWidgets(
    'cut marker uses the bundled icon font without an emoji selector',
    (
      tester,
    ) async {
      const document = KoiTicketDocument(
        elements: [
          KoiTextElement(text: '中文切纸标记'),
          KoiCutElement(),
        ],
      );
      final before = const KoiEscPosRenderer().render(document).chunks;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KoiPreviewRenderer.build(
              document: document,
              paperWidthPx: 384,
              textColor: Colors.blue,
            ),
          ),
        ),
      );
      final icon = tester.widget<Icon>(find.byIcon(Icons.content_cut));
      expect(icon.semanticLabel, '切纸');
      expect(icon.color, Colors.blue);
      expect(icon.size, 12);
      expect(find.textContaining('\uFE0F'), findsNothing);
      expect(find.text('中文切纸标记'), findsOneWidget);
      expect(const KoiEscPosRenderer().render(document).chunks, before);
      // Only the decorative marker changes; user-supplied text remains intact.
      const userText = '保留用户输入✂️';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KoiPreviewRenderer.build(
              document: const KoiTicketDocument(
                elements: [KoiTextElement(text: userText)],
              ),
              paperWidthPx: 384,
            ),
          ),
        ),
      );
      expect(find.text(userText), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    '1D fallback and explicit Code128 prefix preview the transmitted data',
    (tester) async {
      for (final element in <KoiTicketElement>[
        const KoiQrCodeElement(
          data: 'ABC123',
          strategy: KoiQrRenderStrategy.barcode,
        ),
        const KoiBarcodeElement(data: '{BABC123'),
      ]) {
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
        expect(find.byType(QrImageView), findsNothing);
        expect(
          tester.widget<BarcodeWidget>(find.byType(BarcodeWidget)).data,
          [65, 66, 67, 49, 50, 51],
        );
        expect(tester.takeException(), isNull);
      }
    },
  );
  testWidgets(
    'image preview uses actual normalized dimensions and label zoom',
    (tester) async {
      final bytes = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAMAAAACCAIAAAASFvFN'
        'AAAAC0lEQVR4nGNgwAQAABQAAX3+Hu4AAAAASUVORK5CYII=',
      );
      final normalized = koiPreviewImageData(bytes, width: 20);
      expect(normalized.widthDots, 3);
      expect(normalized.heightDots, 2);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KoiPreviewRenderer.build(
              document: KoiTicketDocument(
                elements: [KoiTicketImageElement(imageBytes: bytes, width: 20)],
              ),
              paperWidthPx: 384,
            ),
          ),
        ),
      );
      final ticket = tester.widget<Image>(find.byType(Image));
      expect(ticket.width, 3);
      expect(ticket.height, 2);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                KoiPreviewRenderer.renderPositionedElement(
                  KoiLabelImageElement(x: 0, y: 0, imageBytes: bytes),
                  Colors.black,
                  2.5,
                ),
              ],
            ),
          ),
        ),
      );
      final label = tester.widget<Image>(find.byType(Image));
      expect(label.width, 7.5);
      expect(label.height, 5);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('QR preview uses raw bytes and requested correction level', (
    tester,
  ) async {
    final data = Uint8List.fromList(List.generate(110, (i) => i));
    final code = QrCode.fromUint8List(
      data: data,
      errorCorrectLevel: QrErrorCorrectLevel.H,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KoiPreviewRenderer.build(
            document: KoiTicketDocument(
              elements: [
                KoiQrCodeElement(
                  data: '',
                  rawData: data,
                  correction: KoiQrCorrection.high,
                ),
              ],
            ),
            paperWidthPx: 384,
          ),
        ),
      ),
    );
    final view = tester.widget<QrImageView>(find.byType(QrImageView));
    expect(view.errorCorrectionLevel, QrErrorCorrectLevel.H);
    expect(view.size, 6 * code.moduleCount);
    expect(tester.takeException(), isNull);
  });
  testWidgets('label preview retains correction, rotation, scale and bold', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KoiPreviewRenderer.build(
            document: const KoiLabelDocument(
              elements: [
                KoiLabelSetupElement(widthMm: 40, heightMm: 30),
                KoiPositionedQrCodeElement(
                  x: 0,
                  y: 0,
                  data: 'A',
                  eccLevel: 'Q',
                  rotation: 90,
                ),
                KoiPositionedTextElement(
                  x: 100,
                  y: 50,
                  text: 'Styled',
                  bold: true,
                  xScale: 2,
                  yScale: 3,
                ),
              ],
            ),
            paperWidthPx: 400,
          ),
        ),
      ),
    );
    expect(
      tester.widget<QrImageView>(find.byType(QrImageView)).errorCorrectionLevel,
      QrErrorCorrectLevel.Q,
    );
    expect(
      tester.widget<Text>(find.text('Styled')).style!.fontWeight,
      FontWeight.bold,
    );
    final scale = tester
        .widgetList<Transform>(find.byType(Transform))
        .where(
          (t) => t.transform.storage[0] == 2 && t.transform.storage[5] == 3,
        );
    expect(scale, isNotEmpty);
    expect(tester.takeException(), isNull);
  });
}
