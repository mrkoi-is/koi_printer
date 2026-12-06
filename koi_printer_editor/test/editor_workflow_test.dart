import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/koi_printer_editor.dart';
import 'package:koi_printer_editor/state/editor_command.dart';
import 'package:koi_printer_editor/widgets/remote_print_dialog.dart';
import 'package:koi_printer_editor/widgets/template_gallery_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget host(EditorState state, Widget child) => ChangeNotifierProvider.value(
  value: state,
  child: MaterialApp(home: Scaffold(body: child)),
);
Future<void> wide(WidgetTester tester) async {
  tester.view.resetPhysicalSize();
  tester.view.physicalSize = const Size(1800, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  testWidgets(
    'full editor screen rejects duplicate schema keys without throwing',
    (tester) async {
      await wide(tester);
      final state = EditorState();
      state.addSchemaField(const KoiTemplateField(key: 'name', label: 'Name'));
      await tester.pumpWidget(host(state, const EditorScreen()));
      await tester.tap(find.text('数据源'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('添加字段'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'name');
      await tester.enterText(find.byType(TextField).at(1), 'Duplicate');
      await tester.tap(find.text('保存'));
      await tester.pump();
      expect(find.textContaining('已存在'), findsOneWidget);
      expect(state.schema.length, 1);
      expect(tester.takeException(), isNull);
      await tester.enterText(find.byType(TextField).at(0), 'newName');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(state.schema.map((f) => f.key), ['name', 'newName']);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
    },
  );
  testWidgets(
    'EDT-01/07 toolbar metadata, mock data, paper, export and local save roundtrip',
    (tester) async {
      await wide(tester);
      final state = EditorState(
        initialElements: [
          EditorElement(
            id: 'text',
            element: const KoiTextElement(text: 'Hello'),
          ),
        ],
      );
      await tester.pumpWidget(host(state, const TopToolbar()));
      await tester.tap(find.byTooltip('模板基础设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pump();
      expect(find.text('模板 ID 和名称不能为空'), findsOneWidget);
      final inputs = find.byType(TextField);
      for (var i = 0; i < 4; i++) {
        await tester.enterText(
          inputs.at(i),
          ['template', 'My template', 'local', 'Description'][i],
        );
      }
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(state.currentManifestId, 'template');
      await tester.tap(find.byTooltip('配置测试数据 (Mock Data)'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'broken');
      await tester.tap(find.text('应用'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), '[]');
      await tester.tap(find.text('应用'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), '{"x":27}');
      await tester.tap(find.text('应用'));
      await tester.pumpAndSettle();
      expect(state.mockData, {'x': 27});
      tester
          .widget<DropdownButton<KoiPaperSize>>(
            find.byType(DropdownButton<KoiPaperSize>),
          )
          .onChanged!(KoiPaperSize.mm58);
      await tester.pump();
      expect(
        (state.document as KoiTicketDocument).paperSize,
        KoiPaperSize.mm58,
      );
      await tester.tap(find.byTooltip('撤销'));
      await tester.pump();
      await tester.tap(find.byTooltip('重做'));
      await tester.pump();
      await tester.tap(find.text('导出模板'));
      await tester.pumpAndSettle();
      final exported = tester
          .widget<SelectableText>(find.byType(SelectableText))
          .data!;
      expect(
        KoiTemplateManifest.fromJsonString(exported).toJson(),
        state.manifest.toJson(),
      );
      await tester.tap(find.text('复制 JSON'));
      await tester.pump();
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存到本地模板库'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认保存'));
      await tester.pumpAndSettle();
      expect(
        (await state.repository.list()).single.toJson(),
        state.manifest.toJson(),
      );
      await tester.tap(find.text('真机打样'));
      await tester.pumpAndSettle();
      expect(find.byType(RemotePrintDialog), findsOneWidget);
      await tester.tap(find.text('发送打样'));
      await tester.pump();
      expect(find.text('请输入有效 WebSocket 地址'), findsOneWidget);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
    },
  );
  testWidgets(
    'EDT-07 gallery restores complete saved template and exposes local storage',
    (tester) async {
      await wide(tester);
      final state = EditorState(repository: _MemoryRepository());
      const manifest = KoiTemplateManifest(
        id: 'local',
        name: 'Local saved',
        document: KoiTicketDocument(
          paperSize: KoiPaperSize.mm58,
          elements: [KoiTextElement(text: 'Local')],
        ),
        mockData: {'x': 2},
      );
      await tester.runAsync(() => state.repository.save(manifest));
      await tester.pumpWidget(host(state, const TemplateGalleryDialog()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('本地模板库模板 (Local)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Local saved'));
      await tester.pumpAndSettle();
      expect(state.manifest.toJson(), manifest.toJson());
      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
    },
  );
  testWidgets(
    'EDT-03/09 canvas empty mode selection, label dragging and preview read-only',
    (tester) async {
      await wide(tester);
      final state = EditorState();
      await tester.pumpWidget(host(state, const CenterCanvas()));
      // Select label mode through the same command used by the empty-state choice.
      state.setExplicitLabelMode(true);
      final image = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
      );
      final fixtures = <KoiLabelElement>[
        const KoiPositionedTextElement(x: 20, y: 20, text: 'Text'),
        const KoiPositionedBarcodeElement(x: 20, y: 60, data: '123'),
        const KoiPositionedQrCodeElement(x: 20, y: 120, data: 'QR'),
        const KoiLabelBoxElement(x: 120, y: 20, width: 60, height: 30),
        const KoiLabelLineElement(x: 120, y: 60, width: 60, height: 2),
        const KoiLabelReverseElement(x: 120, y: 80, width: 60, height: 20),
        const KoiLabelCircleElement(x: 120, y: 120, diameter: 20),
        const KoiLabelEllipseElement(x: 160, y: 120, width: 20, height: 30),
        const KoiLabelDiagonalElement(x: 200, y: 20, xEnd: 220, yEnd: 50),
        const KoiLabelBlockTextElement(
          x: 200,
          y: 70,
          width: 100,
          height: 40,
          text: 'Block',
        ),
        const KoiLabelPdf417Element(
          x: 200,
          y: 140,
          width: 100,
          height: 50,
          data: 'PDF',
        ),
        KoiLabelImageElement(x: 200, y: 210, imageBytes: image),
      ];
      for (var i = 0; i < fixtures.length; i++) {
        state.execute(
          AddElementCommand(
            EditorElement(id: 'element$i', element: fixtures[i]),
          ),
        );
      }
      await tester.pumpAndSettle();
      state.selectElement('element0');
      await tester.pump();
      final before = state.document.toJsonString();
      final target = find.byKey(const ValueKey('element0'));
      final gesture = await tester.startGesture(tester.getCenter(target));
      await gesture.moveBy(const Offset(30, 0));
      await gesture.moveBy(const Offset(12, 18));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(state.document.toJsonString(), isNot(before));
      state.undo();
      await tester.pump();
      expect(state.document.toJsonString(), before);
      await tester.tap(find.byTooltip('缩小'));
      await tester.pump();
      await tester.tap(find.byTooltip('放大'));
      await tester.pump();
      state.togglePreviewMode();
      await tester.pumpAndSettle();
      final preview = state.document.toJsonString();
      await tester.drag(find.byType(CenterCanvas), const Offset(20, 20));
      await tester.pump();
      expect(state.document.toJsonString(), preview);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
    },
  );
  testWidgets(
    'EDT-03 ticket design displays loop and ordinary rows and can select/delete',
    (tester) async {
      await wide(tester);
      final state = EditorState(
        initialElements: [
          EditorElement(
            id: 'text',
            element: const KoiTextElement(text: '{{x}}'),
          ),
          EditorElement(
            id: 'row',
            element: const KoiTextRowElement(
              columns: [KoiTextColumn(text: 'Column')],
            ),
          ),
          EditorElement(
            id: 'loop',
            element: const KoiTicketForEachElement(
              listKey: 'items',
              templates: [KoiTextElement(text: 'Nested')],
            ),
          ),
        ],
      );
      state.updateSchema([const KoiTemplateField(key: 'x', label: 'Value')]);
      await tester.pumpWidget(host(state, const CenterCanvas()));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('text')));
      await tester.pump();
      expect(state.selectedElementId, 'text');
      state.execute(RemoveElementCommand('row'));
      await tester.pump();
      state.undo();
      await tester.pump();
      expect(state.elements, hasLength(3));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
    },
  );
}

class _MemoryRepository implements KoiTemplateRepository {
  final records = <String, KoiTemplateManifest>{};
  @override
  List<String> get diagnostics => [];
  @override
  Future<List<KoiTemplateManifest>> list() async => records.values.toList();
  @override
  Future<void> save(KoiTemplateManifest manifest) async {
    records[manifest.id] = manifest;
  }

  @override
  Future<void> delete(String id) async {
    records.remove(id);
  }
}
