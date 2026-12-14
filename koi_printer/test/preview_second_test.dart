import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:material_ui/material_ui.dart';

const _setup = KoiLabelSetupElement(widthMm: 40, heightMm: 20);
const _bar = KoiLabelLineElement(x: 32, y: 25, width: 26, height: 15);

class _Paper {
  const _Paper(this.width, this.height, this.pixels);

  final int width;
  final int height;
  final ByteData pixels;

  bool ink(int x, int y) => pixels.getUint8((y * width + x) * 4 + 1) < 128;

  // Scan the paper itself so a decorative padding, translation or an
  // incorrect clipping edge cannot be hidden by the widget's local bounds.
  List<int> blackXs(int y) => [
    for (var x = 0; x < width; x++)
      if (ink(x, y)) x,
  ];
  List<int> blackYs(int x) => [
    for (var y = 0; y < height; y++)
      if (ink(x, y)) y,
  ];
}

List<int> _interval(int start, int count) =>
    List.generate(count, (i) => start + i);

Future<_Paper> _capture(
  WidgetTester tester,
  KoiLabelDocument label,
  KoiCommandProtocol protocol,
  int expectedWidth,
) async {
  final key = GlobalKey();
  await tester.pumpWidget(
    MaterialApp(
      home: Align(
        alignment: Alignment.topLeft,
        child: RepaintBoundary(
          key: key,
          child: KoiPreviewRenderer.build(
            document: label,
            labelProtocol: protocol,
            paperWidthPx: 400,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final paper = await tester.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(
      pixelRatio: expectedWidth / boundary.size.width,
    );
    try {
      return _Paper(image.width, image.height, (await image.toByteData())!);
    } finally {
      image.dispose();
    }
  });
  return paper!;
}

void main() {
  for (final (protocol, dpi, width) in [
    (KoiCommandProtocol.tspl, 203, 320),
    (KoiCommandProtocol.tspl, 300, 480),
    (KoiCommandProtocol.tspl, 600, 960),
    (KoiCommandProtocol.zpl, 203, 320),
    (KoiCommandProtocol.zpl, 300, 480),
  ]) {
    for (final backward in [false, true]) {
      testWidgets(
        '$protocol $dpi reference and direction (backward=$backward)',
        (tester) async {
          final label = KoiLabelDocument(
            elements: [
              _setup.copyWith(
                dpi: dpi,
                referenceX: 7,
                referenceY: 5,
                direction: backward
                    ? KoiLabelDirection.backward
                    : KoiLabelDirection.forward,
              ),
              _bar,
              const KoiLabelPrintElement(),
            ],
          );
          final paper = await _capture(tester, label, protocol, width);
          // Origin (7,5) plus field (32,25), inverted about the full media
          // rectangle when printing backwards (one coordinate per dot).
          final x = backward ? width - 65 : 39;
          final y = backward ? width ~/ 2 - 45 : 30;
          expect(paper.blackXs(y + 5), _interval(x, 26));
          expect(paper.blackYs(x + 5), _interval(y, 15));
        },
      );
    }
  }

  for (final protocol in [
    KoiCommandProtocol.tspl,
    KoiCommandProtocol.zpl,
    KoiCommandProtocol.cpcl,
  ]) {
    testWidgets('$protocol first and last dot columns remain printable', (
      tester,
    ) async {
      const label = KoiLabelDocument(
        elements: [
          _setup,
          KoiLabelLineElement(x: 0, y: 0, width: 18, height: 9),
          KoiLabelLineElement(x: 304, y: 151, width: 16, height: 9),
          KoiLabelPrintElement(),
        ],
      );
      // 40 mm by 20 mm, 203 dpi. CPCL rounds to 320 by 160 dots.
      final paper = await _capture(tester, label, protocol, 320);
      expect(paper.blackXs(0), _interval(0, 18));
      expect(paper.blackYs(0), _interval(0, 9));
      expect(paper.blackXs(159), _interval(304, 16));
      expect(paper.blackYs(319), _interval(151, 9));
    });
  }
  for (final protocol in [KoiCommandProtocol.tspl, KoiCommandProtocol.cpcl]) {
    testWidgets('$protocol reverse inverts only overlapping pixels', (
      tester,
    ) async {
      const label = KoiLabelDocument(
        elements: [
          _setup,
          KoiLabelLineElement(x: 20, y: 15, width: 60, height: 20),
          KoiLabelReverseElement(x: 45, y: 24, width: 55, height: 20),
          KoiLabelPrintElement(),
        ],
      );
      final paper = await _capture(tester, label, protocol, 320);
      expect(paper.blackXs(20), _interval(20, 60));
      expect(paper.blackXs(29), [..._interval(20, 25), ..._interval(80, 20)]);
      expect(paper.blackXs(39), _interval(45, 55));
      expect(paper.blackXs(45), isEmpty);
    });
  }
  test(
    'unsupported ZPL density reports a setup error before drawing',
    () async {
      final invalid = KoiLabelDocument(
        elements: [
          _setup.copyWith(dpi: 600),
          _bar,
          const KoiLabelPrintElement(),
        ],
      );
      final result = await KoiPreviewRenderer.prepare(
        document: invalid,
        options: const KoiPrintOptions(protocol: KoiCommandProtocol.zpl),
      );
      expect(result.pages, isEmpty);
      expect(
        result.diagnostics.any((d) => d.isError && d.property == 'dpi'),
        isTrue,
        reason: result.diagnostics.toString(),
      );
    },
  );

  testWidgets(
    'TSPL counter, clock and identity use a single preview-only snapshot',
    (tester) async {
      const field = KoiPositionedTextElement(
        x: 160,
        y: 40,
        font: '1',
        tsplDeviceExpression: true,
        tsplAlignment: 3,
        text: r'@60+"-"+@MONTH+"-"+_MODEL$+"-"+@60',
      );
      const state = {'@60': '7', '@MONTH': '12', r'_MODEL$': 'RX'};
      const label = KoiLabelDocument(
        elements: [_setup, field, KoiLabelPrintElement()],
      );
      final saved = label.toJsonString();
      for (final registers in <Map<String, String>>[
        state,
        {...state, '@MONTH': '13'},
        {...state, '@MONTH': '1'},
        {...state, '@60': ''},
        {'@60': '7', '@MONTH': '12'},
        {...state, r'_MODEL$': 'RX\n'},
        state,
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: KoiPreviewRenderer.build(
                document: label,
                paperWidthPx: 400,
                tsplPreviewValues: registers,
              ),
            ),
          ),
        );
        final known = identical(registers, state);
        expect(find.text('7-12-RX-7'), known ? findsOneWidget : findsNothing);
        expect(find.text('（模拟）'), known ? findsOneWidget : findsNothing);
        expect(find.text('变量当前值由打印机决定'), known ? findsNothing : findsOneWidget);
        if (known) {
          // TSPL2 font 1 has 8-dot cells. Only nine glyphs advance the pen.
          // The resource note beneath the paper is 400 px wide. The
          // 40 mm sheet is centered independently above that note.
          const left = (400 - 40 * 3.78) / 2;
          final bounds = tester
              .getRect(find.byType(FittedBox))
              .shift(const Offset(-left, 0));
          expect(bounds.left, closeTo((160 - 9 * 8) * 3.78 / 8, 0.001));
          expect(bounds.right, closeTo(160 * 3.78 / 8, 0.001));
          expect(bounds.top, closeTo(40 * 3.78 / 8, 0.001));
        }
        expect(label.toJsonString(), saved);
      }
    },
  );

  testWidgets(
    'draft variable failures do not leak simulated data across protocols',
    (tester) async {
      for (final protocol in [
        KoiCommandProtocol.tspl,
        KoiCommandProtocol.zpl,
        KoiCommandProtocol.cpcl,
      ]) {
        final field = KoiPositionedTextElement(
          x: 12,
          y: 24,
          text: protocol == KoiCommandProtocol.tspl ? '@61' : '@1',
          tsplDeviceExpression: true,
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Align(
              alignment: Alignment.topLeft,
              child: KoiPreviewRenderer.build(
                document: KoiLabelDocument(elements: [_setup, field]),
                labelProtocol: protocol,
                paperWidthPx: 400,
                tsplPreviewValues: const {
                  '@1': 'DemoValue',
                  '@61': 'DemoValue',
                },
              ),
            ),
          ),
        );
        expect(
          find.text(
            protocol == KoiCommandProtocol.tspl
                ? '设备变量表达式无效'
                : '仅 TSPL 支持设备变量表达式',
          ),
          findsOneWidget,
        );
        expect(find.text('DemoValue'), findsNothing);
        expect(find.text('（模拟）'), findsNothing);
      }
    },
  );

  testWidgets(
    'unsupported TSPL image options differ from absent resource warnings',
    (tester) async {
      const label = KoiLabelDocument(
        elements: [
          _setup,
          KoiRawCommandElement('putbmp 14,19,"logo.bmp",8,255'),
          KoiRawCommandElement('PUTBMP 88,41,"logo.bmp",1'),
          KoiRawCommandElement('PUTPNG 5,5,"MISSING.PNG"'),
          KoiRawCommandElement('PUTPNG 5,5,"BAD.PNG",8'),
          KoiRawCommandElement('PUTBMP 0,2,"OVER.BMP",8,256'),
          KoiRawCommandElement('PUTPCX 65536,0,"OUT.PCX"'),
          KoiRawCommandElement('PUTPCX 1,2,"NOT.PCX"\r\nCLS'),
        ],
      );
      final saved = label.toJsonString();
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: KoiPreviewRenderer.build(
              document: label,
              paperWidthPx: 350,
              tsplResources: KoiTsplPreviewResources(
                images: {'logo.bmp': Uint8List(0)},
              ),
            ),
          ),
        ),
      );
      expect(find.byType(Image), findsNothing);
      for (final note in [
        '未提供设备文件 logo.bmp',
        '未提供设备文件 MISSING.PNG',
        '未执行原始 TSPL 指令',
      ]) {
        expect(find.textContaining(note, findRichText: true), findsOneWidget);
      }
      for (final ignored in ['BAD.PNG', 'OVER.BMP', 'OUT.PCX', 'NOT.PCX']) {
        expect(find.textContaining(ignored, findRichText: true), findsNothing);
      }
      expect(label.toJsonString(), saved);
    },
  );

  test(
    'unmodeled operations preserve sequence and stay out of simulated settings',
    () {
      const ticket = KoiTicketDocument(
        elements: [
          KoiCashDrawerElement(pin: KoiCashDrawerPin.pin5),
          KoiRawBytesElement([27, 64]),
          KoiCutElement(feedLines: 0),
        ],
      );
      expect(KoiPreviewRenderer.deviceActions(ticket), [
        '打开钱箱（引脚 5）',
        '原始字节的设备效果未模拟',
        '走纸 0 行后全切',
      ]);
      final label = KoiLabelDocument(
        elements: [
          _setup.copyWith(cpclSensor: KoiCpclSensor.gap),
          const KoiRawCommandElement('FORM'),
        ],
      );
      expect(
        KoiPreviewRenderer.deviceActions(
          label,
          labelProtocol: KoiCommandProtocol.cpcl,
        ),
        [
          '切换到间隙传感器（影响后续标签）',
          '原始指令的设备效果未模拟',
        ],
      );
      expect(
        KoiPreviewRenderer.deviceActions(
          label,
          labelProtocol: KoiCommandProtocol.zpl,
        ),
        [
          '原始指令的设备效果未模拟',
        ],
      );
    },
  );
}
