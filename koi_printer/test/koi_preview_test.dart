// 测试: KoiPreviewRenderer — Widget 测试
import 'dart:typed_data';

import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

void main() {
  testWidgets('CPCL preview prepends zero to six EAN-8 digits', (tester) async {
    const field = KoiPositionedBarcodeElement(
      x: 40,
      y: 40,
      type: 'EAN8',
      data: '123456',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              KoiPreviewRenderer.renderPositionedElement(
                field,
                Colors.black,
                1,
                protocol: KoiCommandProtocol.cpcl,
              ),
            ],
          ),
        ),
      ),
    );
    final barcode = tester.widget<BarcodeWidget>(find.byType(BarcodeWidget));
    expect(String.fromCharCodes(barcode.data), '0123456');
  });

  test('CPCL vertical barcodes rotate around the documented origin', () {
    const field = KoiPositionedBarcodeElement(
      x: 10,
      y: 200,
      rotation: 90,
      data: 'VERT',
    );
    for (final (protocol, y, sin) in const [
      (KoiCommandProtocol.cpcl, 202.0, -1.0),
      (KoiCommandProtocol.tspl, 200.0, 1.0),
      (KoiCommandProtocol.zpl, 200.0, 1.0),
    ]) {
      final preview = KoiPreviewRenderer.renderPositionedElement(
        field,
        Colors.black,
        1,
        protocol: protocol,
      ) as Positioned;
      expect(preview.left, 10);
      expect(preview.top, y);
      expect((preview.child as Transform).transform.entry(1, 0), sin);
    }
  });

  testWidgets('ESC/POS previews Code 39 guards once', (tester) async {
    const document = KoiTicketDocument(
      elements: [
        KoiBarcodeElement(type: KoiBarcodeType.code39, data: 'ABC'),
        KoiBarcodeElement(type: KoiBarcodeType.code39, data: '*ABC*'),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KoiPreviewRenderer.build(document: document, paperWidthPx: 384),
        ),
      ),
    );
    final widget = find.byType(BarcodeWidget);
    final previews = tester.widgetList<BarcodeWidget>(widget).toList();
    expect(
      previews.map((item) => String.fromCharCodes(item.data)),
      ['ABC', 'ABC'],
    );
    expect(tester.getSize(widget.first), tester.getSize(widget.last));
  });

  test(
    'PDF417 preview follows the native rotation for each label protocol',
    () {
      const pdf = KoiLabelPdf417Element(
        x: 30,
        y: 300,
        data: 'TEST',
        width: 400,
        height: 300,
        rotation: 90,
      );
      for (final (protocol, sign) in const [
        (KoiCommandProtocol.cpcl, -1.0),
        (KoiCommandProtocol.tspl, -1.0),
        (KoiCommandProtocol.zpl, 1.0),
      ]) {
        final preview = KoiPreviewRenderer.renderPositionedElement(
          pdf,
          Colors.black,
          1,
          protocol: protocol,
        ) as Positioned;
        expect(
          (preview.child as Transform).transform.entry(1, 0),
          closeTo(sign, 0.001),
        );
      }
    },
  );

  testWidgets(
    'CPCL previews the same compact numeric QR geometry as validation',
    (tester) async {
      const symbol = KoiPositionedQrCodeElement(
        x: 589,
        y: 20,
        cellSize: 2,
        data: '123456789012345678901234567890',
      );
      const document = KoiLabelDocument(
        elements: [
          KoiLabelSetupElement(widthMm: 80, heightMm: 50),
          symbol,
        ],
      );
      const KoiCpclRenderer().render(document).throwIfInvalid();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                KoiPreviewRenderer.renderPositionedElement(
                  symbol,
                  Colors.blue,
                  1,
                  document: document,
                  protocol: KoiCommandProtocol.cpcl,
                ),
              ],
            ),
          ),
        ),
      );
      final image = find.byType(Image);
      expect(tester.getSize(image), const Size(58, 58));
      expect(tester.getTopLeft(image), const Offset(581, 12));
      expect(tester.widget<Image>(image).color, Colors.blue);
    },
  );

  testWidgets('CPCL vertical QR preview shares the native quiet-zone bounds', (
    tester,
  ) async {
    const symbol = KoiPositionedQrCodeElement(
      x: 30,
      y: 320,
      cellSize: 12,
      data: 'ABC',
      rotation: 90,
    );
    const placed = KoiPositionedQrCodeElement(
      x: 60,
      y: 320,
      cellSize: 12,
      data: 'ABC',
      rotation: 90,
    );
    const document = KoiLabelDocument(
      elements: [
        KoiLabelSetupElement(widthMm: 80, heightMm: 50),
        placed,
      ],
    );
    expect(KoiLayoutPlanner.cpclQrBox(symbol, 21).left, -18);
    const KoiCpclRenderer().render(document).throwIfInvalid();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              KoiPreviewRenderer.renderPositionedElement(
                placed,
                Colors.blue,
                1,
                document: document,
                protocol: KoiCommandProtocol.cpcl,
              ),
            ],
          ),
        ),
      ),
    );
    final image = find.byType(RotatedBox);
    expect(tester.getSize(image), const Size(348, 348));
    expect(tester.getTopLeft(image), const Offset(12, 20));
    expect(tester.widget<RotatedBox>(image).quarterTurns, 3);
  });

  testWidgets('rotated TSPL BLOCK preview follows the second wire anchor', (
    tester,
  ) async {
    for (final rotation in [90, 270]) {
      final block = KoiLabelBlockTextElement(
        x: 80,
        y: 80,
        width: 80,
        height: 70,
        text: 'D1\nD2',
        rotation: rotation,
        space: 7,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                KoiPreviewRenderer.renderPositionedElement(
                  block,
                  Colors.black,
                  1,
                ),
              ],
            ),
          ),
        ),
      );
      final text = tester.renderObject<RenderBox>(find.text('D1\nD2'));
      final advance =
          text.localToGlobal(const Offset(0, 31)) -
          text.localToGlobal(Offset.zero);
      final rendered = const KoiTsplRenderer().render(
        KoiLabelDocument(
          elements: [
            const KoiLabelSetupElement(widthMm: 80, heightMm: 50),
            block,
          ],
        ),
      )..throwIfInvalid();
      final second = rendered.chunks
          .map(String.fromCharCodes)
          .singleWhere(
            (line) => line.startsWith('BLOCK ') && line.endsWith('"D2"\r\n'),
          );
      final fields = second.substring('BLOCK '.length).split(',');
      expect(advance.dx, closeTo(int.parse(fields[0]) - block.x, 0.01));
      expect(advance.dy, closeTo(int.parse(fields[1]) - block.y, 0.01));
      expect(advance.dx, closeTo(rotation == 90 ? -31 : 31, 0.01));
    }
  });

  // ════════════════════════════════════════════════════════════
  //  Ticket Preview (Flow Layout / 小票预览)
  // ════════════════════════════════════════════════════════════

  group('KoiPreviewRenderer ticket', () {
    testWidgets('columns and dividers share the reduced receipt width', (
      tester,
    ) async {
      const document = KoiTicketDocument(
        paperSize: KoiPaperSize(widthMm: 58, widthDots: 320),
        codePage: KoiCodePage.wpc1252,
        elements: [
          KoiLeftMarginElement(dots: 60),
          KoiTextRowElement(columns: [KoiTextColumn(text: 'Total ¥')]),
          KoiDividerElement(),
          KoiLeftMarginElement(),
          KoiDividerElement(),
        ],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KoiPreviewRenderer.build(
              document: document,
              paperWidthPx: 320,
            ),
          ),
        ),
      );
      expect(find.text('Total ¥${' ' * 14}'), findsOneWidget);
      expect(find.text('-' * 21), findsOneWidget);
      expect(find.text('-' * 26), findsOneWidget);
    });

    testWidgets('renders empty ticket document', (tester) async {
      const doc = KoiTicketDocument(elements: []);
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.byType(Column), findsOneWidget);
    });

    testWidgets('renders TextElement', (tester) async {
      const doc = KoiTicketDocument(elements: [KoiTextElement(text: '测试文本')]);
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.text('测试文本'), findsOneWidget);
    });

    testWidgets('renders TextElement with bold and size', (tester) async {
      const doc = KoiTicketDocument(
        elements: [
          KoiTextElement(text: 'Bold', bold: true, size: KoiTextSize.size2),
        ],
      );
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(
        find.byWidgetPredicate((w) => w is Text && w.data?.trim() == 'Bold'),
        findsOneWidget,
      );
    });

    testWidgets('renders TextElement with reverse', (tester) async {
      const doc = KoiTicketDocument(
        elements: [
          KoiTextElement(
            text: 'Reversed',
            reverse: true,
            align: KoiTextAlign.center,
          ),
        ],
      );
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.text('Reversed'), findsOneWidget);
    });

    testWidgets('renders TextElement with right alignment', (tester) async {
      const doc = KoiTicketDocument(
        elements: [KoiTextElement(text: 'Right', align: KoiTextAlign.right)],
      );
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(
        find.byWidgetPredicate((w) => w is Text && w.data?.trim() == 'Right'),
        findsOneWidget,
      );
    });

    testWidgets(
      'renders TextElement with different width and height scales (stretchY)',
      (tester) async {
        const doc = KoiTicketDocument(
          elements: [
            KoiTextElement(
              text: 'Stretched',
              widthSize: KoiTextSize.size1,
              heightSize: KoiTextSize.size2,
            ),
          ],
        );
        final widget = KoiPreviewRenderer.build(
          document: doc,
          paperWidthPx: 384,
        );
        await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
        expect(find.text('Stretched'), findsOneWidget);
      },
    );

    testWidgets('renders TextElement with all sizes', (tester) async {
      const doc = KoiTicketDocument(
        elements: [
          KoiTextElement(text: 'S1'),
          KoiTextElement(text: 'S2', size: KoiTextSize.size2),
          KoiTextElement(text: 'S3', size: KoiTextSize.size3),
          KoiTextElement(text: 'S4', size: KoiTextSize.size4),
          KoiTextElement(text: 'S5', size: KoiTextSize.size5),
          KoiTextElement(text: 'S6', size: KoiTextSize.size6),
          KoiTextElement(text: 'S7', size: KoiTextSize.size7),
          KoiTextElement(text: 'S8', size: KoiTextSize.size8),
        ],
      );
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: widget),
          ),
        ),
      );
      expect(find.text('S1'), findsOneWidget);
      expect(find.text('S8'), findsOneWidget);
    });

    testWidgets('renders TextRowElement', (tester) async {
      const doc = KoiTicketDocument(
        elements: [
          KoiTextRowElement(
            columns: [
              KoiTextColumn(text: 'Left', ratio: 6),
              KoiTextColumn(
                text: 'Center',
                ratio: 3,
                align: KoiTextAlign.center,
              ),
              KoiTextColumn(text: 'Right', ratio: 3, align: KoiTextAlign.right),
            ],
          ),
        ],
      );
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(
        find.byWidgetPredicate((w) => w is Text && w.data?.trim() == 'Left'),
        findsOneWidget,
      );
      expect(
        find.byWidgetPredicate((w) => w is Text && w.data?.trim() == 'Right'),
        findsOneWidget,
      );
    });

    testWidgets('renders TextRowElement with bold column', (tester) async {
      const doc = KoiTicketDocument(
        elements: [
          KoiTextRowElement(
            columns: [KoiTextColumn(text: 'Bold', ratio: 6, bold: true)],
          ),
        ],
      );
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(
        find.byWidgetPredicate((w) => w is Text && w.data?.trim() == 'Bold'),
        findsOneWidget,
      );
    });

    testWidgets('renders QrCodeElement', (tester) async {
      const doc = KoiTicketDocument(
        elements: [KoiQrCodeElement(data: 'https://example.com')],
      );
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.byType(QrImageView), findsOneWidget);
    });

    testWidgets('renders BarcodeElement', (tester) async {
      const doc = KoiTicketDocument(
        elements: [KoiBarcodeElement(data: '123456789')],
      );
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.byType(BarcodeWidget), findsOneWidget);
    });

    testWidgets('renders DividerElement', (tester) async {
      const doc = KoiTicketDocument(elements: [KoiDividerElement()]);
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.byType(Column), findsOneWidget);
    });

    testWidgets('renders DividerElement with custom char', (tester) async {
      const doc = KoiTicketDocument(elements: [KoiDividerElement(char: '=')]);
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.byType(Column), findsOneWidget);
    });

    testWidgets('renders SpacerElement', (tester) async {
      const doc = KoiTicketDocument(elements: [KoiSpacerElement(lines: 3)]);
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.byType(SizedBox), findsWidgets);
    });

    testWidgets('renders CutElement', (tester) async {
      const doc = KoiTicketDocument(elements: [KoiCutElement()]);
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      // Cut renders a dashed line + scissors icon
      expect(find.byType(Column), findsOneWidget);
    });

    testWidgets('renders TicketImageElement', (tester) async {
      // 1x1 红色 PNG (最小有效 PNG)
      final pngBytes = Uint8List.fromList([
        137,
        80,
        78,
        71,
        13,
        10,
        26,
        10,
        0,
        0,
        0,
        13,
        73,
        72,
        68,
        82,
        0,
        0,
        0,
        1,
        0,
        0,
        0,
        1,
        8,
        2,
        0,
        0,
        0,
        144,
        119,
        83,
        222,
        0,
        0,
        0,
        12,
        73,
        68,
        65,
        84,
        120,
        156,
        99,
        96,
        96,
        96,
        0,
        0,
        0,
        4,
        0,
        1,
        246,
        23,
        56,
        85,
        0,
        0,
        0,
        0,
        73,
        69,
        78,
        68,
        174,
        66,
        96,
        130,
      ]);
      final doc = KoiTicketDocument(
        elements: [
          KoiTicketImageElement(
            imageBytes: pngBytes,
          ),
        ],
      );
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.byType(Image), findsOneWidget);
    });

    testWidgets('renders complex document with multiple elements', (
      tester,
    ) async {
      const doc = KoiTicketDocument(
        elements: [
          KoiTextElement(
            text: 'Header',
            bold: true,
            align: KoiTextAlign.center,
          ),
          KoiDividerElement(),
          KoiTextRowElement(
            columns: [
              KoiTextColumn(text: 'Item', ratio: 6),
              KoiTextColumn(text: '10.00', ratio: 6, align: KoiTextAlign.right),
            ],
          ),
          KoiSpacerElement(),
          KoiQrCodeElement(data: 'https://pay.example.com'),
          KoiCutElement(),
        ],
      );
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.text('Header'), findsOneWidget);
      expect(
        find.byWidgetPredicate((w) => w is Text && w.data?.trim() == 'Item'),
        findsOneWidget,
      );
    });

    testWidgets('renders with custom parameters', (tester) async {
      const doc = KoiTicketDocument(elements: [KoiTextElement(text: 'Custom')]);
      final widget = KoiPreviewRenderer.build(
        document: doc,
        paperWidthPx: 300,
        backgroundColor: Colors.grey,
        textColor: Colors.blue,
      );
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.text('Custom'), findsOneWidget);
    });

    testWidgets('renders ForEachElement silently (passthrough)', (
      tester,
    ) async {
      const doc = KoiTicketDocument(
        elements: [
          KoiTicketForEachElement(
            listKey: 'items',
            templates: [KoiTextElement(text: '{{name}}')],
          ),
        ],
      );
      // ForEach isn't rendered in preview, it should pass through silently
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.byType(Column), findsOneWidget);
    });
  });

  // ════════════════════════════════════════════════════════════
  //  Label Preview (Positioned Layout / 标签预览)
  // ════════════════════════════════════════════════════════════

  group('KoiPreviewRenderer label', () {
    testWidgets('renders label document with setup', (tester) async {
      const doc = KoiLabelDocument(
        elements: [KoiLabelSetupElement(widthMm: 60, heightMm: 40)],
      );
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.byType(Stack), findsWidgets);
    });

    testWidgets('renders positioned text', (tester) async {
      const doc = KoiLabelDocument(
        elements: [
          KoiLabelSetupElement(widthMm: 60, heightMm: 40),
          KoiPositionedTextElement(x: 10, y: 10, text: 'Label Text'),
        ],
      );
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.text('Label Text'), findsOneWidget);
    });

    testWidgets('renders positioned barcode', (tester) async {
      const doc = KoiLabelDocument(
        elements: [
          KoiLabelSetupElement(widthMm: 60, heightMm: 40),
          KoiPositionedBarcodeElement(
            x: 10,
            y: 10,
            data: 'BC123',
            height: 50,
          ),
        ],
      );
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.byType(BarcodeWidget), findsOneWidget);
    });

    testWidgets('renders positioned QR code', (tester) async {
      const doc = KoiLabelDocument(
        elements: [
          KoiLabelSetupElement(widthMm: 60, heightMm: 40),
          KoiPositionedQrCodeElement(
            x: 10,
            y: 10,
            data: 'qr-data',
            cellSize: 4,
          ),
        ],
      );
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.byType(QrImageView), findsOneWidget);
    });

    testWidgets('renders box element', (tester) async {
      const doc = KoiLabelDocument(
        elements: [
          KoiLabelSetupElement(widthMm: 60, heightMm: 40),
          KoiLabelBoxElement(x: 5, y: 5, width: 50, height: 30),
        ],
      );
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.byType(Stack), findsWidgets);
    });

    testWidgets('renders reverse element', (tester) async {
      const doc = KoiLabelDocument(
        elements: [
          KoiLabelSetupElement(widthMm: 60, heightMm: 40),
          KoiLabelReverseElement(x: 10, y: 10, width: 30, height: 20),
        ],
      );
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.byType(Stack), findsWidgets);
      expect(find.byType(CustomPaint), findsWidgets);
    });

    testWidgets('renders empty label document', (tester) async {
      const doc = KoiLabelDocument(elements: []);
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.byType(Stack), findsWidgets);
    });

    testWidgets('renders complex label with all elements', (tester) async {
      const doc = KoiLabelDocument(
        elements: [
          KoiLabelSetupElement(widthMm: 80, heightMm: 50),
          KoiPositionedTextElement(x: 5, y: 5, text: '标题', bold: true),
          KoiPositionedBarcodeElement(
            x: 5,
            y: 30,
            data: 'BC-001',
            height: 40,
          ),
          KoiPositionedQrCodeElement(
            x: 200,
            y: 5,
            data: 'https://qr.test',
            cellSize: 3,
          ),
          KoiLabelBoxElement(x: 0, y: 0, width: 300, height: 200, thickness: 1),
          KoiLabelReverseElement(x: 10, y: 10, width: 50, height: 20),
        ],
      );
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.text('标题'), findsOneWidget);
      expect(find.byType(BarcodeWidget), findsOneWidget);
    });

    testWidgets('renders with custom colors', (tester) async {
      const doc = KoiLabelDocument(
        elements: [KoiPositionedTextElement(x: 0, y: 0, text: 'Color Test')],
      );
      final widget = KoiPreviewRenderer.build(
        document: doc,
        paperWidthPx: 384,
        backgroundColor: Colors.black,
        textColor: Colors.white,
      );
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.text('Color Test'), findsOneWidget);
    });

    testWidgets('renders ForEachElement silently in label', (tester) async {
      const doc = KoiLabelDocument(
        elements: [
          KoiLabelForEachElement(
            listKey: 'items',
            templates: [KoiPositionedTextElement(x: 0, y: 0, text: '{{name}}')],
          ),
        ],
      );
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.byType(Stack), findsWidgets);
    });

    testWidgets('renders BlockTextElement in label', (tester) async {
      const doc = KoiLabelDocument(
        elements: [
          KoiLabelBlockTextElement(
            x: 10,
            y: 20,
            width: 200,
            height: 80,
            text: 'Block Text Preview',
            align: 1, // center
            space: 2,
          ),
        ],
      );
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      final text = tester.widgetList<Text>(find.byType(Text)).single;
      expect(text.data!.replaceAll('\n', ''), 'Block Text Preview');
      expect(text.data, contains('\n'));
      expect(text.textAlign, TextAlign.center);
    });

    testWidgets('renders CircleElement in label', (tester) async {
      const doc = KoiLabelDocument(
        elements: [
          KoiLabelCircleElement(x: 10, y: 10, diameter: 50, thickness: 3),
        ],
      );
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.byType(Container), findsWidgets);
    });

    testWidgets('renders EllipseElement in label', (tester) async {
      const doc = KoiLabelDocument(
        elements: [
          KoiLabelEllipseElement(
            x: 10,
            y: 10,
            width: 80,
            height: 40,
          ),
        ],
      );
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.byType(Container), findsWidgets);
    });

    testWidgets('renders DiagonalElement in label', (tester) async {
      const doc = KoiLabelDocument(
        elements: [
          KoiLabelDiagonalElement(
            x: 10,
            y: 10,
            xEnd: 100,
            yEnd: 100,
          ),
        ],
      );
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.byType(CustomPaint), findsWidgets);
    });

    testWidgets('renders Pdf417Element in label', (tester) async {
      const doc = KoiLabelDocument(
        elements: [
          KoiLabelPdf417Element(
            x: 10,
            y: 10,
            data: 'PDF417_TEST_DATA',
            height: 80,
          ),
        ],
      );
      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.byType(BarcodeWidget), findsWidgets);
    });
  });
}
