import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/state/editor_command.dart';
import 'package:koi_printer_editor/state/editor_state.dart';

void main() {
  test('schema observers receive exactly one complete committed manifest', () {
    final state = EditorState(
      initialElements: [
        EditorElement(
          id: 'text',
          element: const KoiTextElement(text: '{{name}}'),
        ),
      ],
    );
    state.updateSchema([const KoiTemplateField(key: 'name', label: 'Name')]);
    state.updateMockData({'name': 'Alice'});
    final observed = <String>[];
    state.addListener(() => observed.add(state.manifest.toJsonString()));
    state.updateSchemaField(
      0,
      const KoiTemplateField(key: 'recipient', label: 'Name'),
    );
    expect(observed, [state.manifest.toJsonString()]);
    expect(state.manifest.bindingErrors, isEmpty);
    state.undo();
    expect(state.schema.single.key, 'name');
    state.dispose();
  });
  test('ambiguous scope rename leaves schema, data and bindings atomic', () {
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
    state.updateSchema([
      const KoiTemplateField(key: 'name', label: 'Name'),
      const KoiTemplateField(
        key: 'items',
        label: 'Items',
        type: KoiFieldType.array,
      ),
    ]);
    state.updateMockData({
      'name': 'Root',
      'items': [
        {'name': 'Local'},
        {'id': 1},
      ],
    });
    final before = state.manifest.toJsonString();
    var notifications = 0;
    state.addListener(() => notifications++);
    expect(
      () => state.updateSchemaField(
        0,
        const KoiTemplateField(key: 'recipient', label: 'Recipient'),
      ),
      throwsFormatException,
    );
    expect(state.manifest.toJsonString(), before);
    expect(notifications, 0);
    state.dispose();
  });
  test('EDT-05 deleting the last schema field remains diagnostic '
      'even if mock data still has a value', () {
    final state = EditorState(
      initialElements: [
        EditorElement(
          id: 'text',
          element: const KoiTextElement(text: '{{id}}'),
        ),
      ],
    );
    state.updateSchema([const KoiTemplateField(key: 'id', label: 'ID')]);
    state.updateMockData({'id': '123'});
    expect(state.manifest.bindingErrors, isEmpty);
    state.removeSchemaField(0);
    expect(state.manifest.bindingErrors.single.code, 'unresolvedBinding');
    state.dispose();
  });

  test('EDT-01 groups follow stable IDs through reorder/delete/undo '
      'without resurrecting members', () {
    final state = EditorState();
    state.loadManifest(
      const KoiTemplateManifest(
        id: 'group',
        name: 'Group',
        document: KoiTicketDocument(
          elements: [
            KoiTextElement(text: 'A'),
            KoiTextElement(text: 'B'),
          ],
        ),
        groups: [KoiTemplateGroup(label: 'A')],
      ),
    );
    final id = state.elements.first.id;
    state.execute(ReorderElementsCommand(oldIndex: 0, newIndex: 2));
    expect(state.manifest.resolvedGroups.single.elementIds, [id]);
    state.execute(RemoveElementCommand(id));
    final saved = KoiTemplateManifest.fromJsonString(
      state.manifest.toJsonString(),
    );
    expect(saved.resolvedGroups.single.elementIds, isEmpty);
    state.undo();
    expect(state.manifest.resolvedGroups.single.elementIds, [id]);
    state.dispose();
  });
  test('EDT-05 rename updates loop sources, placeholders and mock '
      'values atomically', () {
    final state = EditorState(
      initialElements: [
        EditorElement(
          id: 'loop',
          element: const KoiTicketForEachElement(
            listKey: 'items',
            templates: [KoiTextElement(text: '{{items.name}}')],
          ),
        ),
      ],
    );
    state.updateSchema([
      const KoiTemplateField(
        key: 'items',
        label: 'Items',
        type: KoiFieldType.array,
      ),
    ]);
    state.updateMockData({'items': <dynamic>[]});
    state.updateSchemaField(
      0,
      const KoiTemplateField(
        key: 'rows',
        label: 'Rows',
        type: KoiFieldType.array,
      ),
    );
    final loop = state.elements.single.element as KoiTicketForEachElement;
    expect(loop.listKey, 'rows');
    expect((loop.templates.single as KoiTextElement).text, '{{rows.name}}');
    expect(state.mockData.containsKey('rows'), isTrue);
    state.undo();
    expect(
      (state.elements.single.element as KoiTicketForEachElement).listKey,
      'items',
    );
    state.dispose();
  });
}
