import 'dart:typed_data';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

void main() {
  test('operations without coordinates are unchanged by translation', () {
    for (final element in const <KoiLabelElement>[
      KoiLabelBeepElement(),
      KoiLabelCutElement(),
      KoiLabelFeedElement(dots: 8),
      KoiLabelForEachElement(listKey: 'rows', templates: []),
    ]) {
      expect(element.translated(9, -3), same(element));
    }
  });

  test('non-text label elements keep their identity under text mapping', () {
    for (final element in const <KoiLabelElement>[
      KoiLabelCircleElement(x: 2, y: 3, diameter: 8),
      KoiLabelEllipseElement(x: 2, y: 3, width: 8, height: 4),
      KoiLabelDiagonalElement(x: 2, y: 3, xEnd: 8, yEnd: 9),
      KoiLabelBeepElement(),
      KoiLabelCutElement(),
      KoiLabelFeedElement(),
      KoiLabelForEachElement(listKey: 'rows', templates: []),
    ]) {
      expect(
        element.mapText((_) => throw StateError('no text')),
        same(element),
      );
    }
  });

  test('loop binding updates work before any row exists', () {
    const loop = KoiTicketForEachElement(
      listKey: 'invoice.items',
      templates: [KoiTextElement(text: '{{total}}')],
    );
    for (final invoice in [
      1,
      {'items': 1},
      {'items': <Object>[]},
      {
        'items': [1, 'unexpected'],
      },
    ]) {
      final result = loop.renameBinding(
        'total',
        'amount',
        rootData: {'invoice': invoice, 'total': 4},
      ) as KoiTicketForEachElement;
      expect(result.listKey, 'invoice.items');
      expect((result.templates.single as KoiTextElement).text, '{{amount}}');
    }
  });

  test(
    'dotted root rename preserves nested local and parent object ownership',
    () {
      const loop = KoiTicketForEachElement(
        listKey: 'items',
        templates: [
          KoiTextElement(
            text: r'{{fee.total}}/{{$root.fee.total}}/{{$parent.fee.total}}',
          ),
          KoiTicketForEachElement(
            listKey: 'children',
            templates: [
              KoiTextElement(
                text:
                    r'{{fee.total}}/{{$root.fee.total}}/{{$parent.fee.total}}',
              ),
            ],
          ),
        ],
      );
      final renamed = loop.renameBinding(
        'fee.total',
        'fee.amount',
        rootData: {
          'fee': {'total': 42},
          'items': [
            {
              'fee': {'total': 7},
              'children': [
                {
                  'fee': {'total': 3},
                },
              ],
            },
          ],
        },
      ) as KoiTicketForEachElement;
      expect(
        (renamed.templates.first as KoiTextElement).text,
        r'{{fee.total}}/{{$root.fee.amount}}/{{$parent.fee.amount}}',
      );
      final child = renamed.templates.last as KoiTicketForEachElement;
      expect(
        (child.templates.single as KoiTextElement).text,
        r'{{fee.total}}/{{$root.fee.amount}}/{{$parent.fee.total}}',
      );
    },
  );
  test('dotted root rename rejects mixed local and root samples', () {
    const loop = KoiTicketForEachElement(
      listKey: 'items',
      templates: [KoiTextElement(text: '{{fee.total}}')],
    );
    expect(
      () => loop.renameBinding(
        'fee.total',
        'fee.amount',
        rootData: {
          'fee': {'total': 42},
          'items': [
            {
              'fee': {'total': 7},
            },
            {'id': 1},
          ],
        },
      ),
      throwsFormatException,
    );
  });
  test('local path ownership is preserved even when its leaf is missing', () {
    const loop = KoiLabelForEachElement(
      listKey: 'items',
      templates: [KoiPositionedTextElement(x: 0, y: 0, text: '{{fee.total}}')],
    );
    final renamed = loop.renameBinding(
      'fee.total',
      'fee.amount',
      rootData: {
        'fee': {'total': 42},
        'items': [
          {
            'fee': {'other': 7},
          },
        ],
      },
    ) as KoiLabelForEachElement;
    expect(
      (renamed.templates.single as KoiPositionedTextElement).text,
      '{{fee.total}}',
    );
  });

  test(
    'root schema rename preserves local shadows and explicit parent scopes',
    () {
      const loop = KoiTicketForEachElement(
        listKey: 'items',
        templates: [
          KoiTextElement(text: r'{{name}}/{{$root.name}}/{{$parent.name}}'),
          KoiTicketForEachElement(
            listKey: 'children',
            templates: [
              KoiTextElement(text: r'{{name}}/{{$root.name}}/{{$parent.name}}'),
            ],
          ),
        ],
      );
      final renamed = loop.renameBinding(
        'name',
        'recipient',
        rootData: {
          'name': 'Root',
          'items': [
            {
              'name': 'Local',
              'children': [
                {'name': 'Child'},
              ],
            },
          ],
        },
      ) as KoiTicketForEachElement;
      expect(
        (renamed.templates.first as KoiTextElement).text,
        r'{{name}}/{{$root.recipient}}/{{$parent.recipient}}',
      );
      final nested = renamed.templates.last as KoiTicketForEachElement;
      expect(
        (nested.templates.first as KoiTextElement).text,
        r'{{name}}/{{$root.recipient}}/{{$parent.name}}',
      );
    },
  );
  test('root fallback is renamed; heterogeneous shadowing is diagnosed', () {
    const loop = KoiLabelForEachElement(
      listKey: r'$root.items',
      templates: [
        KoiPositionedTextElement(x: 0, y: 0, text: '{{name}}'),
      ],
    );
    final renamed = loop.renameBinding(
      'name',
      'recipient',
      rootData: {
        'name': 'Root',
        'items': [
          {'id': 1},
        ],
      },
    ) as KoiLabelForEachElement;
    expect(
      (renamed.templates.single as KoiPositionedTextElement).text,
      '{{recipient}}',
    );
    expect(
      () => loop.renameBinding(
        'name',
        'recipient',
        rootData: {
          'name': 'Root',
          'items': [
            {'name': 'Local'},
            {'id': 1},
          ],
        },
      ),
      throwsFormatException,
    );
    const parent = KoiTicketForEachElement(
      listKey: 'items',
      templates: [
        KoiTicketForEachElement(
          listKey: r'$parent.items',
          templates: [
            KoiTextElement(text: r'{{$root.name}}'),
          ],
        ),
      ],
    );
    final result = parent.renameBinding(
      'items',
      'rows',
      rootData: {
        'items': [
          {'id': 1},
        ],
      },
    ) as KoiTicketForEachElement;
    expect(
      (result.templates.single as KoiTicketForEachElement).listKey,
      r'$parent.rows',
    );
    expect(
      const KoiTextElement(text: r'{{$root.name}}/{{$parent.name}}')
          .renameBinding('name', 'id'),
      isA<KoiTextElement>().having(
        (e) => e.text,
        'explicit paths',
        r'{{$root.id}}/{{$parent.id}}',
      ),
    );
  });
  final positioned = <KoiLabelElement>[
    const KoiPositionedTextElement(
      x: 10,
      y: 20,
      text: 'A',
      rotation: 90,
      xScale: 2,
      yScale: 3,
      bold: true,
      font: '4',
      fontSize: 12,
    ),
    const KoiPositionedBarcodeElement(
      x: 10,
      y: 20,
      data: 'A',
      rotation: 90,
      type: '39',
      readable: 0,
      narrow: 3,
      wide: 5,
      height: 100,
    ),
    const KoiPositionedQrCodeElement(
      x: 10,
      y: 20,
      data: 'A',
      rotation: 270,
      cellSize: 4,
      eccLevel: 'H',
    ),
    const KoiLabelBoxElement(x: 10, y: 20, width: 80, height: 50, thickness: 5),
    const KoiLabelReverseElement(x: 10, y: 20, width: 80, height: 50),
    const KoiLabelLineElement(x: 10, y: 20, width: 80, height: 5),
    KoiLabelImageElement(
      x: 10,
      y: 20,
      imageBytes: Uint8List.fromList([1, 2]),
      width: 40,
      threshold: 200,
      ditherMode: KoiImageDitherMode.floydSteinberg,
    ),
    const KoiLabelBlockTextElement(
      x: 10,
      y: 20,
      width: 80,
      height: 50,
      text: 'A',
      rotation: 180,
      xScale: 2,
      yScale: 3,
      space: 5,
      align: 2,
      fit: 1,
    ),
    const KoiLabelCircleElement(x: 10, y: 20, diameter: 50, thickness: 4),
    const KoiLabelEllipseElement(
      x: 10,
      y: 20,
      width: 80,
      height: 50,
      thickness: 4,
    ),
    const KoiLabelDiagonalElement(
      x: 10,
      y: 20,
      xEnd: 90,
      yEnd: 70,
      thickness: 4,
    ),
    const KoiLabelPdf417Element(
      x: 10,
      y: 20,
      data: 'A',
      width: 90,
      height: 50,
      rotation: 90,
      errorLevel: 3,
      columns: 5,
      rows: 10,
      option: 'E3',
    ),
  ];
  for (final original in positioned) {
    test(
      'translate ${original.runtimeType} preserves rotation, scale and style',
      () {
        final actual = koiLabelElementToJson(
          original.translated(7, -13) as KoiLabelElement,
        );
        final expected = {...koiLabelElementToJson(original), 'x': 17, 'y': 7};
        if (original is KoiLabelDiagonalElement) {
          expected['xEnd'] = 97;
          expected['yEnd'] = 57;
        }
        expect(actual, expected);
        final restored =
            original.translated(7, -13).translated(-7, 13) as KoiLabelElement;
        expect(
          koiLabelElementToJson(restored),
          koiLabelElementToJson(original),
        );
      },
    );
  }
  test(
    'text visitor reaches every payload while preserving nontext properties',
    () {
      final elements = <KoiPrintElement>[
        const KoiTextElement(
          text: 'A',
          bold: true,
          widthSize: KoiTextSize.size2,
        ),
        const KoiTextRowElement(
          columns: [KoiTextColumn(text: 'A', ratio: 3, bold: true)],
        ),
        const KoiQrCodeElement(data: 'A', correction: KoiQrCorrection.high),
        const KoiBarcodeElement(data: 'A', height: 90, width: 3),
        ...positioned.where(
          (e) =>
              e is KoiPositionedTextElement ||
              e is KoiPositionedBarcodeElement ||
              e is KoiPositionedQrCodeElement ||
              e is KoiLabelBlockTextElement ||
              e is KoiLabelPdf417Element,
        ),
      ];
      for (final element in elements) {
        var count = 0;
        final edited = element.mapText((value) {
          count++;
          return '$value!';
        });
        expect(count, 1);
        Map<String, dynamic> json(KoiPrintElement e) => switch (e) {
          KoiTicketElement() => koiTicketElementToJson(e),
          KoiLabelElement() => koiLabelElementToJson(e),
        };
        String payload(KoiPrintElement e) => switch (e) {
          KoiTextElement() => e.text,
          KoiTextRowElement() => e.columns.single.text,
          KoiQrCodeElement() => e.data,
          KoiBarcodeElement() => e.data,
          KoiPositionedTextElement() => e.text,
          KoiPositionedBarcodeElement() => e.data,
          KoiPositionedQrCodeElement() => e.data,
          KoiLabelBlockTextElement() => e.text,
          KoiLabelPdf417Element() => e.data,
          _ => throw StateError('Fixture'),
        };
        expect(payload(edited), 'A!');
        expect(
          json(edited.mapText((value) => value.substring(0, value.length - 1))),
          json(element),
        );
      }
    },
  );
  test('nondata commands are stable under text and geometric transforms', () {
    const raw = KoiRawCommandElement('PRINT');
    const cut = KoiCutElement();
    expect(raw.mapText((_) => 'changed'), same(raw));
    expect(raw.translated(5, 7), same(raw));
    expect(cut.translated(5, 7), same(cut));
  });
  test(
    'binding rename traverses nested ticket and label bodies and dotted paths',
    () {
      const ticket = KoiTicketForEachElement(
        listKey: 'items',
        templates: [
          KoiTextElement(text: '{{items.name}} / {{item}}'),
          KoiTicketForEachElement(
            listKey: 'items.children',
            templates: [KoiTextElement(text: '{{items.id}}')],
          ),
        ],
      );
      final renamed =
          ticket.renameBinding('items', 'rows') as KoiTicketForEachElement;
      expect(renamed.listKey, 'rows');
      expect(
        (renamed.templates.first as KoiTextElement).text,
        '{{rows.name}} / {{item}}',
      );
      expect(
        (renamed.templates.last as KoiTicketForEachElement).listKey,
        'rows.children',
      );
      const label = KoiLabelForEachElement(
        listKey: 'items',
        templates: [
          KoiPositionedTextElement(
            x: 7,
            y: 11,
            text: '{{items.id}}',
            rotation: 90,
            bold: true,
          ),
        ],
      );
      final output =
          label.renameBinding('items', 'rows') as KoiLabelForEachElement;
      expect(output.listKey, 'rows');
      final text = output.templates.single as KoiPositionedTextElement;
      expect(text.text, '{{rows.id}}');
      expect(text.rotation, 90);
      expect(text.bold, isTrue);
    },
  );
}
