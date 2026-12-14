import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/koi_printer_editor.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('ZPL inspectors preserve the fixed height while inheriting ^BY', (
    tester,
  ) async {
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
        EditorElement(
          id: 'bar',
          element: const KoiPositionedBarcodeElement(
            x: 40,
            y: 40,
            data: '1234',
            height: 57,
            readable: 0,
          ),
        ),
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
      final result = KoiPrinterFactory.createRenderer(
        KoiCommandProtocol.zpl,
      ).render(state.document)..throwIfInvalid();
      return result.chunks.map(String.fromCharCodes).join();
    }

    final defaults = find.widgetWithText(TextFormField, 'ZPL 默认条码高度 (点)');
    final toggle = find.text('继承标签默认条码高度');
    await tester.enterText(defaults, '193');
    await tester.pump();
    expect(wire(), contains('^BY2,2.0^BCN,57,N,N,N,N'));
    state.selectElement('bar');
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(wire(), contains('^BY2,2.0,193^BCN,,N,N,N,N'));
    expect(find.text('高度 (点数)'), findsNothing);
    state.selectElement('setup');
    await tester.pumpAndSettle();
    await tester.enterText(defaults, '1.5');
    await tester.pump();
    final field = find.descendant(
      of: defaults,
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(field).controller!.text, '193');
    expect(wire(), contains('^BY2,2.0,193^BCN,,N,N,N,N'));
    await tester.enterText(defaults, '120');
    await tester.pump();
    expect(wire(), contains('^BY2,2.0,120^BCN,,N,N,N,N'));
    state.selectElement('bar');
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(wire(), contains('^BY2,2.0^BCN,57,N,N,N,N'));
    state.selectElement('setup');
    await tester.pumpAndSettle();
    await tester.enterText(defaults, '');
    await tester.pump();
    final setup =
        (state.document as KoiLabelDocument).elements.first
            as KoiLabelSetupElement;
    expect(setup.zplBarcodeHeight, isNull);
    state.setTargetProtocol(KoiCommandProtocol.tspl);
    await tester.pumpAndSettle();
    expect(defaults, findsNothing);
    state.selectElement('bar');
    await tester.pumpAndSettle();
    expect(toggle, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });
}
