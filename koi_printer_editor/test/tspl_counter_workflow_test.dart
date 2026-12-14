import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/koi_printer_editor.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

EditorState _state() => EditorState(
  initialElements: [
    EditorElement(
      id: 'setup',
      element: const KoiLabelSetupElement(widthMm: 50, heightMm: 25),
    ),
    EditorElement(
      id: 'text',
      element: const KoiPositionedTextElement(
        x: 10,
        y: 10,
        text: '@1',
        font: '3',
      ),
    ),
    EditorElement(id: 'print', element: const KoiLabelPrintElement()),
  ],
)..selectElement('text');

String _wire(EditorState state) {
  final result = const KoiTsplRenderer().render(state.document)
    ..throwIfInvalid();
  return result.chunks
      .map(String.fromCharCodes)
      .singleWhere(
        (line) => line.startsWith('TEXT '),
      );
}

void main() {
  test('undoing label creation discards the old printer registers', () {
    final state = EditorState()
      ..setExplicitLabelMode(true)
      ..setTsplPreviewValue('@1', '1234')
      ..undo();
    addTearDown(state.dispose);
    expect(state.isTicketMode, isTrue);
    expect(state.tsplPreviewValues, isEmpty);
    state.redo();
    expect(state.tsplPreviewValues, isEmpty);
    state
      ..undo()
      ..setExplicitLabelMode(true);
    expect(state.tsplPreviewValues, isEmpty);
  });
  test('simulated registers belong to one device and one language', () {
    final state = _state();
    addTearDown(state.dispose);
    KoiPrinterProfile profile(String id) => KoiPrinterProfile(
      id: id,
      name: id,
      vendor: 'Test',
      protocols: const [KoiCommandProtocol.tspl],
      connections: const [KoiConnectionType.ble],
    );
    final original = state.manifest.toJsonString();
    state
      ..setPreviewProfile(profile('first'))
      ..setTsplPreviewValue('@1', '0007')
      ..setPreviewProfile(profile('first'));
    expect(state.tsplPreviewValues, {'@1': '0007'});
    state.setPreviewProfile(profile('second'));
    expect(state.tsplPreviewValues, isEmpty);
    state
      ..setTsplPreviewValue('@1', '0008')
      ..setTargetProtocol(KoiCommandProtocol.cpcl)
      ..setTargetProtocol(KoiCommandProtocol.tspl);
    expect(state.tsplPreviewValues, isEmpty);
    expect(state.manifest.toJsonString(), original);
  });
  testWidgets('TSPL simulation stays outside templates and print commands', (
    tester,
  ) async {
    final state = _state();
    addTearDown(state.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                Expanded(child: CenterCanvas()),
                RightInspector(),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    const literal = 'TEXT 10,10,"3",0,1,1,"@1"\r\n';
    const variable = 'TEXT 10,10,"3",0,1,1,@1\r\n';
    expect(_wire(state), literal);
    expect(
      state.manifest.toJsonString(),
      isNot(contains('tsplDeviceExpression')),
    );
    await tester.tap(find.text('TSPL 设备变量'));
    await tester.pumpAndSettle();
    expect(_wire(state), variable);
    expect(find.text('变量当前值由打印机决定'), findsOneWidget);
    final saved = state.manifest.toJsonString();

    Future<void> enterSample(String register, String sample) async {
      final field = find.widgetWithText(TextFormField, '@$register 模拟值');
      await tester.ensureVisible(field);
      await tester.enterText(field, sample);
      await tester.pumpAndSettle();
    }

    await enterSample('1', '0007');
    for (var i = 0; i < 2; i++) {
      state.togglePreviewMode();
      await tester.pumpAndSettle();
      expect(find.text('0007'), findsWidgets);
      expect(find.text('（模拟）'), findsOneWidget);
      if (i == 0) {
        expect(
          find.textContaining('设备字体 3 未映射', findRichText: true),
          findsOneWidget,
        );
      }
      expect(state.manifest.toJsonString(), saved);
      expect(_wire(state), variable);
      expect(state.tsplPreviewValues, {'@1': '0007'});
    }
    await tester.tap(find.byTooltip('清除 @1 模拟值'));
    await tester.pumpAndSettle();
    expect(find.text('变量当前值由打印机决定'), findsOneWidget);
    expect(state.tsplPreviewValues, isEmpty);
    expect(_wire(state), variable);
    final expr = find.widgetWithText(TextFormField, '设备变量表达式');
    await tester.enterText(expr, '@61');
    await tester.pumpAndSettle();
    expect(find.text('设备变量表达式无效'), findsOneWidget);
    expect(const KoiTsplRenderer().render(state.document).chunks, isEmpty);

    await tester.enterText(expr, '@1+"-"+@60');
    await tester.pumpAndSettle();
    await enterSample('1', '0007');
    expect(find.text('变量当前值由打印机决定'), findsOneWidget);
    await enterSample('60', 'B');
    expect(find.text('0007-B'), findsOneWidget);
    expect(_wire(state), 'TEXT 10,10,"3",0,1,1,@1+"-"+@60\r\n');
    await tester.enterText(expr, '@HOUR+":"+@MINUTE');
    await tester.pumpAndSettle();
    await enterSample('HOUR', '24');
    await enterSample('MINUTE', '05');
    expect(find.text('取值范围 00 至 23'), findsOneWidget);
    expect(find.text('变量当前值由打印机决定'), findsOneWidget);
    await enterSample('HOUR', '14');
    expect(find.text('14:05'), findsOneWidget);
    expect(_wire(state), 'TEXT 10,10,"3",0,1,1,@HOUR+":"+@MINUTE\r\n');
    expect(state.manifest.toJsonString(), isNot(contains('14:05')));
    state.loadManifest(KoiTemplateManifest.fromJsonString(saved));
    state.selectElement('text');
    await tester.pumpAndSettle();
    expect(state.tsplPreviewValues, isEmpty);
    expect(_wire(state), variable);
    expect(find.text('变量当前值由打印机决定'), findsOneWidget);
    state.setTargetProtocol(KoiCommandProtocol.cpcl);
    await tester.pumpAndSettle();
    expect(find.text('仅 TSPL 支持设备变量表达式'), findsOneWidget);
    state.setTargetProtocol(KoiCommandProtocol.tspl);
    await tester.pumpAndSettle();
    await tester.tap(find.text('TSPL 设备变量'));
    await tester.pumpAndSettle();
    expect(_wire(state), literal);
    for (final (from, to, expected) in [
      ('省略对齐', '右对齐 (3)', 'TEXT 10,10,"3",0,1,1,3,"@1"\r\n'),
      ('右对齐 (3)', '省略对齐', literal),
    ]) {
      expect(find.text(from), findsOneWidget);
      final selected = find.widgetWithText(
        DropdownButtonFormField<int>,
        'TSPL 文本对齐',
      );
      await tester.ensureVisible(selected);
      await tester.pumpAndSettle();
      await tester.tap(selected);
      await tester.pumpAndSettle();
      await tester.tap(find.text(to).last);
      await tester.pumpAndSettle();
      expect(_wire(state), expected);
    }
  });
}
