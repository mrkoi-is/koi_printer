import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/widgets/native_command_dialog.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _open(WidgetTester tester) async {
  await tester.pumpWidget(
    const MaterialApp(
      home: Scaffold(
        body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.zpl),
      ),
    ),
  );
}

Future<void> _select(WidgetTester tester, String id) async {
  final search = find.widgetWithText(TextField, '查找指令');
  await tester.ensureVisible(search);
  await tester.enterText(search, id);
  await tester.pump();
}

Future<void> _add(WidgetTester tester) async {
  tester
      .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '添加到序列'))
      .onPressed!();
  await tester.pump();
}

String _preview(WidgetTester tester) {
  final hex = tester.widget<SelectableText>(find.byType(SelectableText)).data!;
  return ascii.decode(
    hex
        .trim()
        .split(RegExp(r'\s+'))
        .map((s) => int.parse(s, radix: 16))
        .toList(),
  );
}

void main() {
  testWidgets(
    'pp. 54 and 104 omitted ZPL arguments survive the editor sequence',
    (tester) async {
      await _open(tester);
      await _select(tester, '^PR');
      for (final (label, value) in [
        ('打印速度', '4'),
        ('空白走纸速度', ''),
        ('回送速度', ''),
      ]) {
        final field = find.widgetWithText(
          DropdownButtonFormField<String>,
          label,
        );
        final dropdown = tester.widget<DropdownButton<String>>(
          find.descendant(
            of: field,
            matching: find.byType(DropdownButton<String>),
          ),
        );
        expect(dropdown.items!.map((e) => e.value), contains(value));
        dropdown.onChanged!(value);
        await tester.pump();
      }
      await _add(tester);
      expect(_preview(tester), '^PR4');
      await _select(tester, '^BY');
      final height = find.widgetWithText(TextField, '条码高度（点）');
      await tester.ensureVisible(height);
      await tester.enterText(height, '193');
      await _add(tester);
      await _select(tester, '^BC');
      await tester.ensureVisible(height);
      await tester.enterText(height, '');
      await _add(tester);
      expect(_preview(tester), '^PR4^BY2,3.0,193^BCN,,Y,N,N,N');
    },
  );

  for (final (first, second) in [
    ('~JK', '^XA'),
    ('^XA', '~JK'),
    ('~JK', '~JK'),
  ]) {
    testWidgets('p. 306 refuses to combine $first with $second', (
      tester,
    ) async {
      await _open(tester);
      await _select(tester, first);
      await _add(tester);
      expect(_preview(tester), first);
      await _select(tester, second);
      await _add(tester);
      expect(_preview(tester), first);
      expect(find.textContaining('~JK 必须单独发送'), findsOneWidget);
    });
  }
}
