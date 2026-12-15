import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/state/editor_state.dart';
import 'package:koi_printer_editor/widgets/left_palette.dart';
import 'package:koi_printer_editor/widgets/right_inspector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

void main() {
  Widget buildTestApp(EditorState state) {
    return MaterialApp(
      home: Scaffold(
        body: ChangeNotifierProvider<EditorState>.value(
          value: state,
          child: const LeftPalette(),
        ),
      ),
    );
  }

  group('LeftPalette Components Tab Tests', () {
    testWidgets('Renders 3 tabs', (tester) async {
      final state = EditorState();
      await tester.pumpWidget(buildTestApp(state));

      expect(find.text('组件库'), findsOneWidget);
      expect(find.text('图层'), findsOneWidget);
      expect(find.text('数据源'), findsOneWidget);
    });

    testWidgets('Adds ticket elements in ticket mode', (tester) async {
      final state = EditorState();
      state.loadManifest(
        const KoiTemplateManifest(
          id: '1',
          name: 'Ticket',
          document: KoiTicketDocument(elements: []),
        ),
        [],
      );
      await tester.pumpWidget(buildTestApp(state));

      final items = [
        '文本 (Text)',
        '多列排版 (TextRow)',
        '分割线 (Divider)',
        '二维码 (QR Code)',
        '条形码 (Barcode)',
        '空白行 (Spacer)',
        '图片 (Image)',
        '切纸 (Cut)',
        '蜂鸣器 (Beep)',
        '走纸 (Feed)',
        '循环列表容器 (ForEach)',
        '原始指令 (Raw)',
      ];
      for (final item in items) {
        final finder = find.text(item);
        if (finder.evaluate().isNotEmpty) {
          await tester.ensureVisible(finder);
          await tester.tap(finder);
          await tester.pumpAndSettle();
        }
      }

      expect(state.elements.length, greaterThan(5));
    });

    testWidgets('ticket raw bytes validate and commit as one undoable edit', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 1300));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final state = EditorState()
        ..loadManifest(
          const KoiTemplateManifest(
            id: '1',
            name: 'Bytes',
            document: KoiTicketDocument(elements: []),
          ),
        );
      addTearDown(state.dispose);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: state,
          child: const MaterialApp(
            home: Scaffold(
              body: Row(
                children: [
                  Expanded(child: LeftPalette()),
                  RightInspector(),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('原始指令 (Raw)'));
      await tester.pumpAndSettle();
      state.selectElement(state.elements.single.id);
      await tester.pumpAndSettle();
      List<int> bytes() =>
          (state.elements.single.element as KoiRawBytesElement).bytes;
      expect(bytes(), isEmpty);
      await tester.tap(find.text('编辑十六进制字节'));
      await tester.pumpAndSettle();
      final field = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      for (final bad in ['', '0', '00 0Z', '1 B', '-1', '0xff']) {
        await tester.enterText(field, bad);
        await tester.tap(find.text('应用字节'));
        await tester.pumpAndSettle();
        expect(find.textContaining('每个字节需'), findsOneWidget);
        expect(bytes(), isEmpty);
      }
      final expected = List.generate(256, (i) => i);
      await tester.enterText(
        field,
        '0001\n${expected.skip(2).map((b) => b.toRadixString(16).padLeft(2, "0")).join(" ")}',
      );
      await tester.tap(find.text('应用字节'));
      await tester.pumpAndSettle();
      expect(bytes(), expected);
      state.undo();
      expect(bytes(), isEmpty);
      state.redo();
      expect(bytes(), expected);
      final manifest = KoiTemplateManifest.fromJson(state.manifest.toJson());
      final doc = manifest.document as KoiTicketDocument;
      expect((doc.elements.single as KoiRawBytesElement).bytes, expected);
      expect(
        const KoiEscPosRenderer().render(doc).chunks.single.sublist(5),
        expected,
      );
    });

    testWidgets('Label loop edits and expands its own children', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1440, 1300));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final state = EditorState()..setExplicitLabelMode(true);
      addTearDown(state.dispose);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: state,
          child: const MaterialApp(
            home: Scaffold(
              body: Row(
                children: [
                  Expanded(child: LeftPalette()),
                  RightInspector(),
                ],
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String label) async {
        final item = find.text(label);
        await tester.ensureVisible(item);
        await tester.tap(item);
        await tester.pumpAndSettle();
      }

      await tap('循环列表容器 (ForEach)');
      final id = state.selectedElementId;
      await tap('绝对文本 (Text)');
      await tap('触发打印 (Print)');
      KoiLabelForEachElement loop() =>
          state.elements.last.element as KoiLabelForEachElement;
      expect(state.elements, hasLength(2)); // Setup and loop
      expect(state.selectedElementId, id);
      expect(loop().templates, hasLength(2));
      state.undo();
      expect(loop().templates.single, isA<KoiPositionedTextElement>());
      state.redo();
      await tester.pumpAndSettle();
      await tap('1. PositionedText');
      await tester.enterText(
        find.widgetWithText(TextFormField, '示例文本'),
        '{{name}}',
      );
      await tester.pumpAndSettle();
      final expanded =
          const KoiTemplateEngine().expand(state.document, {
                'items': [
                  {'name': 'A'},
                  {'name': 'B'},
                ],
              }).document
              as KoiLabelDocument;
      expect(
        expanded.elements.whereType<KoiPositionedTextElement>().map(
          (e) => e.text,
        ),
        ['A', 'B'],
      );
      expect(expanded.elements.whereType<KoiLabelPrintElement>(), hasLength(2));
      await tap('删除循环子项');
      expect(loop().templates.single, isA<KoiLabelPrintElement>());
      state.undo();
      await tester.pumpAndSettle();
      expect(
        (loop().templates.first as KoiPositionedTextElement).text,
        '{{name}}',
      );
      await tap('退出循环，添加顶层组件');
      await tap('绝对文本 (Text)');
      expect(state.elements, hasLength(3));
      expect(state.elements.last.element, isA<KoiPositionedTextElement>());
    });

    testWidgets('Adds label elements in label mode', (tester) async {
      final state = EditorState();
      state.setExplicitLabelMode(true);
      await tester.pumpWidget(buildTestApp(state));

      final items = [
        '纸张设置 (Setup)',
        '绝对文本 (Text)',
        '绝对条码 (Barcode)',
        '绝对二维码 (QR)',
        '矩形框 (Box)',
        '反白区域 (Reverse)',
        '循环列表容器 (ForEach)',
        '绝对图片 (Image)',
        '触发打印 (Print)',
        '直线 (Line)',
        '圆形 (Circle)',
        '椭圆 (Ellipse)',
        '对角线 (Diagonal)',
        '蜂鸣器 (Beep)',
        '走纸 (Feed)',
        'PDF417 (二维)',
        '切纸 (Cut)',
        '原始指令 (Raw)',
      ];
      for (final item in items) {
        final finder = find.text(item);
        if (finder.evaluate().isNotEmpty) {
          await tester.ensureVisible(finder);
          await tester.tap(finder);
          await tester.pumpAndSettle();
        }
      }

      expect(state.elements.length, greaterThan(5));
    });
  });

  group('LeftPalette Layer Tree Tab Tests', () {
    testWidgets('Renders layer tree elements', (tester) async {
      final state = EditorState();
      state.loadTemplate([
        EditorElement(
          id: '1',
          element: const KoiTextElement(text: 'Hello'),
        ),
        EditorElement(
          id: '2',
          element: const KoiTicketForEachElement(
            listKey: 'items',
            templates: [],
          ),
        ),
        EditorElement(id: '3', element: const KoiDividerElement()),
      ]);
      await tester.pumpWidget(buildTestApp(state));

      await tester.tap(find.text('图层'));
      await tester.pumpAndSettle();

      expect(find.text('文本: Hello'), findsWidgets);

      // Select layer
      await tester.tap(find.text('文本: Hello').first);
      await tester.pumpAndSettle();
      expect(state.selectedElementId, '1');
    });

    testWidgets('Renders empty message when canvas is empty', (tester) async {
      final state = EditorState();
      await tester.pumpWidget(buildTestApp(state));
      await tester.tap(find.text('图层'));
      await tester.pumpAndSettle();
      expect(find.text('画布为空'), findsOneWidget);
    });
  });

  group('LeftPalette Data Schema Tab Tests', () {
    testWidgets('Renders data schema fields', (tester) async {
      final state = EditorState();
      state.loadManifest(
        const KoiTemplateManifest(
          id: '1',
          name: 'Ticket',
          document: KoiTicketDocument(elements: []),
          schema: [
            KoiTemplateField(
              key: 'price',
              label: 'Price',
            ),
          ],
        ),
        [],
      );
      await tester.pumpWidget(buildTestApp(state));

      await tester.tap(find.text('数据源'));
      await tester.pumpAndSettle();

      expect(find.text('{{price}}'), findsOneWidget);

      // Edit field
      await tester.tap(find.byIcon(Icons.edit).first);
      await tester.pumpAndSettle();
      expect(find.text('编辑字段'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'Updated Price');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(state.schema.first.label, 'Updated Price');

      // Delete field
      await tester.tap(find.byIcon(Icons.delete).first);
      await tester.pumpAndSettle();
      expect(state.schema.length, 0);

      // Add field
      await tester.tap(find.byTooltip('添加字段'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'newKey');
      await tester.enterText(find.byType(TextField).last, 'New Label');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(state.schema.length, 1);
    });
  });
}
