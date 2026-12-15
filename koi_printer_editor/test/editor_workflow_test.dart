import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/koi_printer_editor.dart';
import 'package:koi_printer_editor/state/editor_command.dart';
import 'package:koi_printer_editor/widgets/native_command_dialog.dart';
import 'package:koi_printer_editor/widgets/remote_print_dialog.dart';
import 'package:koi_printer_editor/widgets/template_gallery_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget host(EditorState state, Widget child) => ChangeNotifierProvider.value(
  value: state,
  child: MaterialApp(home: Scaffold(body: child)),
);
Future<void> wide(WidgetTester tester) async {
  tester.view.resetPhysicalSize();
  tester.view.physicalSize = const Size(1800, 1200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'persists and renders the ticket code page selected in the editor',
    (
      tester,
    ) async {
      await wide(tester);
      final state = EditorState(
        initialElements: [
          EditorElement(
            id: 'sample',
            element: const KoiTextElement(text: 'ก๕'),
          ),
        ],
      );
      addTearDown(state.dispose);
      state.initManifestIdentity('thai-receipt', 'Thai receipt', '', '');
      await tester.pumpWidget(host(state, const EditorScreen()));
      await tester.tap(find.byTooltip('模板基础设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<KoiCodePage>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thai42（泰语机型）').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(
        (state.document as KoiTicketDocument).codePage,
        KoiCodePage.thai42,
      );
      expect(state.manifest.toJsonString(), contains('thai42'));
      final result = KoiPrinterFactory.createRenderer(KoiCommandProtocol.escPos)
          .render(state.document);
      expect(result.diagnostics, isEmpty);
      expect(result.chunks.single.take(5), [0x1b, 0x40, 0x1b, 0x74, 20]);
      expect(latin1.decode(result.chunks.single), contains('\xa1\x95'));
      state.undo();
      expect((state.document as KoiTicketDocument).codePage, KoiCodePage.gbk);
    },
  );

  testWidgets('configures a device query from the main editor toolbar', (
    tester,
  ) async {
    await wide(tester);
    final state = EditorState();
    addTearDown(state.dispose);
    await tester.pumpWidget(host(state, const EditorScreen()));
    final originalDocument = state.document;
    await tester.tap(find.byTooltip('配置原生指令'));
    await tester.pumpAndSettle();
    expect(find.text('原生指令'), findsOneWidget);

    final protocols = find.byType(DropdownButton<KoiCommandProtocol>);
    await tester.tap(protocols.last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('CPCL').last);
    await tester.pumpAndSettle();
    expect(find.text('设备会返回响应'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).last, 'bad variable');
    await tester.tap(find.text('添加到序列'));
    await tester.pumpAndSettle();
    expect(find.text('变量名 必须是有效的设备变量名'), findsOneWidget);
    expect(find.byType(SelectableText), findsNothing);

    await tester.enterText(find.byType(TextFormField).last, 'device.languages');
    await tester.tap(find.text('添加到序列'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        '21 20 55 31 20 47 45 54 56 41 52 20 22 64 65 76 69 63 65 '
        '2E 6C 61 6E 67 75 61 67 65 73 22 0D 0A',
      ),
      findsOneWidget,
    );
    expect(state.document, same(originalDocument));
    await tester.tap(find.byTooltip('移除此条指令'));
    await tester.pumpAndSettle();
    expect(find.byType(SelectableText), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('configures an Epson device paper-layout query in the editor', (
    tester,
  ) async {
    await wide(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.escPos),
        ),
      ),
    );
    await tester.enterText(
      find.widgetWithText(TextField, '查找指令'),
      'GS ( E <fn=50>',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('查询纸张布局设置'), findsOneWidget);
    expect(find.text('设备会返回响应'), findsOneWidget);
    await tester.tap(find.text('添加到序列'));
    await tester.pumpAndSettle();
    expect(find.text('1D 28 45 02 00 32 40'), findsOneWidget);
  });

  testWidgets('validates a TSPL device network address from the editor', (
    tester,
  ) async {
    await wide(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.tspl),
        ),
      ),
    );
    await tester.enterText(find.widgetWithText(TextField, '查找指令'), 'NET IP');
    await tester.pumpAndSettle();
    final mask = find.widgetWithText(TextFormField, '子网掩码');
    await tester.enterText(mask, '255.0.255.0');
    await tester.tap(find.text('添加到序列'));
    await tester.pumpAndSettle();
    expect(find.text('子网掩码的 1 位须连续'), findsOneWidget);
    await tester.enterText(mask, '255.255.255.0');
    await tester.tap(find.text('添加到序列'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('4E 45 54 20 49 50 20 22 31 39 32'),
      findsOneWidget,
    );
    expect(find.text('子网掩码的 1 位须连续'), findsNothing);
  });

  testWidgets('configures Epson serial parameters through the native editor', (
    tester,
  ) async {
    await wide(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.escPos),
        ),
      ),
    );
    await tester.enterText(
      find.widgetWithText(TextField, '查找指令'),
      'GS ( E <fn=11>',
    );
    await tester.pumpAndSettle();
    final baud = find.widgetWithText(
      DropdownButtonFormField<String>,
      '波特率（按机型）',
    );
    final add = find.text('添加到序列');
    await tester.tap(baud);
    await tester.pumpAndSettle();
    expect(find.text('600'), findsNothing);
    await tester.tap(find.text('57600').last);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text('1D 28 45 07 00 0B 01 35 37 36 30 30'), findsOneWidget);
  });

  testWidgets('rebuilds ZPL instructions after changing or removing a prefix', (
    tester,
  ) async {
    await wide(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.zpl),
        ),
      ),
    );
    final search = find.widgetWithText(TextField, '查找指令');
    final add = find.text('添加到序列');

    await tester.enterText(search, '~CC');
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.enterText(search, '^FO');
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text('7E 43 43 2F\n2F 46 4F 30 2C 30'), findsOneWidget);

    await tester.tap(find.byTooltip('移除此条指令').first);
    await tester.pumpAndSettle();
    expect(find.text('5E 46 4F 30 2C 30'), findsOneWidget);

    await tester.tap(find.text('起始 ZPL 语法'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, '格式前缀'), '7C');
    await tester.enterText(find.widgetWithText(TextFormField, '参数分隔符'), '3B');
    await tester.tap(find.text('应用起始设置'));
    await tester.pumpAndSettle();
    expect(find.text('7C 46 4F 30 3B 30'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, '参数分隔符'), '80');
    await tester.tap(find.text('应用起始设置'));
    await tester.pumpAndSettle();
    expect(find.text('ZPL 指令前缀和分隔符须为 ASCII 字节'), findsOneWidget);
    expect(find.text('7C 46 4F 30 3B 30'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, '参数分隔符'), '7C');
    await tester.tap(find.text('应用起始设置'));
    await tester.pumpAndSettle();
    expect(find.text('ZPL 格式前缀、控制前缀、分隔符须各不相同'), findsOneWidget);
    expect(find.text('7C 46 4F 30 3B 30'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, '控制前缀'), '2F');
    await tester.enterText(find.widgetWithText(TextFormField, '参数分隔符'), '3B');
    await tester.tap(find.text('应用起始设置'));
    await tester.pumpAndSettle();
    await tester.enterText(search, '~HS');
    await tester.pumpAndSettle();
    expect(find.text('设备会返回响应'), findsOneWidget);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text('7C 46 4F 30 3B 30\n2F 48 53'), findsOneWidget);
  });

  testWidgets('ZPL editor keeps fractional lengths tied to the active ^MU', (
    tester,
  ) async {
    await wide(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.zpl),
        ),
      ),
    );
    final search = find.widgetWithText(TextField, '查找指令');
    final add = find.text('添加到序列');
    await tester.enterText(search, '^MU');
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(DropdownButtonFormField<String>, '单位'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('I').last);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();

    await tester.enterText(search, '^FO');
    await tester.pumpAndSettle();
    final x = find.widgetWithText(TextFormField, 'X');
    final y = find.widgetWithText(TextFormField, 'Y');
    final xInput = find.descendant(of: x, matching: find.byType(TextField));
    expect(
      tester.widget<TextField>(xInput).keyboardType,
      const TextInputType.numberWithOptions(decimal: true),
    );
    await tester.enterText(x, '.493');
    await tester.enterText(y, '.493');
    await tester.tap(add);
    await tester.pumpAndSettle();
    const position = '5E 46 4F 2E 34 39 33 2C 2E 34 39 33';
    const measurement = '5E 4D 55 49';
    final remove = find.byTooltip('移除此条指令').first;
    expect(find.text('$measurement\n$position'), findsOneWidget);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(find.text('^FO · X (0–32000)'), findsOneWidget);
    expect(find.text('$measurement\n$position'), findsOneWidget);

    await tester.tap(find.text('起始 ZPL 语法'));
    await tester.pumpAndSettle();
    final initial = find.widgetWithText(
      DropdownButtonFormField<KoiZplMeasurementUnit>,
      '起始测量单位',
    );
    await tester.ensureVisible(initial);
    await tester.tap(initial);
    await tester.pumpAndSettle();
    await tester.tap(find.text('英寸').last);
    await tester.pumpAndSettle();
    final apply = find.text('应用起始设置');
    await tester.ensureVisible(apply);
    await tester.tap(apply);
    await tester.pumpAndSettle();
    await tester.ensureVisible(remove);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(find.text(position), findsOneWidget);
  });

  testWidgets('ZPL editor omits DHCP interface with a hex identifier', (
    tester,
  ) async {
    await wide(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.zpl),
        ),
      ),
    );
    await tester.enterText(find.widgetWithText(TextField, '查找指令'), '^KC');
    await tester.pumpAndSettle();
    expect(find.text('设备管理指令'), findsOneWidget);
    for (final (label, option) in [('标识来源', '3'), ('生效接口', '省略')]) {
      final dropdown = find.widgetWithText(
        DropdownButtonFormField<String>,
        label,
      );
      await tester.ensureVisible(dropdown);
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text(option).last);
      await tester.pumpAndSettle();
    }
    final identifier = find.widgetWithText(TextFormField, '自定义标识');
    await tester.ensureVisible(identifier);
    await tester.enterText(identifier, 'AAFF');
    final add = find.text('添加到序列');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text('5E 4B 43 33 2C 2C 2C 41 41 46 46'), findsOneWidget);
  });

  testWidgets('CPCL editor omits the optional CENTER range in both sessions', (
    tester,
  ) async {
    await wide(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.cpcl),
        ),
      ),
    );
    final search = find.widgetWithText(TextField, '查找指令');
    final range = find.widgetWithText(TextFormField, '对齐范围（0 为默认）');
    final add = find.text('添加到序列');
    for (final id in ['CENTER', '! U1 CENTER']) {
      await tester.ensureVisible(search);
      await tester.enterText(search, id);
      await tester.pumpAndSettle();
      await tester.ensureVisible(range);
      await tester.enterText(range, '');
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
    }
    expect(find.text('设备管理指令'), findsOneWidget);
    expect(
      find.text(
        '43 45 4E 54 45 52 0D 0A\n21 20 55 31 20 43 45 4E 54 45 52 0D 0A',
      ),
      findsOneWidget,
    );
  });

  testWidgets('configures counted TSPL QR segments from the native dialog', (
    tester,
  ) async {
    await wide(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.tspl),
        ),
      ),
    );
    await tester.enterText(
      find.widgetWithText(TextField, '查找指令'),
      'QRCODE <manual>',
    );
    await tester.pumpAndSettle();
    final content = find.widgetWithText(
      TextFormField,
      '每行一个分段（N 数字、A 字符、B/K 十六进制）',
    );
    final add = find.text('添加到序列');
    await tester.ensureVisible(content);
    await tester.enterText(content, 'K 00 00');
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text('K 分段需要有效的双字节 Shift-JIS 字符'), findsOneWidget);

    await tester.enterText(content, 'A ABC\nB 00 FF');
    await tester.tap(add);
    await tester.pumpAndSettle();
    final bytes = [
      ...ascii.encode('QRCODE 10,10,M,4,M,0,L12,AABC!B0002'),
      0,
      255,
      13,
      10,
    ];
    expect(
      find.text(
        bytes
            .map((byte) => byte.toRadixString(16).padLeft(2, '0').toUpperCase())
            .join(' '),
      ),
      findsOneWidget,
    );
  });

  testWidgets('applies CPCL key changes to subsequent session prefixes', (
    tester,
  ) async {
    await wide(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.cpcl),
        ),
      ),
    );
    final search = find.widgetWithText(TextField, '查找指令');
    final add = find.text('添加到序列');
    await tester.enterText(search, '<ESC>}W1');
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, '会话起始字节'), '35');
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.enterText(search, '! DF');
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.textContaining('1B 7D 57 31 23\n23 20 44 46'), findsOneWidget);

    await tester.tap(find.byTooltip('移除此条指令').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('21 20 44 46'), findsOneWidget);

    await tester.tap(find.text('起始 CPCL 语法'));
    await tester.pumpAndSettle();
    final key = find.widgetWithText(TextFormField, '会话起始字节');
    await tester.enterText(key, 'FF');
    await tester.tap(find.text('应用起始字节'));
    await tester.pumpAndSettle();
    expect(find.textContaining('FF 20 44 46'), findsOneWidget);
    await tester.enterText(key, '00');
    await tester.tap(find.text('应用起始字节'));
    await tester.pumpAndSettle();
    expect(find.textContaining('会话已禁用'), findsOneWidget);
    expect(find.textContaining('FF 20 44 46'), findsOneWidget);

    await tester.enterText(key, 'E1');
    await tester.tap(find.text('应用起始字节'));
    await tester.pumpAndSettle();
    await tester.enterText(search, 'GET-DATE');
    await tester.pumpAndSettle();
    expect(find.text('设备会返回响应'), findsOneWidget);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('E1 20 55 31 20 47 45 54 2D 44 41 54 45 0D 0A'),
      findsOneWidget,
    );
  });

  testWidgets('configures a TSPL BASIC metadata query', (
    tester,
  ) async {
    await wide(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.tspl),
        ),
      ),
    );
    await tester.enterText(find.widgetWithText(TextField, '查找指令'), r'_MODEL$');
    await tester.pumpAndSettle();
    final variable = find.widgetWithText(TextFormField, '结果变量');
    final add = find.text('添加到序列');
    await tester.enterText(variable, 'MODEL');
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.textContaining('请输入有效的 BASIC 变量名'), findsOneWidget);
    await tester.enterText(variable, r'MODEL$');
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(
      find.text('4D 4F 44 45 4C 24 3D 5F 4D 4F 44 45 4C 24 0D 0A'),
      findsOneWidget,
    );
  });

  testWidgets('reencodes CPCL line endings after removing LT', (tester) async {
    await wide(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.cpcl),
        ),
      ),
    );
    final search = find.widgetWithText(TextField, '查找指令');
    final add = find.text('添加到序列');
    await tester.enterText(search, '! U1 LT');
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(DropdownButtonFormField<String>, '行结束符'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('CR').last);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.enterText(search, '! U1 GETVAR');
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.textContaining('73 22 0A'), findsOneWidget);
    await tester.tap(find.byTooltip('移除此条指令').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('73 22 0D 0A'), findsOneWidget);
  });

  testWidgets('configures and validates CPCL Data Matrix escape data', (
    tester,
  ) async {
    await wide(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.cpcl),
        ),
      ),
    );
    await tester.enterText(
      find.widgetWithText(TextField, '查找指令'),
      'VBARCODE DATAMATRIX',
    );
    await tester.pumpAndSettle();
    final data = find.widgetWithText(TextFormField, '条码数据（支持 ECC 200 转义）');
    final add = find.text('添加到序列');
    await tester.enterText(data, '_d256');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text('Data Matrix 字节须在 0–255 内'), findsOneWidget);
    final columns = find.widgetWithText(TextFormField, '列数（0 为自动）');
    await tester.enterText(columns, '10');
    await tester.enterText(data, 'ABCD');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text('Data Matrix 数据超过所选矩阵的容量'), findsOneWidget);
    for (final label in [
      '模块宽度（点）',
      '列数（0 为自动）',
      '行数（0 为自动）',
      'ECC 200 转义字符（留空使用下划线）',
    ]) {
      final field = find.widgetWithText(TextFormField, label);
      await tester.ensureVisible(field);
      await tester.enterText(field, '');
    }
    await tester.enterText(data, '_d010A');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    final bytes = ascii.encode(
      'VBARCODE DATAMATRIX 10 10 S 200\r\n'
      '_d010A\r\nENDDATAMATRIX\r\n',
    );
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(' ');
    expect(find.text(hex), findsOneWidget);
  });

  testWidgets('edits label barcode controls and compiles their wire values', (
    tester,
  ) async {
    await wide(tester);
    final state =
        EditorState(
            initialElements: [
              EditorElement(
                id: 'setup',
                element: const KoiLabelSetupElement(widthMm: 80, heightMm: 50),
              ),
              EditorElement(
                id: 'barcode',
                element: const KoiPositionedBarcodeElement(
                  x: 70,
                  y: 40,
                  data: '4210000526',
                ),
              ),
            ],
          )
          ..setTargetProtocol(KoiCommandProtocol.zpl)
          ..selectElement('barcode');
    addTearDown(state.dispose);
    await tester.pumpWidget(host(state, const EditorScreen()));

    Future<void> select<T>(String label, String choice) async {
      final field = find.widgetWithText(DropdownButtonFormField<T>, label);
      await tester.ensureVisible(field);
      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.tap(find.text(choice).last);
      await tester.pumpAndSettle();
    }

    await select<String>('定位条码格式', 'UPC-E');
    expect(find.widgetWithText(TextField, '宽条宽度（点）'), findsNothing);
    final zpl = const KoiZplRenderer().render(state.document);
    expect(zpl.isValid, isTrue, reason: zpl.diagnostics.join('\n'));
    expect(
      ascii.decode(zpl.expand((chunk) => chunk).toList()),
      contains('^B9N,60,N,N,Y^FH_^FD4210000526^FS'),
    );

    state.setTargetProtocol(KoiCommandProtocol.tspl);
    await tester.pumpAndSettle();
    expect(find.text('UPCE 窄条宽度范围为 1–8 点'), findsOneWidget);
    await select<String>('定位条码格式', 'Code 39');
    expect(find.text('39 窄条宽度范围为 1–10 点'), findsOneWidget);
    final narrow = find.widgetWithText(TextField, '窄条宽度（点）');
    await tester.ensureVisible(narrow);
    await tester.enterText(narrow, '11');
    await tester.pump();
    final invalid = const KoiTsplRenderer().render(state.document);
    expect(invalid.isValid, isFalse);
    expect(invalid.diagnostics.any((d) => d.property == 'narrow'), isTrue);
    await select<int>('定位条码旋转角度', '90°');
    for (final (label, value) in [
      ('窄条宽度（点）', '3'),
      ('宽条宽度（点）', '6'),
    ]) {
      final input = find.widgetWithText(TextField, label);
      await tester.ensureVisible(input);
      await tester.enterText(input, value);
      await tester.pump();
    }
    await select<int>('定位条码可读文字', '靠右');

    final tspl = const KoiTsplRenderer().render(state.document);
    expect(tspl.isValid, isTrue, reason: tspl.diagnostics.join('\n'));
    expect(
      ascii.decode(tspl.expand((chunk) => chunk).toList()),
      contains('BARCODE 70,40,"39",60,3,90,3,6,"4210000526"\r\n'),
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('configures a vertical CPCL supplement barcode in the editor', (
    tester,
  ) async {
    await wide(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.cpcl),
        ),
      ),
    );
    await tester.enterText(
      find.widgetWithText(TextField, '查找指令'),
      'VBARCODE type EAN132',
    );
    await tester.pumpAndSettle();
    final payload = find.widgetWithText(TextFormField, '条码数据');
    final add = find.text('添加到序列');
    await tester.enterText(payload, '4006381333939 12');
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text('数据不符合 EAN132 的字符、位数或校验位要求'), findsOneWidget);
    await tester.enterText(payload, '4006381333931 12');
    await tester.tap(add);
    await tester.pumpAndSettle();
    final bytes = ascii.encode(
      'VBARCODE EAN132 1 2 40 10 10 4006381333931 12\r\n',
    );
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(' ');
    expect(find.text(hex), findsOneWidget);
  });

  testWidgets('inherits field orientation in the ZPL Data Matrix form', (
    tester,
  ) async {
    await wide(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.zpl),
        ),
      ),
    );
    await tester.enterText(find.widgetWithText(TextField, '查找指令'), '^BX');
    await tester.pumpAndSettle();
    for (final label in ['方向（留空沿用 ^FW）', '符号形状（留空使用正方形）']) {
      final field = find.widgetWithText(DropdownButtonFormField<String>, label);
      await tester.ensureVisible(field);
      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.tap(find.text('省略').last);
      await tester.pumpAndSettle();
    }
    final width = find.widgetWithText(TextFormField, '模块宽度（0 为自动）');
    await tester.ensureVisible(width);
    await tester.enterText(width, '');
    final add = find.text('添加到序列');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    final hex = ascii
        .encode('^BX,,200,0,0,6,_')
        .map((byte) => byte.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(' ');
    expect(find.text(hex), findsOneWidget);
  });

  testWidgets('validates RFID partitions and emits the resulting ZPL', (
    tester,
  ) async {
    await wide(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.zpl),
        ),
      ),
    );
    await tester.enterText(find.widgetWithText(TextField, '查找指令'), '^RB');
    await tester.pumpAndSettle();
    final partitions = find.widgetWithText(TextFormField, '分区位数（逗号分隔）');
    await tester.enterText(partitions, '10,26,61');
    await tester.tap(find.text('添加到序列'));
    await tester.pumpAndSettle();
    expect(find.text('分区位数之和须等于总位数'), findsOneWidget);
    await tester.enterText(partitions, '10,26,60');
    await tester.tap(find.text('添加到序列'));
    await tester.pumpAndSettle();
    expect(
      find.text('5E 52 42 39 36 2C 31 30 2C 32 36 2C 36 30'),
      findsOneWidget,
    );
    expect(find.text('分区位数之和须等于总位数'), findsNothing);

    await tester.tap(find.byTooltip('移除此条指令').first);
    await tester.pumpAndSettle();
    final bits = find.widgetWithText(TextFormField, '总位数');
    await tester.enterText(bits, '');
    await tester.enterText(partitions, '10,,60');
    await tester.tap(find.text('添加到序列'));
    await tester.pumpAndSettle();
    expect(find.text('5E 52 42 2C 31 30 2C 2C 36 30'), findsOneWidget);
  });

  testWidgets('composes a custom RFID serial substitution in ZPL', (
    tester,
  ) async {
    await wide(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.zpl),
        ),
      ),
    );
    final search = find.widgetWithText(TextField, '查找指令');
    final add = find.text('添加到序列');
    await tester.enterText(search, '^RU');
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, '代入字符（可留空）'),
      '!',
    );
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.enterText(search, '^RF <write>');
    await tester.pumpAndSettle();
    final indicator = find.widgetWithText(TextFormField, '序列号代入字符（与 ^RU 一致）');
    await tester.enterText(indicator, '!');
    await tester.enterText(find.widgetWithText(TextFormField, '标签数据'), '12!H');
    final length = find.widgetWithText(TextFormField, '数据字节数（可留空）');
    await tester.enterText(length, '5');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text('标签数据的字节数与设置不一致'), findsOneWidget);
    await tester.enterText(length, '6');
    await tester.tap(add);
    await tester.pumpAndSettle();
    final hex = ['^RU,!', '^RFW,H,,6^FD12!H^FS']
        .map(
          (command) => ascii
              .encode(command)
              .map(
                (byte) => byte.toRadixString(16).padLeft(2, '0').toUpperCase(),
              )
              .join(' '),
        )
        .join('\n');
    expect(find.text(hex), findsOneWidget);
  });

  testWidgets('preserves omitted ZPL RFID setup fields in the editor', (
    tester,
  ) async {
    await wide(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.zpl),
        ),
      ),
    );
    final search = find.widgetWithText(TextField, '查找指令');
    await tester.enterText(search, '^RS');
    await tester.pumpAndSettle();
    expect(find.text('设备管理指令'), findsOneWidget);
    expect(find.text('设备会返回响应'), findsNothing);
    for (final label in ['标签类型', '失败处理', '输出信号']) {
      final field = find.widgetWithText(DropdownButtonFormField<String>, label);
      await tester.ensureVisible(field);
      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.tap(find.text('省略').last);
      await tester.pumpAndSettle();
    }
    for (final label in ['报废标记长度（点）', '尝试编码的标签数']) {
      final field = find.widgetWithText(TextFormField, label);
      await tester.ensureVisible(field);
      await tester.enterText(field, '');
    }
    final position = find.widgetWithText(
      TextFormField,
      '走纸位置（点数、F/B 毫米或 up/down）',
    );
    await tester.ensureVisible(position);
    await tester.enterText(position, '520');
    final add = find.text('添加到序列');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text('5E 52 53 2C 35 32 30'), findsOneWidget);

    await tester.ensureVisible(search);
    await tester.enterText(search, '~WQ');
    await tester.pumpAndSettle();
    expect(find.text('设备管理指令'), findsOneWidget);
    expect(find.text('设备会返回响应'), findsNothing);
    await tester.enterText(search, '~HQ');
    await tester.pumpAndSettle();
    expect(find.text('设备会返回响应'), findsOneWidget);
  });

  testWidgets('configures the omitted byte count of ZPL ^HV in the editor', (
    tester,
  ) async {
    await wide(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.zpl),
        ),
      ),
    );
    await tester.enterText(find.widgetWithText(TextField, '查找指令'), '^HV');
    await tester.pumpAndSettle();
    expect(find.text('设备管理指令'), findsOneWidget);
    expect(find.text('设备会返回响应'), findsOneWidget);

    final count = find.widgetWithText(TextFormField, '读取字节数');
    await tester.ensureVisible(count);
    await tester.enterText(count, '');
    final header = find.widgetWithText(TextFormField, '回复开头');
    await tester.ensureVisible(header);
    await tester.enterText(header, '8-byte Tag ID Data:');
    final mode = find.widgetWithText(DropdownButtonFormField<String>, '响应时机');
    await tester.ensureVisible(mode);
    await tester.tap(mode);
    await tester.pumpAndSettle();
    await tester.tap(find.text('省略').last);
    await tester.pumpAndSettle();

    final add = find.text('添加到序列');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    final hex = ascii
        .encode('^HV1,,8-byte Tag ID Data:')
        .map((byte) => byte.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(' ');
    expect(find.text(hex), findsOneWidget);
  });

  testWidgets('finds a symbol function and encodes hex data in the editor', (
    tester,
  ) async {
    await wide(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.escPos),
        ),
      ),
    );
    final search = find.widgetWithText(TextField, '查找指令');
    await tester.enterText(search, 'fn=180');
    await tester.pumpAndSettle();
    expect(find.textContaining('QR Code 存储符号数据'), findsOneWidget);
    final data = find.widgetWithText(TextFormField, '数据（十六进制）');
    await tester.enterText(data, '00 FF\n1B');
    await tester.tap(find.text('添加到序列'));
    await tester.pumpAndSettle();
    expect(find.text('1D 28 6B 06 00 31 50 30 00 FF 1B'), findsOneWidget);

    await tester.enterText(search, 'not-a-printer-instruction');
    await tester.pumpAndSettle();
    expect(find.text('没有匹配的指令'), findsOneWidget);
    final add = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, '添加到序列'),
    );
    expect(add.onPressed, isNull);
    expect(find.text('1D 28 6B 06 00 31 50 30 00 FF 1B'), findsOneWidget);
  });

  testWidgets('copies a large command in full with a bounded editor preview', (
    tester,
  ) async {
    await wide(tester);
    String? clipboardText;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboardText =
            (call.arguments as Map<Object?, Object?>)['text'] as String?;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.escPos),
        ),
      ),
    );
    await tester.enterText(find.widgetWithText(TextField, '查找指令'), 'fn=180');
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, '数据（十六进制）'),
      'AB' * 1100,
    );
    await tester.tap(find.text('添加到序列'));
    await tester.pumpAndSettle();
    expect(find.text('预览前 1024 字节，共 1108 字节'), findsOneWidget);
    final preview = tester.widget<SelectableText>(find.byType(SelectableText));
    expect(preview.data!.split(' '), hasLength(1024));

    await tester.tap(find.text('复制指令字节'));
    await tester.pumpAndSettle();
    final copied = clipboardText!.split(' ');
    expect(copied, hasLength(1108));
    expect(copied.take(8), ['1D', '28', '6B', '4F', '04', '31', '50', '30']);
    expect(copied.last, 'AB');
  });

  testWidgets('configures a TSPL immediate status request in the editor', (
    tester,
  ) async {
    await wide(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.tspl),
        ),
      ),
    );
    await tester.enterText(find.widgetWithText(TextField, '查找指令'), '<ESC>!S');
    await tester.pumpAndSettle();
    expect(find.text('设备管理指令'), findsOneWidget);
    expect(find.text('设备会返回响应'), findsOneWidget);
    await tester.tap(find.text('添加到序列'));
    await tester.pumpAndSettle();
    expect(find.text('1B 21 53'), findsOneWidget);
  });

  testWidgets('keeps Zebra SGD and ZPL format programs separate', (
    tester,
  ) async {
    await wide(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.zpl),
        ),
      ),
    );
    final add = find.text('添加到序列');
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text('5E 58 41'), findsOneWidget);

    await tester.tap(find.text('Zebra SGD'));
    await tester.pumpAndSettle();
    expect(find.text('5E 58 41'), findsNothing);
    await tester.enterText(
      find.widgetWithText(TextField, '查找指令'),
      'internal_wired.ip.addr',
    );
    await tester.pumpAndSettle();
    expect(find.text('设备管理指令'), findsOneWidget);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text('getvar internal_wired.ip.addr'), findsOneWidget);
    expect(
      find.textContaining('21 20 55 31 20 67 65 74 76 61 72'),
      findsOneWidget,
    );
    await tester.tap(find.text('Zebra SGD'));
    await tester.pumpAndSettle();
    expect(find.text('5E 58 41'), findsOneWidget);
    expect(find.text('getvar internal_wired.ip.addr'), findsNothing);
  });

  testWidgets(
    'configures a typed Zebra SGD setting and copies its wire bytes',
    (
      tester,
    ) async {
      await wide(tester);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.cpcl),
          ),
        ),
      );
      await tester.tap(find.text('Zebra SGD'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, '查找指令'),
        'setvar comm.parity',
      );
      await tester.pumpAndSettle();
      expect(find.text('设备管理指令'), findsOneWidget);
      expect(find.text('设备会返回响应'), findsNothing);
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('E').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加到序列'));
      await tester.pumpAndSettle();
      final expected = ascii
          .encode('! U1 setvar "comm.parity" "E"\r\n')
          .map((byte) => byte.toRadixString(16).padLeft(2, '0').toUpperCase())
          .join(' ');
      expect(find.text(expected), findsOneWidget);
    },
  );

  testWidgets('validates and encodes a Zebra SGD IPv6 gateway in the editor', (
    tester,
  ) async {
    await wide(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.zpl),
        ),
      ),
    );
    await tester.tap(find.text('Zebra SGD'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, '查找指令'),
      'setvar wlan.ipv6.static.gateways',
    );
    await tester.pumpAndSettle();
    final gateway = find.widgetWithText(TextFormField, 'IPv6 网关地址');
    final add = find.text('添加到序列');
    await tester.enterText(gateway, 'fe80::1/64');
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.textContaining('不符合'), findsOneWidget);
    await tester.enterText(gateway, 'fe80::34');
    await tester.tap(add);
    await tester.pumpAndSettle();
    final expected = ascii
        .encode('! U1 setvar "wlan.ipv6.static.gateways" "fe80::34"\r\n')
        .map((byte) => byte.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(' ');
    expect(find.text(expected), findsOneWidget);
  });

  testWidgets(
    'configures the Zebra SGD variable name, type, range and default',
    (
      tester,
    ) async {
      await wide(tester);
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.zpl),
          ),
        ),
      );
      await tester.tap(find.text('Zebra SGD'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, '查找指令'),
        'setvar device.user_vars.create',
      );
      await tester.pumpAndSettle();
      final type = find.widgetWithText(DropdownButtonFormField<String>, '变量类型');
      await tester.tap(type);
      await tester.pumpAndSettle();
      await tester.tap(find.text('DOUBLE').last);
      await tester.pumpAndSettle();
      for (final (label, value) in const [
        ('变量名称', 'price'),
        ('范围（区间或逗号分隔的选项）', '-1e2-1e2'),
        ('默认值', '2.5'),
      ]) {
        await tester.enterText(
          find.widgetWithText(TextFormField, label),
          value,
        );
      }
      await tester.tap(find.text('添加到序列'));
      await tester.pumpAndSettle();
      final hex = ascii
          .encode(
            '! U1 setvar "device.user_vars.create" "price:DOUBLE:-1e2-1e2:2.5"\r\n',
          )
          .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
          .join(' ');
      expect(find.text(hex), findsOneWidget);
    },
  );

  testWidgets('configures CPCL rename before CRC16 in the editor', (
    tester,
  ) async {
    await wide(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.cpcl),
        ),
      ),
    );
    await tester.enterText(
      find.widgetWithText(TextField, '查找指令'),
      'FILE <rename crc16>',
    );
    await tester.pumpAndSettle();
    expect(find.text('设备管理指令'), findsOneWidget);
    expect(find.text('设备会返回响应'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, '新文件名'),
      'REPORT.FMT',
    );
    await tester.tap(find.text('添加到序列'));
    await tester.pumpAndSettle();
    final hex = ascii
        .encode('! U1 FILE E:LABEL.FMT RENAME REPORT.FMT CRC16\r\n')
        .map((byte) => byte.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(' ');
    expect(find.text(hex), findsOneWidget);
  });

  testWidgets('CPCL QR editor can omit the automatic-mode marker', (
    tester,
  ) async {
    await wide(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.cpcl),
        ),
      ),
    );
    await tester.enterText(
      find.widgetWithText(TextField, '查找指令'),
      'VBARCODE QR',
    );
    await tester.pumpAndSettle();
    final mode = find.widgetWithText(
      DropdownButtonFormField<String>,
      '自动模式标记',
    );
    await tester.ensureVisible(mode);
    await tester.tap(mode);
    await tester.pumpAndSettle();
    await tester.tap(find.text('省略').last);
    await tester.pumpAndSettle();
    final add = find.text('添加到序列');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    final expected = ascii
        .encode('VBARCODE QR 10 10 M 2 U 6\r\nM,SAMPLE\r\nENDQR\r\n')
        .map((byte) => byte.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(' ');
    expect(find.text(expected), findsOneWidget);
  });

  testWidgets('edits multiline TSPL QR without losing payload characters', (
    tester,
  ) async {
    await wide(tester);
    final state =
        EditorState(
            initialElements: [
              EditorElement(
                id: 'setup',
                element: const KoiLabelSetupElement(widthMm: 80, heightMm: 50),
              ),
              EditorElement(
                id: 'qr',
                element: const KoiPositionedQrCodeElement(
                  x: 40,
                  y: 40,
                  data: 'QR',
                ),
              ),
            ],
          )
          ..setTargetProtocol(KoiCommandProtocol.tspl)
          ..selectElement('qr');
    addTearDown(state.dispose);
    await tester.pumpWidget(host(state, const EditorScreen()));

    final data = find.widgetWithText(TextField, '静态内容');
    expect(tester.widget<TextField>(data).maxLines, 3);
    await tester.ensureVisible(data);
    await tester.enterText(data, 'A"B\nC');
    await tester.pumpAndSettle();
    final result = const KoiTsplRenderer().render(state.document);
    expect(result.isValid, isTrue, reason: result.diagnostics.join('\n'));
    expect(
      result.chunks.map(ascii.decode),
      contains(
        r'QRCODE 40,40,L,6,A,0,"A\["]B\[L]C"'
        '\r\n',
      ),
    );
    state.setTargetProtocol(KoiCommandProtocol.cpcl);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(data).maxLines, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('configures multiline manual CPCL QR payload in the editor', (
    tester,
  ) async {
    await wide(tester);
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.cpcl),
        ),
      ),
    );
    await tester.enterText(
      find.widgetWithText(TextField, '查找指令'),
      'VBARCODE QR MANUAL',
    );
    await tester.pumpAndSettle();
    final model = find.widgetWithText(DropdownButtonFormField<String>, '型号');
    await tester.ensureVisible(model);
    await tester.tap(model);
    await tester.pumpAndSettle();
    await tester.tap(find.text('省略').last);
    await tester.pumpAndSettle();
    final width = find.widgetWithText(TextFormField, '模块宽度（点）');
    await tester.ensureVisible(width);
    await tester.enterText(width, '');
    final segment = find.widgetWithText(
      TextFormField,
      '每行一个分段（N 数字、A 字符、B/K 十六进制）',
    );
    await tester.ensureVisible(segment);
    expect(tester.widget<TextFormField>(segment).initialValue, contains('\n'));
    await tester.enterText(segment, 'N 10\nA AB');
    final add = find.text('添加到序列');
    await tester.ensureVisible(add);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    final expected = ascii
        .encode('VBARCODE QR 10 10\r\nMM,N10,AAB\r\nENDQR\r\n')
        .map((byte) => byte.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(' ');
    expect(find.text(expected), findsOneWidget);
  });

  testWidgets(
    'selects a documented preview printer without changing the template',
    (tester) async {
      await wide(tester);
      final state = EditorState(
        initialElements: [
          EditorElement(
            id: 'text',
            element: const KoiTextElement(text: 'Koi'),
          ),
        ],
      )..togglePreviewMode();
      await tester.pumpWidget(host(state, const EditorScreen()));
      final before = state.document;
      await tester.tap(find.byTooltip('预览机型 · 通用'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Epson TM-T88IV'));
      await tester.pumpAndSettle();
      expect(state.previewProfile?.id, 'epson_tm_t88iv');
      expect(state.document, same(before));
      expect(find.byTooltip('预览机型 · Epson TM-T88IV'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
    },
  );

  testWidgets('TSPL preview prepares justify fields inside template loops', (
    tester,
  ) async {
    final state = EditorState()
      ..loadManifest(
        const KoiTemplateManifest(
          id: 'justify-loop',
          name: 'Loop fields',
          mockData: {
            'rows': [
              {'value': 'A B C D E F'},
            ],
          },
          schema: [
            KoiTemplateField(
              key: 'rows',
              label: 'Rows',
              type: KoiFieldType.array,
            ),
          ],
          document: KoiLabelDocument(
            elements: [
              KoiLabelSetupElement(widthMm: 80, heightMm: 50),
              KoiLabelForEachElement(
                listKey: 'rows',
                templates: [
                  KoiLabelBlockTextElement(
                    x: 10,
                    y: 10,
                    width: 100,
                    height: 96,
                    text: '{{value}}',
                    align: 3,
                  ),
                ],
              ),
            ],
          ),
        ),
      )
      ..setTargetProtocol(KoiCommandProtocol.tspl)
      ..togglePreviewMode();

    await tester.runAsync(() async {
      await tester.pumpWidget(host(state, const CenterCanvas()));
      final future = tester.widget<FutureBuilder<Object?>>(
        find.byWidgetPredicate((widget) => widget is FutureBuilder<Object?>),
      );
      await future.future;
    });
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
    expect(find.textContaining('requires host text preparation'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });
  testWidgets('ZPL palette inserts a PDF417 with legal native dimensions', (
    tester,
  ) async {
    await wide(tester);
    final state = EditorState()
      ..setExplicitLabelMode(true)
      ..setTargetProtocol(KoiCommandProtocol.zpl);
    await tester.pumpWidget(host(state, const LeftPalette()));
    final palette = find.byType(LeftPalette);
    final list = find.descendant(of: palette, matching: find.byType(ListView));
    final scrollable = find.descendant(
      of: list,
      matching: find.byType(Scrollable),
    );
    final item = find.text('PDF417 (二维)');
    await tester.scrollUntilVisible(item, 300, scrollable: scrollable);
    await tester.tap(item);
    await tester.pump();
    final document = state.document as KoiLabelDocument;
    final element = document.elements.whereType<KoiLabelPdf417Element>().single;
    final result = const KoiZplRenderer().render(
      KoiLabelDocument(
        elements: [
          const KoiLabelSetupElement(widthMm: 80, heightMm: 50),
          element,
        ],
      ),
    );
    expect(result.isValid, isTrue, reason: result.diagnostics.toString());
    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });

  testWidgets(
    'full editor screen rejects duplicate schema keys without throwing',
    (tester) async {
      await wide(tester);
      final state = EditorState();
      state.addSchemaField(const KoiTemplateField(key: 'name', label: 'Name'));
      await tester.pumpWidget(host(state, const EditorScreen()));
      await tester.tap(find.text('数据源'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('添加字段'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), 'name');
      await tester.enterText(find.byType(TextField).at(1), 'Duplicate');
      await tester.tap(find.text('保存'));
      await tester.pump();
      expect(find.textContaining('已存在'), findsOneWidget);
      expect(state.schema.length, 1);
      expect(tester.takeException(), isNull);
      await tester.enterText(find.byType(TextField).at(0), 'newName');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(state.schema.map((f) => f.key), ['name', 'newName']);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
    },
  );
  testWidgets(
    'EDT-01/07 toolbar metadata, mock data, paper, export and local save roundtrip',
    (tester) async {
      await wide(tester);
      final state = EditorState(
        initialElements: [
          EditorElement(
            id: 'text',
            element: const KoiTextElement(text: 'Hello'),
          ),
        ],
      );
      await tester.pumpWidget(host(state, const TopToolbar()));
      await tester.tap(find.byTooltip('模板基础设置'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pump();
      expect(find.text('模板 ID 和名称不能为空'), findsOneWidget);
      final inputs = find.byType(TextField);
      for (var i = 0; i < 4; i++) {
        await tester.enterText(
          inputs.at(i),
          ['template', 'My template', 'local', 'Description'][i],
        );
      }
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(state.currentManifestId, 'template');
      await tester.tap(find.byTooltip('配置测试数据 (Mock Data)'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'broken');
      await tester.tap(find.text('应用'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), '[]');
      await tester.tap(find.text('应用'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), '{"x":27}');
      await tester.tap(find.text('应用'));
      await tester.pumpAndSettle();
      expect(state.mockData, {'x': 27});
      tester
          .widget<DropdownButton<KoiPaperSize>>(
            find.byType(DropdownButton<KoiPaperSize>),
          )
          .onChanged!(KoiPaperSize.mm58);
      await tester.pump();
      expect(
        (state.document as KoiTicketDocument).paperSize,
        KoiPaperSize.mm58,
      );
      await tester.tap(find.byTooltip('撤销'));
      await tester.pump();
      await tester.tap(find.byTooltip('重做'));
      await tester.pump();
      await tester.tap(find.text('导出模板'));
      await tester.pumpAndSettle();
      final exported = tester
          .widget<SelectableText>(find.byType(SelectableText))
          .data!;
      expect(
        KoiTemplateManifest.fromJsonString(exported).toJson(),
        state.manifest.toJson(),
      );
      await tester.tap(find.text('复制 JSON'));
      await tester.pump();
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存到本地模板库'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认保存'));
      await tester.pumpAndSettle();
      expect(
        (await state.repository.list()).single.toJson(),
        state.manifest.toJson(),
      );
      await tester.tap(find.text('真机打样'));
      await tester.pumpAndSettle();
      expect(find.byType(RemotePrintDialog), findsOneWidget);
      await tester.tap(find.text('发送打样'));
      await tester.pump();
      expect(find.text('请输入有效 WebSocket 地址'), findsOneWidget);
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
    },
  );
  testWidgets(
    'EDT-07 gallery restores complete saved template and exposes local storage',
    (tester) async {
      await wide(tester);
      final state = EditorState(repository: _MemoryRepository());
      const manifest = KoiTemplateManifest(
        id: 'local',
        name: 'Local saved',
        document: KoiTicketDocument(
          paperSize: KoiPaperSize.mm58,
          elements: [KoiTextElement(text: 'Local')],
        ),
        mockData: {'x': 2},
      );
      await tester.runAsync(() => state.repository.save(manifest));
      await tester.pumpWidget(host(state, const TemplateGalleryDialog()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('本地模板库模板 (Local)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Local saved'));
      await tester.pumpAndSettle();
      expect(state.manifest.toJson(), manifest.toJson());
      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
    },
  );
  testWidgets(
    'EDT-03/09 canvas empty mode selection, label dragging and preview read-only',
    (tester) async {
      await wide(tester);
      final state = EditorState();
      await tester.pumpWidget(host(state, const CenterCanvas()));
      // Select label mode through the same command used by the empty-state choice.
      state.setExplicitLabelMode(true);
      final image = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
      );
      final fixtures = <KoiLabelElement>[
        const KoiPositionedTextElement(x: 20, y: 20, text: 'Text'),
        const KoiPositionedBarcodeElement(x: 20, y: 60, data: '123'),
        const KoiPositionedQrCodeElement(x: 20, y: 120, data: 'QR'),
        const KoiLabelBoxElement(x: 120, y: 20, width: 60, height: 30),
        const KoiLabelLineElement(x: 120, y: 60, width: 60, height: 2),
        const KoiLabelReverseElement(x: 120, y: 80, width: 60, height: 20),
        const KoiLabelCircleElement(x: 120, y: 120, diameter: 20),
        const KoiLabelEllipseElement(x: 160, y: 120, width: 20, height: 30),
        const KoiLabelDiagonalElement(x: 200, y: 20, xEnd: 220, yEnd: 50),
        const KoiLabelBlockTextElement(
          x: 200,
          y: 70,
          width: 100,
          height: 40,
          text: 'Block',
        ),
        const KoiLabelPdf417Element(
          x: 200,
          y: 140,
          width: 100,
          height: 50,
          data: 'PDF',
        ),
        KoiLabelImageElement(x: 200, y: 210, imageBytes: image),
      ];
      for (var i = 0; i < fixtures.length; i++) {
        state.execute(
          AddElementCommand(
            EditorElement(id: 'element$i', element: fixtures[i]),
          ),
        );
      }
      await tester.pumpAndSettle();
      state.selectElement('element0');
      await tester.pump();
      final before = state.document.toJsonString();
      final target = find.byKey(const ValueKey('element0'));
      final gesture = await tester.startGesture(tester.getCenter(target));
      await gesture.moveBy(const Offset(30, 0));
      await gesture.moveBy(const Offset(12, 18));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(state.document.toJsonString(), isNot(before));
      state.undo();
      await tester.pump();
      expect(state.document.toJsonString(), before);
      await tester.tap(find.byTooltip('缩小'));
      await tester.pump();
      await tester.tap(find.byTooltip('放大'));
      await tester.pump();
      state.togglePreviewMode();
      await tester.pumpAndSettle();
      final preview = state.document.toJsonString();
      await tester.drag(find.byType(CenterCanvas), const Offset(20, 20));
      await tester.pump();
      expect(state.document.toJsonString(), preview);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
    },
  );
  testWidgets(
    'EDT-03 ticket design displays loop and ordinary rows and can select/delete',
    (tester) async {
      await wide(tester);
      final state = EditorState(
        initialElements: [
          EditorElement(
            id: 'text',
            element: const KoiTextElement(text: '{{x}}'),
          ),
          EditorElement(
            id: 'row',
            element: const KoiTextRowElement(
              columns: [KoiTextColumn(text: 'Column')],
            ),
          ),
          EditorElement(
            id: 'loop',
            element: const KoiTicketForEachElement(
              listKey: 'items',
              templates: [KoiTextElement(text: 'Nested')],
            ),
          ),
        ],
      );
      state.updateSchema([const KoiTemplateField(key: 'x', label: 'Value')]);
      await tester.pumpWidget(host(state, const CenterCanvas()));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('text')));
      await tester.pump();
      expect(state.selectedElementId, 'text');
      state.execute(RemoveElementCommand('row'));
      await tester.pump();
      state.undo();
      await tester.pump();
      expect(state.elements, hasLength(3));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
    },
  );
}

class _MemoryRepository implements KoiTemplateRepository {
  final records = <String, KoiTemplateManifest>{};
  @override
  List<String> get diagnostics => [];
  @override
  Future<List<KoiTemplateManifest>> list() async => records.values.toList();
  @override
  Future<void> save(KoiTemplateManifest manifest) async {
    records[manifest.id] = manifest;
  }

  @override
  Future<void> delete(String id) async {
    records.remove(id);
  }
}
