import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/koi_printer_editor.dart';
import 'package:koi_printer_editor/widgets/utils/data_binding_field.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets(
    'EDT-05 binding modes survive schema deletion and user expression edits',
    (tester) async {
      final state = EditorState();
      state.updateSchema([const KoiTemplateField(key: 'name', label: 'Name')]);
      var text = 'static';
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: state,
          child: MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) => DataBindingField(
                  text: text,
                  onUpdate: (value) => setState(() => text = value),
                ),
              ),
            ),
          ),
        ),
      );
      tester
          .widget<SegmentedButton<int>>(find.byType(SegmentedButton<int>))
          .onSelectionChanged!({1});
      await tester.pump();
      expect(text, '{{name}}');
      state.removeSchemaField(0);
      await tester.pump();
      expect(find.text('未解析字段: name'), findsOneWidget);
      tester
          .widget<SegmentedButton<int>>(find.byType(SegmentedButton<int>))
          .onSelectionChanged!({0});
      await tester.pump();
      expect(text, 'name');
      tester
          .widget<SegmentedButton<int>>(find.byType(SegmentedButton<int>))
          .onSelectionChanged!({2});
      await tester.pump();
      await tester.enterText(find.byType(TextFormField), 'Hello {{name}}');
      await tester.pump();
      expect(text, 'Hello {{name}}');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
    },
  );
}
