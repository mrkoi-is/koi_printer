import 'dart:convert';
import 'dart:typed_data';

import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

void main() {
  test('ticket paper and QR use request, template then model', () async {
    const profile = KoiPrinterProfile(
      id: 'narrow',
      name: 'Narrow',
      vendor: 'Test',
      protocols: [KoiCommandProtocol.escPos],
      connections: [KoiConnectionType.ble],
      paperWidthMm: 58,
      dotsPerLine: 384,
      qrEncoding: KoiQrEncoding.gbk,
    );
    const ticket = KoiTicketDocument(
      elements: [
        KoiQrCodeElement(data: 'A'),
        KoiQrCodeElement(data: 'B', encoding: KoiQrEncoding.utf8),
      ],
    );
    final defaults = await KoiPreviewRenderer.prepare(
      document: ticket,
      profile: profile,
    );
    expect(defaults.diagnostics, isEmpty);
    final resolved = defaults.pages.single as KoiTicketDocument;
    expect(resolved.paperSize, KoiPaperSize.mm58);
    expect(
      resolved.elements.whereType<KoiQrCodeElement>().map((e) => e.encoding),
      [KoiQrEncoding.gbk, KoiQrEncoding.utf8],
    );
    const narrow = KoiPaperSize(widthMm: 50, widthDots: 320);
    final selected = await KoiPreviewRenderer.prepare(
      document: ticket.copyWith(paperSize: narrow),
      profile: profile,
    );
    expect((selected.pages.single as KoiTicketDocument).paperSize, narrow);
    final override = await KoiPreviewRenderer.prepare(
      document: ticket.copyWith(paperSize: KoiPaperSize.mm80),
      profile: profile,
      options: const KoiPrintOptions(
        paperSize: KoiPaperSize.mm58,
        qrEncoding: KoiQrEncoding.gbk,
        qrStrategy: KoiQrRenderStrategy.barcode,
      ),
    );
    final page = override.pages.single as KoiTicketDocument;
    expect(page.paperSize, KoiPaperSize.mm58);
    expect(
      page.elements.whereType<KoiQrCodeElement>().map((e) => e.encoding),
      everyElement(KoiQrEncoding.gbk),
    );
    expect(
      page.elements.whereType<KoiQrCodeElement>().map((e) => e.strategy),
      everyElement(KoiQrRenderStrategy.barcode),
    );
    final tooWide = await KoiPreviewRenderer.prepare(
      document: ticket,
      profile: profile,
      options: const KoiPrintOptions(
        paperSize: KoiPaperSize(widthMm: 58, widthDots: 385),
      ),
    );
    expect(tooWide.pages, isEmpty);
    expect(tooWide.diagnostics.single.code, 'paperWidth');
    expect(ticket.paperSizeExplicit, isFalse);
  });

  test('only draft previews permit missing template values', () async {
    const ticket = KoiTicketDocument(
      elements: [
        KoiTextElement(text: 'Order {{id}}'),
      ],
    );
    final draft = await KoiPreviewRenderer.prepare(
      document: ticket,
      allowUnresolved: true,
    );
    final prepared = draft.pages.single as KoiTicketDocument;
    expect((prepared.elements.single as KoiTextElement).text, 'Order {{id}}');
    expect(draft.diagnostics.single.isError, isFalse);
    final strict = await KoiPreviewRenderer.prepare(document: ticket);
    expect(strict.pages, isEmpty);
    expect(strict.diagnostics.single.isError, isTrue);
    expect(strict.diagnostics.single.path, draft.diagnostics.single.path);
  });

  testWidgets('TSPL Code 39 uses the actual wide bars and two gaps', (
    tester,
  ) async {
    for (final (wide, dots) in [(4, 76), (6, 94)]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KoiPreviewRenderer.build(
              document: KoiLabelDocument(
                elements: [
                  const KoiLabelSetupElement(widthMm: 40, heightMm: 30),
                  KoiPositionedBarcodeElement(
                    x: 5,
                    y: 5,
                    type: '39',
                    data: 'A',
                    wide: wide,
                  ),
                ],
              ),
              paperWidthPx: 400,
            ),
          ),
        ),
      );
      expect(
        tester.getSize(find.byType(BarcodeWidget)).width,
        closeTo(dots * 3.78 / 8, 0.001),
      );
    }
  });
  testWidgets('each protocol previews the physical width of Code 93 shifts', (
    tester,
  ) async {
    for (final protocol in KoiCommandProtocol.values) {
      final isTicket = protocol == KoiCommandProtocol.escPos;
      final document = isTicket
          ? const KoiTicketDocument(
              elements: [
                KoiBarcodeElement(type: KoiBarcodeType.code93, data: 'Aa'),
              ],
            )
          : const KoiLabelDocument(
              elements: [
                KoiLabelSetupElement(widthMm: 40, heightMm: 30),
                KoiPositionedBarcodeElement(
                  x: 30,
                  y: 20,
                  type: '93',
                  data: 'Aa',
                ),
              ],
            );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KoiPreviewRenderer.build(
              document: document,
              paperWidthPx: 400,
              labelProtocol: protocol,
            ),
          ),
        ),
      );
      final finder = find.byType(BarcodeWidget);
      final widget = tester.widget<BarcodeWidget>(finder);
      expect(widget.data, [65, 97]);
      final dotScale = switch (protocol) {
        KoiCommandProtocol.escPos => 1.0,
        // 40 mm at 203 dpi rounds to the 320 dots in the CPCL session.
        KoiCommandProtocol.cpcl => 40 * 3.78 / 320,
        _ => 3.78 / 8,
      };
      expect(tester.getSize(finder).width, closeTo(128 * dotScale, 0.001));
      final bars = widget.barcode.make('Aa', width: 128, height: 40).toList();
      expect(bars.last.right, 128, reason: '$protocol');
      expect(tester.takeException(), isNull, reason: '$protocol');
    }
  });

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
  testWidgets('TSPL QR size follows the selected encoding and head density', (
    tester,
  ) async {
    const data = '测试中文运单';
    for (final (dpi, dotsPerMillimeter, page) in [
      (203, 8, null),
      (203, 8, 'UTF-8'),
      (203, 8, '437'),
      (300, 12, 'UTF-8'),
      (600, 24, 'UTF-8'),
    ]) {
      final document = KoiLabelDocument(
        elements: [
          KoiLabelSetupElement(
            widthMm: 40,
            heightMm: 30,
            dpi: dpi,
            codepage: page,
          ),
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
        closeTo(4 * code.moduleCount * 3.78 / dotsPerMillimeter, 0.001),
        reason: '$dpi dpi / ${page ?? 'GBK'}',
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
