import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/koi_printer_editor.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

void main() {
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
