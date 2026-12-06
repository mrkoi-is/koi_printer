import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

void main() {
  test(
    'v2 malformed element identities are rejected instead of regenerated',
    () {
      const manifest = KoiTemplateManifest(
        id: 'A',
        name: 'A',
        document: KoiTicketDocument(elements: [KoiTextElement(text: 'A')]),
      );
      for (final ids in [
        <String>[],
        [''],
        ['x', 'x'],
        [7],
      ]) {
        expect(
          () => KoiTemplateManifest.fromJson({
            ...manifest.toJson(),
            'elementIds': ids,
          }),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'path',
              contains('elementIds'),
            ),
          ),
        );
      }
    },
  );
  const doc = KoiTicketDocument(
    elements: [
      KoiTextElement(text: '{{title}}'),
      KoiTicketForEachElement(
        listKey: 'items',
        templates: [
          KoiTextElement(text: r'{{name}}/{{$parent.title}}/{{$root.meta.id}}'),
          KoiTicketForEachElement(
            listKey: 'children',
            templates: [
              KoiTextElement(text: r'{{name}}/{{$parent.name}}/{{title}}'),
            ],
          ),
        ],
      ),
    ],
  );
  test(
    'nested expansion retains generated-to-source paths and parent scopes',
    () {
      final result = const KoiTemplateEngine().expand(doc, {
        'title': 'Root',
        'meta': {'id': 12},
        'items': [
          {
            'name': 'A',
            'children': [
              {'name': 'Child'},
            ],
          },
          {'name': 'B', 'children': <dynamic>[]},
        ],
      })..throwIfInvalid();
      final output = result.document as KoiTicketDocument;
      expect(output.elements.whereType<KoiTextElement>().map((e) => e.text), [
        'Root',
        'A/Root/12',
        'Child/A/Root',
        'B/Root/12',
      ]);
      expect(result.sourcePaths, [
        'elements[0]',
        'elements[1].items[0].templates[0]',
        'elements[1].items[0].templates[1].items[0].templates[0]',
        'elements[1].items[1].templates[0]',
      ]);
    },
  );
  test(
    'missing and invalid values have source diagnostics; preview retains text',
    () {
      final data = <String, dynamic>{
        'title': {'invalid': 1},
        'items': [7],
      };
      final strict = const KoiTemplateEngine().expand(doc, data);
      expect(strict.diagnostics.map((d) => d.code), [
        'templateValue',
        'templateItem',
      ]);
      expect(strict.throwIfInvalid, throwsFormatException);
      final preview = const KoiTemplateEngine(allowUnresolved: true)
          .expand(doc, {});
      expect(preview.diagnostics.every((d) => !d.isError), isTrue);
      expect(
        (preview.document as KoiTicketDocument).elements.single,
        isA<KoiTextElement>().having((e) => e.text, 'text', '{{title}}'),
      );
      expect(preview.sourcePaths, ['elements[0]']);
      expect(preview.diagnostics.last.property, 'listKey');
    },
  );
}
