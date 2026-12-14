import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/widgets/native_command_dialog.dart';
import 'package:material_ui/material_ui.dart';

const _paste = '从剪贴板导入序列 JSON';
const _copy = '复制序列 JSON（包含参数）';

String _hex(String value) => ascii
    .encode(value)
    .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
    .join(' ');

class _Dialog {
  _Dialog(this.tester) {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard =
            (call.arguments as Map<Object?, Object?>)['text'] as String?;
      }
      if (call.method == 'Clipboard.getData') {
        expect(call.arguments, Clipboard.kTextPlain);
        return clipboard == null ? null : {'text': clipboard};
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
  }

  final WidgetTester tester;
  String? clipboard;

  Future<void> open() async {
    // Mount a fresh state, including the clipboard-only path across dialogs.
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        home: const Scaffold(
          body: NativeCommandDialog(initialProtocol: KoiCommandProtocol.escPos),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(SelectableText), findsNothing);
    expect(
      tester
          .widget<IconButton>(
            find.byWidgetPredicate(
              (w) => w is IconButton && w.tooltip == _copy,
            ),
          )
          .onPressed,
      isNull,
    );
  }

  Future<void> press(Finder target) async {
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> paste() => press(find.byTooltip(_paste));

  Future<void> checkCopy(Object expected, String hex) async {
    expect(find.text(hex), findsOneWidget);
    await press(find.text('复制指令字节'));
    expect(clipboard, hex);
    await press(find.byTooltip(_copy));
    expect(jsonDecode(clipboard!), expected);
  }

  KoiCommandProtocol get protocol => tester
      .widget<DropdownButton<KoiCommandProtocol>>(
        find.byType(DropdownButton<KoiCommandProtocol>),
      )
      .value!;
}

void main() {
  // Literal version 1 documents intentionally bypass the SDK serializer.
  for (final (protocol, json, lines, syntax) in [
    (
      KoiCommandProtocol.escPos,
      '{"version":1,"protocol":"escPos","sgd":null,"commands":[["ESC a",["49"]],["ESC d",["7"]]]}',
      ['\x1ba1', '\x1bd\x07'],
      null,
    ),
    (
      KoiCommandProtocol.tspl,
      '{"version":1,"protocol":"tspl","sgd":null,"commands":[["SIZE",["mm","90","36.5"]],["CLS",[]]]}',
      ['SIZE 90 mm,36.5 mm\r\n', 'CLS\r\n'],
      null,
    ),
    (
      KoiCommandProtocol.cpcl,
      '{"version":1,"protocol":"cpcl","sgd":null,"syntax":[35,"lf"],"commands":[["! U1 LT",["CR-LF"]],["<ESC>}W1",["37"]],["! U1 BEEP",["17"]]]}',
      ['# U1 LT CR-LF\n', '\x1b}W1%', '% U1 BEEP 17\r\n'],
      '23 · LF',
    ),
    (
      KoiCommandProtocol.zpl,
      '{"version":1,"protocol":"zpl","sgd":null,"syntax":[35,33,59,"millimeters"],"commands":[["^FO",["12.5","20"]],["^CD",["7c"]],["^FO",["25","4.5"]]]}',
      ['#FO12.5;20', '#CD|', '#FO25|4.5'],
      '23 21 3B · 毫米',
    ),
    (
      KoiCommandProtocol.cpcl,
      '{"version":1,"protocol":"cpcl","sgd":"batch","commands":[["setvar comm.baud",["38400"]],["getvar comm.baud",[]]]}',
      ['! U setvar "comm.baud" "38400" getvar "comm.baud" END \r\n'],
      '批量发送 · ! U … END',
    ),
    (
      KoiCommandProtocol.zpl,
      '{"version":1,"protocol":"zpl","sgd":"space","commands":[["do device.unpause",[""]],["getvar comm.baud",[]]]}',
      ['! U1 do "device.unpause" "" ! U1 getvar "comm.baud" '],
      '逐条发送 · 空格结束',
    ),
  ]) {
    testWidgets('imports, copies and reopens $protocol $syntax', (
      tester,
    ) async {
      final app = _Dialog(tester)..clipboard = json;
      for (var round = 0; round < 2; round++) {
        await app.open();
        await app.paste();
        expect(app.protocol, protocol);
        if (syntax != null) expect(find.text(syntax), findsOneWidget);
        await app.checkCopy(
          jsonDecode(json) as Object,
          lines.map(_hex).join('\n'),
        );
      }
    });
  }

  testWidgets('copies raw arguments typed by the user and reuses a row', (
    tester,
  ) async {
    final app = _Dialog(tester);
    await app.open();
    final search = find.widgetWithText(TextField, '查找指令');
    await tester.enterText(search, 'ESC d');
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '23');
    await app.press(find.text('添加到序列'));
    const json =
        '{"version":1,"protocol":"escPos","sgd":null,"commands":[["ESC d",["23"]]]}';
    await app.checkCopy(jsonDecode(json) as Object, '1B 64 17');
    await app.open();
    await app.paste();
    await tester.enterText(search, 'ESC a');
    await tester.pumpAndSettle();
    await app.press(find.widgetWithText(ListTile, 'ESC d'));
    expect(find.text('23'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '11');
    await app.press(find.text('添加到序列'));
    await app.checkCopy({
      'version': 1,
      'protocol': 'escPos',
      'sgd': null,
      'commands': [
        [
          'ESC d',
          ['23'],
        ],
        [
          'ESC d',
          ['11'],
        ],
      ],
    }, '1B 64 17\n1B 64 0B');
  });

  testWidgets(
    'invalid input and overwrites never replace an existing sequence',
    (tester) async {
      const json =
          '{"version":1,"protocol":"tspl","sgd":null,"commands":[["CLS",[]]]}';
      final app = _Dialog(tester)..clipboard = json;
      await app.open();
      await app.paste();
      for (final invalid in [
        null,
        '',
        'invalid',
        '{}',
        json,
        '{"version":1,"protocol":"escPos","sgd":null,"commands":[]}',
        '{"version":2,"protocol":"escPos","sgd":null,"commands":[["ESC d",["7"]]]}',
        '{"version":1,"protocol":"escPos","sgd":null,"bytes":[1],"commands":[["ESC d",["7"]]]}',
        '{"version":1,"protocol":"escPos","sgd":null,"commands":[["ESC d",["7"]],["ESC d",["256"]]]}',
        '{"version":1,"protocol":"zpl","sgd":null,"syntax":[94,126,44,"dots"],"commands":[["^XA",[]],["~JK",[]]]}',
        '{"version":1,"protocol":"cpcl","sgd":"batch","commands":[["PRINT",[]]]}',
      ]) {
        app.clipboard = invalid;
        await app.paste();
        expect(find.textContaining('导入失败'), findsOneWidget, reason: invalid);
        expect(app.protocol, KoiCommandProtocol.tspl);
        expect(find.text(_hex('CLS\r\n')), findsOneWidget);
      }
      await app.checkCopy(jsonDecode(json) as Object, _hex('CLS\r\n'));
      // A late invalid row cannot install a valid prefix into another catalog.
      app.clipboard = '{"version":1,"protocol":"escPos","sgd":null,"commands":[["ESC d",["5"]]]}';
      await app.paste();
      expect(find.text('1B 64 05'), findsOneWidget);
      app.clipboard = json;
      await app.paste();
      expect(find.textContaining('目标序列已有指令'), findsOneWidget);
      expect(app.protocol, KoiCommandProtocol.escPos);
      expect(find.text('1B 64 05'), findsOneWidget);
    },
  );

  for (final (id, source, expected) in [
    (
      '^MU <dpi>',
      '{"version":1,"protocol":"zpl","sgd":null,"syntax":[94,126,44,"dots"],"commands":[["^MU <dpi>",["d","300","300"]]]}',
      _hex('^MUd,300,300'),
    ),
    (
      '^GB',
      '{"version":1,"protocol":"zpl","sgd":null,"syntax":[94,126,44,"dots"],"commands":[["^GB",["120","50"]]]}',
      _hex('^GB120,50'),
    ),
    (
      'setvar device.user_vars.create',
      '{"version":1,"protocol":"cpcl","sgd":"crLf","commands":[["setvar device.user_vars.create",["items:INTEGER:2-20:8"]]]}',
      _hex('! U1 setvar "device.user_vars.create" "items:INTEGER:2-20:8"\r\n'),
    ),
  ]) {
    testWidgets('reusing $id preserves omitted or packed operands', (
      tester,
    ) async {
      final app = _Dialog(tester)..clipboard = source;
      await app.open();
      await app.paste();
      expect(find.text(expected), findsOneWidget);
      await app.press(find.widgetWithText(ListTile, id));
      await app.press(find.text('添加到序列'));
      expect(find.text('$expected\n$expected'), findsOneWidget);
      await app.press(find.byTooltip(_copy));
      final saved = jsonDecode(app.clipboard!) as Map<String, Object?>;
      final original = jsonDecode(source) as Map<String, Object?>;
      expect(
        (saved['commands']! as List<Object?>).first,
        (original['commands']! as List<Object?>).single,
      );
    });
  }
}
