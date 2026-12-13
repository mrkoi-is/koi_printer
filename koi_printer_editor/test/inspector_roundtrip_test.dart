import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/koi_printer_editor.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('label setup inspector writes settings for each label protocol', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final protocol in [
      KoiCommandProtocol.tspl,
      KoiCommandProtocol.cpcl,
      KoiCommandProtocol.zpl,
    ]) {
      final state = EditorState(
        initialElements: [
          EditorElement(
            id: 'setup',
            element: const KoiLabelSetupElement(widthMm: 80, heightMm: 50),
          ),
          EditorElement(
            id: 'text',
            element: const KoiPositionedTextElement(x: 20, y: 20, text: 'A'),
          ),
        ],
      );
      state.setTargetProtocol(protocol);
      state.selectElement('setup');
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: state,
          child: const MaterialApp(home: Scaffold(body: RightInspector())),
        ),
      );
      Future<void> enter(String label, String value) async {
        final field = find.widgetWithText(TextFormField, label);
        await tester.ensureVisible(field);
        await tester.enterText(field, value);
        await tester.pump();
      }

      Future<void> select<T>(String label, String value) async {
        final field = find.widgetWithText(DropdownButtonFormField<T>, label);
        await tester.ensureVisible(field);
        await tester.tap(field);
        await tester.pumpAndSettle();
        await tester.tap(find.text(value).last);
        await tester.pumpAndSettle();
      }

      final List<String> expected;
      switch (protocol) {
        case KoiCommandProtocol.tspl:
          await select<KoiLabelPaperType>('纸张类型', '黑标纸');
          await enter('黑标高度 (mm)', '5');
          await select<KoiLabelDirection>('打印方向', '反向');
          await enter('原点 X (点)', '9');
          await select<String>('字符代码页', 'ISO-8859-1');
          await enter('速度 (英寸/秒)', '3.5');
          await enter('打印浓度 (0–15)', '11');
          expected = [
            'BLINE 5 mm,0 mm',
            'DIRECTION 1',
            'DENSITY 11',
            'SPEED 3.5',
            'REFERENCE 9,0',
            'CODEPAGE 8859-1',
          ];
        case KoiCommandProtocol.cpcl:
          await select<String>('字符代码页', 'ASCII');
          await enter('速度等级 (0–5)', '0');
          await enter('浓度调整 (−100–200)', '-30');
          expected = ['ENCODING ASCII', 'SPEED 0', 'TONE -30'];
        case KoiCommandProtocol.zpl:
          await enter('打印分辨率 (DPI)', '300');
          await enter('原点 X (点)', '8');
          await select<KoiLabelDirection>('打印方向', '反向');
          expected = ['^PW960^LL600,Y', '^LH8,0', '^POI'];
        case KoiCommandProtocol.escPos:
          throw StateError('Expected a label protocol');
      }
      final result = KoiPrinterFactory.createRenderer(
        protocol,
      ).render(state.document)..throwIfInvalid();
      final lines = result.chunks
          .map(String.fromCharCodes)
          .join()
          .split(RegExp(r'\r?\n'));
      expect(lines, containsAllInOrder(expected));
      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
    }
  });

  testWidgets('TSPL paragraph properties reach the native BLOCK command', (
    tester,
  ) async {
    final state = EditorState(
      initialElements: [
        EditorElement(
          id: 'setup',
          element: const KoiLabelSetupElement(widthMm: 80, heightMm: 60),
        ),
        EditorElement(
          id: 'block',
          element: const KoiLabelBlockTextElement(
            x: 100,
            y: 80,
            width: 120,
            height: 80,
            text: 'Row',
          ),
        ),
      ],
    );
    addTearDown(state.dispose);
    state.setTargetProtocol(KoiCommandProtocol.tspl);
    state.selectElement('block');
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(home: Scaffold(body: RightInspector())),
      ),
    );
    Future<void> enter(String label, String value) async {
      final field = find.widgetWithText(TextFormField, label);
      await tester.ensureVisible(field);
      await tester.enterText(field, value);
      await tester.pump();
    }

    Future<void> select(String label, String value) async {
      final field = find.widgetWithText(DropdownButtonFormField<int>, label);
      await tester.ensureVisible(field);
      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.tap(find.text(value).last);
      await tester.pumpAndSettle();
    }

    await enter('字体名称', '3');
    await enter('横向倍率 (1–10)', '2');
    await enter('纵向倍率 (1–10)', '3');
    await enter('行距增量 (点)', '-2');
    await select('段落旋转角度', '90°');
    await select('段落对齐', '居中');
    final fit = find.widgetWithText(CheckboxListTile, '缩小字号以适应区域');
    await tester.ensureVisible(fit);
    await tester.tap(fit);
    await tester.pumpAndSettle();

    final output = const KoiTsplRenderer().render(state.document)
      ..throwIfInvalid();
    expect(
      output.chunks.map(String.fromCharCodes),
      contains(
        'BLOCK 100,80,120,80,"3",90,2,3,-2,2,1,"Row"\r\n',
      ),
    );
    state.undo();
    await tester.pump();
    expect(tester.widget<CheckboxListTile>(fit).value, isFalse);
    state.setTargetProtocol(KoiCommandProtocol.cpcl);
    await tester.pump();
    expect(
      find.widgetWithText(DropdownButtonFormField<int>, '段落对齐'),
      findsNothing,
    );
    expect(fit, findsNothing);
  });

  testWidgets('CPCL QR inspector configures vertical orientation and ECC', (
    tester,
  ) async {
    final state = EditorState(
      initialElements: [
        EditorElement(
          id: 'setup',
          element: const KoiLabelSetupElement(widthMm: 80, heightMm: 80),
        ),
        EditorElement(
          id: 'qr',
          element: const KoiPositionedQrCodeElement(
            x: 60,
            y: 320,
            data: 'ABC',
          ),
        ),
      ],
    );
    addTearDown(state.dispose);
    state.setTargetProtocol(KoiCommandProtocol.cpcl);
    state.selectElement('qr');
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(home: Scaffold(body: RightInspector())),
      ),
    );
    await tester.enterText(
      find.widgetWithText(TextField, '单元格大小 (模块宽度)'),
      '12',
    );
    final ecc = find.widgetWithText(DropdownButtonFormField<String>, '纠错等级');
    await tester.ensureVisible(ecc);
    await tester.tap(ecc);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Q').last);
    await tester.pumpAndSettle();
    final rotation = find.widgetWithText(DropdownButtonFormField<int>, '旋转角度');
    await tester.ensureVisible(rotation);
    await tester.tap(rotation);
    await tester.pumpAndSettle();
    expect(find.text('180°'), findsNothing);
    await tester.tap(find.text('90°').last);
    await tester.pumpAndSettle();
    final result = const KoiCpclRenderer().render(state.document)
      ..throwIfInvalid();
    expect(
      result.chunks.map(String.fromCharCodes),
      containsAllInOrder([
        'VBARCODE QR 60 320 M 2 U 12\r\n',
        'QA,ABC\r\n',
        'ENDQR\r\n',
      ]),
    );
  });

  testWidgets('TSPL inspector stores PDF417 row and text options', (
    tester,
  ) async {
    final state = EditorState(
      initialElements: [
        EditorElement(
          id: 'setup',
          element: const KoiLabelSetupElement(widthMm: 80, heightMm: 50),
        ),
        EditorElement(
          id: 'target',
          element: const KoiLabelPdf417Element(
            x: 5,
            y: 5,
            width: 400,
            height: 120,
            data: 'TEST',
          ),
        ),
      ],
    );
    state.selectElement('target');
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(home: Scaffold(body: RightInspector())),
      ),
    );
    for (final (label, text) in const [
      ('行数 (0 为自动)', '10'),
      ('TSPL PDF417 选项', 'U5,10,16'),
    ]) {
      final field = find.widgetWithText(TextField, label);
      await tester.ensureVisible(field);
      await tester.enterText(field, text);
      await tester.pump();
    }
    final result = const KoiTsplRenderer().render(state.document);
    expect(result.diagnostics, isEmpty);
    expect(
      result.chunks.map(String.fromCharCodes),
      contains('PDF417 5,5,400,120,0,U5,10,16,R10,"TEST"\r\n'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });

  testWidgets('CPCL inspector sets PDF417 module, compaction and rotation', (
    tester,
  ) async {
    final state = EditorState(
      initialElements: [
        EditorElement(
          id: 'setup',
          element: const KoiLabelSetupElement(widthMm: 80, heightMm: 80),
        ),
        EditorElement(
          id: 'pdf',
          element: const KoiLabelPdf417Element(
            x: 40,
            y: 400,
            data: 'A"B',
            rows: 15,
          ),
        ),
      ],
    );
    addTearDown(state.dispose);
    state.setTargetProtocol(KoiCommandProtocol.cpcl);
    state.selectElement('pdf');
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(home: Scaffold(body: RightInspector())),
      ),
    );
    final field = find.widgetWithText(TextField, 'CPCL PDF417 选项');
    await tester.ensureVisible(field);
    await tester.enterText(field, 'XD3,YD7,B1');
    final rotation = find.widgetWithText(
      DropdownButtonFormField<int>,
      'PDF417 旋转角度',
    );
    await tester.ensureVisible(rotation);
    await tester.tap(rotation);
    await tester.pumpAndSettle();
    await tester.tap(find.text('90°').last);
    await tester.pumpAndSettle();
    final result = const KoiCpclRenderer().render(state.document)
      ..throwIfInvalid();
    expect(
      result.chunks.map(String.fromCharCodes),
      containsAllInOrder([
        'VBARCODE PDF-417 40 400 XD 3 YD 7 C 3 R 15 S 1 B1\r\n',
        'A"B\r\n',
        'ENDPDF\r\n',
      ]),
    );
  });

  final fixtures = <KoiPrintElement>[
    const KoiTextElement(
      text: 'A',
      widthSize: KoiTextSize.size3,
      heightSize: KoiTextSize.size4,
      underlineStyle: KoiUnderlineStyle.thick,
    ),
    const KoiBarcodeElement(data: '123'),
    const KoiQrCodeElement(data: 'QR'),
    const KoiTextRowElement(columns: [KoiTextColumn(text: 'Column')]),
    const KoiTicketForEachElement(listKey: 'items', templates: []),
    const KoiLabelSetupElement(
      widthMm: 40,
      heightMm: 30,
      paperType: KoiLabelPaperType.blackMark,
      blackMarkMm: 3,
      dpi: 300,
    ),
    const KoiPositionedTextElement(x: 10, y: 10, text: 'Label'),
    const KoiPositionedBarcodeElement(
      x: 10,
      y: 10,
      data: '123',
      rotation: 90,
      readable: 0,
      narrow: 3,
      wide: 6,
    ),
    const KoiPositionedQrCodeElement(
      x: 10,
      y: 10,
      data: 'QR',
      eccLevel: 'H',
      rotation: 90,
    ),
    const KoiLabelBoxElement(x: 10, y: 10, width: 30, height: 40),
    const KoiLabelReverseElement(x: 10, y: 10, width: 30, height: 40),
    const KoiLabelLineElement(x: 10, y: 10, width: 30, height: 2),
    const KoiLabelCircleElement(x: 10, y: 10, diameter: 30),
    const KoiLabelEllipseElement(x: 10, y: 10, width: 30, height: 40),
    const KoiLabelDiagonalElement(x: 10, y: 10, xEnd: 30, yEnd: 40),
    const KoiLabelBlockTextElement(
      x: 10,
      y: 10,
      width: 100,
      height: 80,
      text: 'Block',
    ),
    const KoiLabelPdf417Element(
      x: 10,
      y: 10,
      width: 100,
      height: 80,
      data: 'PDF',
    ),
    KoiLabelImageElement(
      x: 10,
      y: 10,
      imageBytes: Uint8List(0),
      width: 40,
      threshold: 88,
      ditherMode: KoiImageDitherMode.floydSteinberg,
    ),
    const KoiLabelPrintElement(),
    const KoiLabelFeedElement(dots: 20),
    const KoiLabelBeepElement(),
    const KoiRawCommandElement('RAW'),
    const KoiLabelForEachElement(listKey: 'items', templates: []),
  ];
  for (final element in fixtures) {
    testWidgets(
      'EDT-02/06 ${element.runtimeType} controls preserve other fields and support undo',
      (tester) async {
        final state = EditorState(
          initialElements: [EditorElement(id: 'target', element: element)],
        );
        state.selectElement('target');
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: state,
            child: const MaterialApp(home: Scaffold(body: RightInspector())),
          ),
        );
        Map<String, dynamic> json() => switch (state.document) {
          final KoiTicketDocument d => koiTicketElementToJson(
            d.elements.single,
          ),
          final KoiLabelDocument d => koiLabelElementToJson(d.elements.single),
        };
        final original = json();
        final fields = find.byType(TextFormField);
        for (var i = 0; i < fields.evaluate().length; i++) {
          final before = json();
          final field = tester.widget<TextFormField>(fields.at(i));
          field.onChanged?.call('27');
          await tester.pump();
          final after = json();
          expect(
            after.keys
                .where((key) => after[key].toString() != before[key].toString())
                .length,
            lessThanOrEqualTo(1),
            reason: 'Single-field editing must not reset unrelated properties',
          );
          if (state.canUndo) {
            state.undo();
            await tester.pump();
            expect(json(), before);
          }
        }
        for (final widget in List<Widget>.from(
          find
              .byWidgetPredicate((w) => w is Slider || w is SwitchListTile)
              .evaluate()
              .map((e) => e.widget),
        )) {
          final before = json();
          if (widget is Slider) {
            widget.onChanged?.call(widget.min);
            await tester.pump();
            widget.onChanged?.call(widget.max);
          }
          if (widget is SwitchListTile) widget.onChanged?.call(!widget.value);
          await tester.pump();
          while (state.canUndo) {
            state.undo();
            await tester.pump();
          }
          expect(json(), original);
          expect(before.keys, original.keys);
        }
        final alignmentButtons = find.byType(SegmentedButton<KoiTextAlign>);
        for (var i = 0; i < alignmentButtons.evaluate().length; i++) {
          for (final alignment in KoiTextAlign.values) {
            tester
                .widget<SegmentedButton<KoiTextAlign>>(alignmentButtons.at(i))
                .onSelectionChanged
                ?.call({alignment});
            await tester.pump();
            while (state.canUndo) {
              state.undo();
              await tester.pump();
            }
            expect(json(), original);
          }
        }
        // Exercise dropdown choices as users change and undo settings.
        final dropdowns = find.byWidgetPredicate(
          (w) => w is DropdownButton<dynamic>,
        );
        for (var i = 0; i < dropdowns.evaluate().length; i++) {
          final dropdown = tester.widget<DropdownButton<dynamic>>(
            dropdowns.at(i),
          );
          final values = dropdown.items!.map((item) => item.value).toList();
          for (final value in values) {
            final current = tester.widget<DropdownButton<dynamic>>(
              dropdowns.at(i),
            );
            current.onChanged?.call(value);
            await tester.pump();
            while (state.canUndo) {
              state.undo();
              await tester.pump();
            }
            expect(json(), original);
          }
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        state.dispose();
      },
    );
  }
}
