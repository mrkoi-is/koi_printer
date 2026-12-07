import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/koi_printer_editor.dart';
import 'package:koi_printer_editor/widgets/template_gallery_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> mountInsideHome(
  WidgetTester tester,
  EditorState state, {
  Widget body = const TopToolbar(),
}) async {
  tester.view.physicalSize = const Size(1800, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  // Match the README integration and example: the provider is below Navigator.
  await tester.pumpWidget(
    MaterialApp(
      home: ChangeNotifierProvider.value(
        value: state,
        child: Scaffold(body: body),
      ),
    ),
  );
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('gallery route receives the existing editor below Navigator', (
    tester,
  ) async {
    const manifest = KoiTemplateManifest(
      id: 'first-use',
      name: '首次使用模板',
      document: KoiTicketDocument(
        paperSize: KoiPaperSize.mm58,
        elements: [KoiTextElement(text: '你好 {{name}}')],
      ),
      schema: [KoiTemplateField(key: 'name', label: '名称')],
      mockData: {'name': '本地演示'},
    );
    final state = EditorState(repository: _Repository(manifest));
    await mountInsideHome(tester, state);
    await tester.tap(find.text('模板大厅'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('本地模板库模板 (Local)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('首次使用模板'));
    await tester.pumpAndSettle();
    expect(find.byType(TemplateGalleryDialog), findsNothing);
    expect(state.manifest.toJson(), manifest.toJson());
    state.updateManifestMetadata(name: '对话框关闭后仍可编辑');
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });

  testWidgets('proofing route shows local validation without a printer', (
    tester,
  ) async {
    final state = EditorState();
    await mountInsideHome(tester, state);
    await tester.tap(find.text('真机打样'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('发送打样'));
    await tester.pump();
    expect(find.text('请输入有效 WebSocket 地址'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    state.updateManifestMetadata(name: 'Still alive');
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });

  testWidgets('ZPL selector wires the label preview and its diagnostics', (
    tester,
  ) async {
    final state = EditorState(
      initialElements: [
        EditorElement(
          id: 'setup',
          element: const KoiLabelSetupElement(widthMm: 74, heightMm: 45),
        ),
        EditorElement(
          id: 'box',
          element: const KoiLabelBoxElement(x: 8, y: 8, width: 40, height: 20),
        ),
        EditorElement(id: 'beep', element: const KoiLabelBeepElement()),
      ],
    );
    addTearDown(state.dispose);
    await mountInsideHome(
      tester,
      state,
      body: const Column(
        children: [
          TopToolbar(),
          Expanded(child: CenterCanvas()),
        ],
      ),
    );
    final protocol = find.byType(DropdownButton<KoiCommandProtocol>);
    await tester.tap(protocol);
    await tester.pumpAndSettle();
    await tester.tap(find.text('ZPL').last);
    await tester.pumpAndSettle();
    expect(state.targetProtocol, KoiCommandProtocol.zpl);

    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.textContaining('elements[2]'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(protocol);
    await tester.pumpAndSettle();
    await tester.tap(find.text('TSPL').last);
    await tester.pumpAndSettle();
    expect(state.targetProtocol, KoiCommandProtocol.tspl);
    expect(find.textContaining('unsupported at elements[2]'), findsNothing);
  });
}

class _Repository implements KoiTemplateRepository {
  _Repository(this.manifest);
  final KoiTemplateManifest manifest;
  @override
  List<String> get diagnostics => [];
  @override
  Future<List<KoiTemplateManifest>> list() async => [manifest];
  @override
  Future<void> save(KoiTemplateManifest manifest) async {}
  @override
  Future<void> delete(String id) async {}
}
