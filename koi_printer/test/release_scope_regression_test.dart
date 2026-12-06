import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

void main() {
  test('lexical resolution preserves explicit parent and root ownership', () {
    final scopes = <Map<String, dynamic>>[
      {
        'name': 'root',
        'fee': {'total': 42},
      },
      {'name': 'parent'},
      {'name': 'child'},
    ];
    expect(KoiTemplateScope.resolve('name', scopes).value, 'child');
    expect(KoiTemplateScope.resolve(r'$parent.name', scopes).scopeIndex, 1);
    expect(KoiTemplateScope.resolve(r'$root.fee.total', scopes).value, 42);
    expect(KoiTemplateScope.resolve('fee.total', scopes).scopeIndex, 0);
    expect(KoiTemplateScope.resolve('missing', scopes).value, isNull);
    expect(KoiTemplateScope.resolve('name.x', scopes).value, isNull);
    expect(
      KoiTemplateScope.resolve(r'$parent.name', [scopes.first]).value,
      isNull,
    );
  });
  test(
    'root schema checks use dotted values and real loop scope resolution',
    () {
      KoiTemplateManifest make(List<Map<String, dynamic>> items) =>
          KoiTemplateManifest(
            id: 'scopes',
            name: 'Scopes',
            schema: const [
              KoiTemplateField(
                key: 'items',
                label: 'Items',
                type: KoiFieldType.array,
              ),
              KoiTemplateField(
                key: 'fee.total',
                label: 'Total',
                type: KoiFieldType.number,
              ),
            ],
            mockData: {
              'fee': {'total': 'bad'},
              'items': items,
              'name': 'removed',
            },
            document: const KoiTicketDocument(
              elements: [
                KoiTicketForEachElement(
                  listKey: 'items',
                  templates: [
                    KoiTextElement(text: r'{{name}} {{$parent.name}}'),
                  ],
                ),
              ],
            ),
          );
      expect(
        make([
          {'name': 'local'},
        ]).bindingErrors.any((d) => d.code == 'schemaType'),
        isTrue,
      );
      expect(
        make([
          {'name': 'local'},
        ]).bindingErrors.any((d) => d.property == 'name'),
        isTrue,
      ); // explicit parent is root
      expect(
        make([
          {'id': 1},
        ]).bindingErrors.any((d) => d.property == 'name'),
        isTrue,
      );
      const empty = KoiTemplateManifest(
        id: 'empty',
        name: 'Empty',
        schema: [
          KoiTemplateField(
            key: 'items',
            label: 'Items',
            type: KoiFieldType.array,
          ),
        ],
        mockData: {'items': <Map<String, dynamic>>[]},
        document: KoiTicketDocument(
          elements: [
            KoiTicketForEachElement(
              listKey: 'items',
              templates: [KoiTextElement(text: '{{localOnly}}')],
            ),
          ],
        ),
      );
      expect(empty.bindingErrors, isEmpty);
    },
  );
}
