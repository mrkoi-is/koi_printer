import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/koi_printer_editor.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets(
    '^PR inspector updates wire and device actions with omitted positions',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final state = EditorState(
        initialElements: [
          EditorElement(
            id: 'setup',
            element: const KoiLabelSetupElement(widthMm: 80, heightMm: 50),
          ),
          EditorElement(id: 'print', element: const KoiLabelPrintElement()),
        ],
      );
      state.setTargetProtocol(KoiCommandProtocol.zpl);
      state.selectElement('setup');
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: state,
          child: const MaterialApp(home: Scaffold(body: RightInspector())),
        ),
      );
      String wire() {
        final result = const KoiZplRenderer().render(state.document)
          ..throwIfInvalid();
        return result.chunks.map(String.fromCharCodes).join();
      }

      List<String> actions() => KoiPreviewRenderer.deviceActions(
        state.document,
        labelProtocol: KoiCommandProtocol.zpl,
      );
      Future<void> set(String label, String code) async {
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
        final choices = dropdown.items!.map((item) => item.value);
        expect(choices, contains(code));
        expect(choices.contains('1'), label == 'ZPL 打印速度');
        dropdown.onChanged!(code);
        await tester.pumpAndSettle();
      }

      final initial = wire();
      expect(actions(), isEmpty);
      await set('ZPL 打印速度', '4');
      expect(wire(), contains('^PR4\n'));
      await set('ZPL 回退速度', 'E');
      expect(wire(), contains('^PR4,,E\n'));
      await set('ZPL 空白走纸速度', 'D');
      expect(wire(), contains('^PR4,D,E\n'));
      expect(actions().single, contains('打印 4，空白走纸 D，回退 E'));
      expect(actions().single, contains('影响后续标签'));
      await set('ZPL 打印速度', '');
      expect(wire(), contains('^PR,D,E\n'));
      await set('ZPL 空白走纸速度', '');
      expect(wire(), contains('^PR,,E\n'));
      expect(actions().single, isNot(contains('空白走纸')));
      await set('ZPL 回退速度', '');
      expect(wire(), initial);
      expect(actions(), isEmpty);
      state.setTargetProtocol(KoiCommandProtocol.tspl);
      await tester.pumpAndSettle();
      expect(find.text('ZPL 打印速度'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
    },
  );
}
