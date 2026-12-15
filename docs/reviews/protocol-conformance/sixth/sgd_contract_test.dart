import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/widgets/native_command_dialog.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final protocol in [KoiCommandProtocol.cpcl, KoiCommandProtocol.zpl]) {
    for (final framing in KoiSgdFraming.values) {
      testWidgets('resume/pause import is atomic for $protocol $framing', (
        tester,
      ) async {
        String? clip;
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'Clipboard.getData') return {'text': clip};
          if (call.method == 'Clipboard.setData')
            clip = (call.arguments as Map)['text'] as String?;
          return null;
        });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );
        Future<void> paste(
          String command,
          List<String> args, {
          bool prefix = false,
        }) async {
          clip = jsonEncode({
            'version': 1,
            'protocol': protocol.name,
            'sgd': framing.name,
            'commands': [
              if (prefix) ['do device.pause', []],
              [command, args],
            ],
          });
          tester
              .widget<IconButton>(
                find.byWidgetPredicate(
                  (w) => w is IconButton && w.tooltip == '从剪贴板导入序列 JSON',
                ),
              )
              .onPressed!();
          await tester.pump();
        }

        FilledButton copy() => tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, '复制指令字节'),
        );
        for (final (command, args, expected)
            in <(String, List<String>, String)>[
              ('do device.unpause', [], 'do "device.unpause" "now"'),
              ('do device.unpause', ['now'], 'do "device.unpause" "now"'),
              ('do device.unpause', [''], 'do "device.unpause" ""'),
              ('do device.pause', [], 'do "device.pause" ""'),
              ('setvar device.pause', [], 'setvar "device.pause" ""'),
            ]) {
          await tester.pumpWidget(
            MaterialApp(
              key: UniqueKey(),
              home: Scaffold(
                body: NativeCommandDialog(initialProtocol: protocol),
              ),
            ),
          );
          await paste('setvar device.unpause', args, prefix: true);
          expect(find.textContaining('另选 do device.unpause'), findsOneWidget);
          expect(copy().onPressed, isNull);
          await paste(command, args);
          final wire = switch (framing) {
            KoiSgdFraming.crLf => '! U1 $expected\r\n',
            KoiSgdFraming.space => '! U1 $expected ',
            KoiSgdFraming.batch => '! U $expected END \r\n',
          };
          clip = null;
          copy().onPressed!();
          await tester.pump();
          expect(
            clip,
            ascii
                .encode(wire)
                .map((b) => b.toRadixString(16).padLeft(2, '0'))
                .join(' ')
                .toUpperCase(),
          );
        }
      });
    }
  }
}
