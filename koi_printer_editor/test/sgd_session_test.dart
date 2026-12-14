import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/widgets/native_command_dialog.dart';
import 'package:material_ui/material_ui.dart';

String _hex(String value) => ascii
    .encode(value)
    .map((byte) => byte.toRadixString(16).padLeft(2, '0').toUpperCase())
    .join(' ');

void main() {
  for (final protocol in [KoiCommandProtocol.zpl, KoiCommandProtocol.cpcl]) {
    testWidgets('${protocol.name} previews and copies framed SGD sequences', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      String? copied;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: NativeCommandDialog(initialProtocol: protocol)),
        ),
      );
      final framing = find.byType(DropdownButton<KoiSgdFraming>);
      expect(framing, findsNothing);
      await tester.tap(find.text('Zebra SGD'));
      await tester.pumpAndSettle();
      final search = find.widgetWithText(TextField, '查找指令');
      Future<void> add(String id) async {
        await tester.enterText(search, id);
        await tester.pumpAndSettle();
        await tester.tap(find.text('添加到序列'));
        await tester.pumpAndSettle();
      }

      await add('getvar ip.telnet.enable');
      await add('getvar ip.dhcp.enable');
      const first = 'getvar "ip.telnet.enable"';
      const second = 'getvar "ip.dhcp.enable"';
      expect(
        find.text('${_hex('! U1 $first\r\n')}\n${_hex('! U1 $second\r\n')}'),
        findsOneWidget,
      );
      for (final (label, wire) in [
        ('逐条发送 · 空格结束', '! U1 $first ! U1 $second '),
        ('批量发送 · ! U … END', '! U $first $second END \r\n'),
      ]) {
        await tester.tap(framing);
        await tester.pumpAndSettle();
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
        expect(find.text(_hex(wire)), findsOneWidget);
        await tester.tap(find.text('复制指令字节'));
        await tester.pumpAndSettle();
        expect(copied, _hex(wire));
      }
      await tester.tap(find.byTooltip('移除此条指令').first);
      await tester.pumpAndSettle();
      expect(find.text(_hex('! U $second END \r\n')), findsOneWidget);
      await tester.tap(find.text('Zebra SGD'));
      await tester.pumpAndSettle();
      expect(framing, findsNothing);
      expect(find.byType(SelectableText), findsNothing);
      await tester.tap(find.text('Zebra SGD'));
      await tester.pumpAndSettle();
      expect(find.text(_hex('! U $second END \r\n')), findsOneWidget);
      await tester.enterText(search, 'do device.unpause');
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('空字符串 ""').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('添加到序列'));
      await tester.pumpAndSettle();
      expect(
        find.text(_hex('! U $second do "device.unpause" "" END \r\n')),
        findsOneWidget,
      );
    });
  }
}
