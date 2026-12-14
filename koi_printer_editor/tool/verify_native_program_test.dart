// Invoked by tool/check_second.py. No expected bytes are sent to Flutter.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/widgets/native_command_dialog.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final dir = Platform.environment['KOI_EDITOR_PROBE']!;
  final programs = jsonDecode(
    File('$dir/editor-inputs.json').readAsStringSync(),
  ) as List<dynamic>;
  testWidgets(
    'Import native programs, export original fields and copy full wire content',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 1080);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      String? clip;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') return {'text': clip};
        if (call.method == 'Clipboard.setData') {
          clip = (call.arguments as Map<Object?, Object?>)['text'] as String?;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final observations = <String>[];
      Future<void> action(String tooltip) async {
        tester
            .widget<IconButton>(
              find.byWidgetPredicate(
                (w) => w is IconButton && w.tooltip == tooltip,
              ),
            )
            .onPressed!();
        await tester.pump();
      }

      for (final (index, program) in programs.indexed) {
        if (index % 20 == 0) {
          debugPrint('Clipboard programs $index / ${programs.length}');
        }
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            home: const Scaffold(
              body: NativeCommandDialog(
                initialProtocol: KoiCommandProtocol.escPos,
              ),
            ),
          ),
        );
        clip = jsonEncode(program);
        await action('从剪贴板导入序列 JSON');
        expect(find.byType(SelectableText), findsOneWidget, reason: clip);
        clip = null;
        await action('复制序列 JSON（包含参数）');
        expect(jsonDecode(clip!), equals(program));
        clip = null;
        tester
            .widget<FilledButton>(find.widgetWithText(FilledButton, '复制指令字节'))
            .onPressed!();
        await tester.pump();
        observations.add(clip!);
      }
      File('$dir/editor-wire.json').writeAsStringSync(jsonEncode(observations));
    },
    timeout: const Timeout(Duration(minutes: 12)),
  );
}
