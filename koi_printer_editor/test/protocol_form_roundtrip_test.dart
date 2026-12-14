import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/koi_printer_editor.dart';
import 'package:koi_printer_editor/widgets/native_command_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('CPCL sensor optional zero survives save, reset and reload', (
    tester,
  ) async {
    final state =
        EditorState(
            initialElements: [
              EditorElement(
                id: 'setup',
                element: const KoiLabelSetupElement(
                  widthMm: 80,
                  heightMm: 50,
                  gapMm: 7,
                ),
              ),
              EditorElement(id: 'print', element: const KoiLabelPrintElement()),
            ],
          )
          ..setTargetProtocol(KoiCommandProtocol.cpcl)
          ..selectElement('setup');
    addTearDown(state.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(home: Scaffold(body: RightInspector())),
      ),
    );
    expect(find.textContaining('CPCL 不使用 TSPL'), findsOneWidget);
    final picker = find.widgetWithText(
      DropdownButtonFormField<String>,
      'CPCL 介质传感器',
    );
    Future<void> select(String choice) async {
      await tester.ensureVisible(picker);
      await tester.tap(picker);
      await tester.pumpAndSettle();
      await tester.tap(find.text(choice).last);
      await tester.pumpAndSettle();
    }

    String saved() {
      final restored = KoiTemplateManifest.fromJsonString(
        state.manifest.toJsonString(),
      ).document;
      final output = const KoiCpclRenderer().render(restored)..throwIfInvalid();
      return ascii.decode(output.chunks.expand((part) => part).toList());
    }

    expect(saved(), isNot(contains('-SENSE')));
    await select('反射式 · 黑标');
    expect(saved(), contains('BAR-SENSE\r\n'));
    final threshold = find.widgetWithText(TextField, '传感器阈值 (0–255，可留空)');
    await tester.ensureVisible(threshold);
    await tester.enterText(threshold, '70');
    await tester.pump();
    for (final invalid in ['1.5', '70x', '0x1f', '9' * 25]) {
      await tester.enterText(threshold, invalid);
      await tester.pump();
      expect(tester.widget<TextField>(threshold).controller!.text, '70');
      expect(saved(), contains('BAR-SENSE 70\r\n'));
    }
    await tester.enterText(threshold, '0');
    await tester.pump();
    expect(saved(), contains('BAR-SENSE 0\r\n'));
    await select('透射式 · 间隙');
    expect(saved(), contains('GAP-SENSE\r\n'));
    await select('沿用设备设置');
    expect(saved(), isNot(contains('-SENSE')));
    expect(threshold, findsNothing);
    state.setTargetProtocol(KoiCommandProtocol.tspl);
    await tester.pumpAndSettle();
    expect(picker, findsNothing);
  });
  testWidgets('CPCL multiline alternate header and short terminator', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.cpcl),
        ),
      ),
    );
    final chooser = tester.widget<DropdownButton<KoiNativeCommand>>(
      find.byType(DropdownButton<KoiNativeCommand>),
    );
    chooser.onChanged!(
      chooser.items!.singleWhere((item) => item.value!.id == 'ML').value,
    );
    await tester.pumpAndSettle();
    final option = find.widgetWithText(
      DropdownButtonFormField<String>,
      '文字指令换行与结束标记',
    );
    await tester.ensureVisible(option);
    await tester.tap(option);
    await tester.pumpAndSettle();
    await tester.tap(find.text('NEWLINE + ENDML').last);
    await tester.pumpAndSettle();
    tester
        .widget<OutlinedButton>(find.widgetWithText(OutlinedButton, '添加到序列'))
        .onPressed!();
    await tester.pump();
    final bytes = tester
        .widget<SelectableText>(find.byType(SelectableText))
        .data!
        .split(RegExp(r'\s+'))
        .map((s) => int.parse(s, radix: 16))
        .toList();
    expect(
      ascii.decode(bytes),
      matches(
        r'^ML 24\r\nTEXT 7 0 \d+ \d+\r\nFirst line\r\nSecond line\r\nENDML\r\n$',
      ),
    );
  });
  testWidgets('Code 128 C preserves leading zeroes across save and reopen', (
    tester,
  ) async {
    final state = EditorState(
      initialElements: [
        EditorElement(
          id: 'ticket',
          element: const KoiBarcodeElement(data: '0012'),
        ),
      ],
    )..selectElement('ticket');
    addTearDown(state.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(home: Scaffold(body: RightInspector())),
      ),
    );
    final picker = find.widgetWithText(
      DropdownButtonFormField<String>,
      'Code 128 字符集',
    );
    await tester.ensureVisible(picker);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.text('C · 偶数位数字').last);
    await tester.pumpAndSettle();
    final doc =
        KoiTemplateManifest.fromJsonString(state.manifest.toJsonString())
                .document
            as KoiTicketDocument;
    expect((doc.elements.single as KoiBarcodeElement).data, '{C0012');
    final bytes = const KoiEscPosRenderer()
        .render(doc)
        .expand((chunk) => chunk)
        .toList();
    expect(latin1.decode(bytes), contains('\x1d\x6b\x49\x06{C0012'));
    final format = find.byType(DropdownButtonFormField<KoiBarcodeType>);
    await tester.ensureVisible(format);
    await tester.tap(format);
    await tester.pumpAndSettle();
    await tester.tap(find.text('CODE93').last);
    await tester.pumpAndSettle();
    final plain = state.document as KoiTicketDocument;
    expect((plain.elements.single as KoiBarcodeElement).data, '0012');
    final converted = const KoiEscPosRenderer().render(plain)..throwIfInvalid();
    expect(
      latin1.decode(converted.expand((chunk) => chunk).toList()),
      contains('\x1d\x6b\x48\x040012'),
    );
    state.undo();
    await tester.pumpAndSettle();
    expect(picker, findsOneWidget);
    // Editing the body must keep its initial selector and later escapes.
    final input = find.widgetWithText(TextFormField, '静态内容');
    await tester.ensureVisible(input);
    await tester.enterText(input, '12{Babc');
    await tester.pumpAndSettle();
    final updated =
        KoiTemplateManifest.fromJsonString(
              state.manifest.toJsonString(),
            ).document
            as KoiTicketDocument;
    expect((updated.elements.single as KoiBarcodeElement).data, '{C12{Babc');
    final wire = const KoiEscPosRenderer().render(updated)..throwIfInvalid();
    expect(
      latin1.decode(wire.expand((chunk) => chunk).toList()),
      contains('\x1d\x6b\x49\x09{C12{Babc'),
    );
  });
}
