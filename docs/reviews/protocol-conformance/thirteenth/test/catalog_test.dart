import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/widgets/native_command_dialog.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('catalog copy, visible trace and proof bytes', (tester) async {
    final base = Platform.environment['TWELVE_DATA']!;
    List<dynamic> load(String name) =>
        jsonDecode(File('$base/editor-$name.json').readAsStringSync());
    final programs = load('inputs');
    final wires = load('wire');
    expect(programs.length, 354);
    expect(wires.length, 354);
    String? copied;
    var source = '';
    final channel = tester.binding.defaultBinaryMessenger;
    channel.setMockMethodCallHandler(SystemChannels.platform, (m) async {
      if (m.method == 'Clipboard.getData') return {'text': source};
      if (m.method == 'Clipboard.setData')
        copied = m.arguments['text'] as String;
      return null;
    });
    addTearDown(
      () => channel.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.binding.setSurfaceSize(const Size(1350, 1150));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final shard = int.parse(Platform.environment['SHARD']!);
    final results = File(
      Platform.environment['KOI_TENTH']! + '/catalog-$shard.tsv',
    );
    results.writeAsStringSync('index\tprotocol\tframing\tcount\n');
    for (final (i, raw) in programs.indexed) {
      if (i % 3 != shard) continue;
      source = jsonEncode(raw);
      copied = null;
      final p = KoiNativeProgram.fromJson(raw);
      final expected = (wires[i] as String)
          .trim()
          .split(RegExp(r'\s+'))
          .map((h) => int.parse(h, radix: 16))
          .toList();
      expect(p.bytes, expected, reason: 'input $i');
      final sent = <List<int>>[];
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(i),
          home: Scaffold(
            body: NativeCommandDialog(
              initialProtocol: p.protocol,
              onProof: (p, _, _) => sent.add(p.bytes),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('从剪贴板导入序列 JSON'));
      await tester.pumpAndSettle();
      final tiles = tester
          .widgetList<ListTile>(find.byType(ListTile))
          .where(
            (t) =>
                t.trailing is IconButton &&
                (t.trailing as IconButton).tooltip == '移除此条指令',
          )
          .toList();
      expect(
        tiles.map((t) => (t.title as Text).data),
        p.steps.map((s) => s.command.id),
        reason: 'titles $i',
      );
      expect(
        tiles.map((t) => (t.subtitle as Text).data),
        KoiPreviewRenderer.nativeTrace(p),
        reason: 'trace $i',
      );
      await tester.tap(find.byTooltip('复制序列 JSON（包含参数）'));
      await tester.pumpAndSettle();
      final q = KoiNativeProgram.fromJson(jsonDecode(copied!));
      expect(q.toJson(), p.toJson(), reason: 'roundtrip $i');
      expect(q.bytes, expected);
      final button = find.widgetWithText(TextButton, '原生打样');
      expect(tester.widget<TextButton>(button).onPressed, isNotNull);
      await tester.tap(button);
      expect(sent, [expected], reason: 'proof $i');
      copied = null;
      await tester.tap(find.text('兼容模式'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextButton>(button).onPressed, isNull);
      await tester.tap(find.text('复制指令字节'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(copied, isNull);
      await tester.tap(find.text('复制指令字节'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认导出'));
      await tester.pumpAndSettle();
      expect(
        copied!
            .trim()
            .split(RegExp(r'\s+'))
            .map((h) => int.parse(h, radix: 16)),
        expected,
      );
      expect(tester.widget<TextButton>(button).onPressed, isNull);
      expect(sent, [expected]);
      results.writeAsStringSync(
        '$i\t${raw["protocol"]}\t${raw["sgd"] ?? "-"}\t${p.steps.length}\n',
        mode: FileMode.append,
      );
    }
  }, timeout: const Timeout(Duration(minutes: 12)));
}
