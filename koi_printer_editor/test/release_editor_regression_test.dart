import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/services/template_repository.dart';
import 'package:koi_printer_editor/state/editor_state.dart';
import 'package:koi_printer_editor/widgets/top_toolbar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class MemoryRepository implements KoiTemplateRepository {
  final records = <String, KoiTemplateManifest>{};
  @override
  List<String> get diagnostics => [];
  @override
  Future<List<KoiTemplateManifest>> list() async => records.values.toList();
  @override
  Future<void> save(KoiTemplateManifest m) async {
    records[m.id] = m;
  }

  @override
  Future<void> delete(String id) async {
    records.remove(id);
  }
}

void main() {
  EditorState shadowState(List<Map<String, dynamic>> items) {
    final state = EditorState(
      initialElements: [
        EditorElement(
          id: 'root',
          element: const KoiTextElement(text: '{{fee.total}}'),
        ),
        EditorElement(
          id: 'items',
          element: const KoiTicketForEachElement(
            listKey: 'items',
            templates: [KoiTextElement(text: '{{fee.total}}')],
          ),
        ),
      ],
    );
    state.updateSchema([
      const KoiTemplateField(
        key: 'fee.total',
        label: 'Total',
        type: KoiFieldType.number,
      ),
      const KoiTemplateField(
        key: 'items',
        label: 'Items',
        type: KoiFieldType.array,
      ),
    ]);
    state.updateMockData({
      'fee': {'total': 42},
      'items': items,
    });
    return state;
  }

  test('dotted root rename keeps local values and supports undo/redo', () {
    final state = shadowState([
      {
        'fee': {'total': 7},
      },
    ]);
    addTearDown(state.dispose);
    final before = state.manifest.toJsonString();
    state.updateSchemaField(
      0,
      const KoiTemplateField(
        key: 'fee.amount',
        label: 'Amount',
        type: KoiFieldType.number,
      ),
    );
    final document = state.document as KoiTicketDocument;
    final loop = document.elements[1] as KoiTicketForEachElement;
    expect((loop.templates.single as KoiTextElement).text, '{{fee.total}}');
    final expanded = const KoiTemplateEngine().expand(document, state.mockData);
    expect(expanded.diagnostics, isEmpty);
    expect(
      (expanded.document as KoiTicketDocument).elements
          .cast<KoiTextElement>()
          .map((e) => e.text)
          .toList(),
      ['42', '7'],
    );
    final after = state.manifest.toJsonString();
    state.undo();
    expect(state.manifest.toJsonString(), before);
    state.redo();
    expect(state.manifest.toJsonString(), after);
  });
  test(
    'ambiguous dotted rename rolls back binding, data and schema atomically',
    () {
      final state = shadowState([
        {
          'fee': {'total': 7},
        },
        {'id': 1},
      ]);
      addTearDown(state.dispose);
      final before = state.manifest.toJsonString();
      expect(
        () => state.updateSchemaField(
          0,
          const KoiTemplateField(
            key: 'fee.amount',
            label: 'Amount',
            type: KoiFieldType.number,
          ),
        ),
        throwsFormatException,
      );
      expect(state.manifest.toJsonString(), before);
    },
  );

  test('dotted rename is atomic on conflicts and reversible on success', () {
    final state = EditorState(
      initialElements: [
        EditorElement(
          id: 'text',
          element: const KoiTextElement(text: '{{fee.total}}'),
        ),
      ],
    );
    addTearDown(state.dispose);
    state.updateSchema([
      const KoiTemplateField(key: 'fee.total', label: 'Total'),
    ]);
    state.updateMockData({
      'fee': {'total': 42, 'occupied': 7},
      'items': [
        {'x': 1},
      ],
    });
    final original = state.manifest.toJsonString();
    expect(
      () => state.updateSchemaField(
        0,
        const KoiTemplateField(key: 'fee.occupied', label: 'Conflict'),
      ),
      throwsFormatException,
    );
    expect(state.manifest.toJsonString(), original);
    state.updateSchemaField(
      0,
      const KoiTemplateField(key: 'invoice.amount', label: 'Amount'),
    );
    expect((state.mockData['invoice'] as Map)['amount'], 42);
    state.undo();
    expect(state.manifest.toJsonString(), original);
    state.redo();
    expect((state.mockData['invoice'] as Map)['amount'], 42);
  });

  test('dotted schema rename must migrate nested mock value', () {
    final state = EditorState(
      initialElements: [
        EditorElement(
          id: 't',
          element: const KoiTextElement(text: '{{fee.total}}'),
        ),
      ],
    );
    addTearDown(state.dispose);
    state.updateSchema([
      const KoiTemplateField(
        key: 'fee.total',
        label: 'Total',
        type: KoiFieldType.number,
      ),
    ]);
    state.updateMockData({
      'fee': {'total': 42},
    });
    state.updateSchemaField(
      0,
      const KoiTemplateField(
        key: 'fee.amount',
        label: 'Amount',
        type: KoiFieldType.number,
      ),
    );
    final result = const KoiTemplateEngine().expand(
      state.document,
      state.mockData,
    );
    expect((state.mockData['fee'] as Map)['amount'], 42);
    expect(result.diagnostics, isEmpty);
  });
  test(
    'deleted root field used through loop fallback must be diagnostic',
    () async {
      final state = EditorState(
        initialElements: [
          EditorElement(
            id: 'loop',
            element: const KoiTicketForEachElement(
              listKey: 'items',
              templates: [KoiTextElement(text: '{{name}}')],
            ),
          ),
        ],
      );
      addTearDown(state.dispose);
      state.updateSchema([
        const KoiTemplateField(key: 'name', label: 'Name'),
        const KoiTemplateField(
          key: 'items',
          label: 'Items',
          type: KoiFieldType.array,
        ),
      ]);
      state.updateMockData({
        'name': 'STALE ROOT NAME',
        'items': [
          {'id': 1},
        ],
      });
      state.removeSchemaField(0);
      final result = const KoiTemplateEngine().expand(
        state.document,
        state.mockData,
      );
      expect(result.diagnostics, isEmpty);
      var submitCalls = 0;
      final replies = <Map<String, dynamic>>[];
      final controller = KoiRemotePrintController(
        submit: (request) async {
          submitCalls++;
          final expanded = const KoiTemplateEngine().expandTicket(
            request.documents.single as KoiTicketDocument,
            request.data,
          );
          final encoded = const KoiEscPosRenderer().render(expanded);
          return KoiPrintSuccess(
            bytesSent: encoded.chunks.fold(0, (n, c) => n + c.length),
          );
        },
        cancel: (_) async {},
      );
      await controller.handle({
        'protocolVersion': 1,
        'requestId': 'deleted-root',
        'type': 'print',
        'manifest': state.manifest.toJson(),
      }, replies.add);
      expect(state.manifest.bindingErrors, isNotEmpty);
      expect(submitCalls, 0);
    },
  );
  testWidgets(
    'preview save keeps identity fields read-only and saves that identity',
    (tester) async {
      tester.view.physicalSize = const Size(1800, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = MemoryRepository();
      final state = EditorState(repository: repository);
      state.loadManifest(
        const KoiTemplateManifest(
          id: 'old',
          name: 'Old template',
          document: KoiTicketDocument(
            elements: [KoiTextElement(text: 'Hello')],
          ),
        ),
      );
      state.togglePreviewMode();
      await tester.pumpWidget(
        MaterialApp(
          home: ChangeNotifierProvider.value(
            value: state,
            child: const Scaffold(body: TopToolbar()),
          ),
        ),
      );
      await tester.tap(find.text('保存到本地模板库'));
      await tester.pumpAndSettle();
      for (final field in tester.widgetList<TextField>(
        find.byType(TextField),
      )) {
        expect(field.enabled, isFalse);
      }
      await tester.tap(find.text('确认保存'));
      await tester.pumpAndSettle();
      final actual = state.currentManifestId;
      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
      expect(actual, 'old');
      expect(repository.records.keys, ['old']);
      expect(repository.records['old']?.name, 'Old template');
    },
  );
}
