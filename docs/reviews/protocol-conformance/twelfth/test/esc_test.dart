import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/widgets/native_command_dialog.dart';
import 'package:material_ui/material_ui.dart';

typedef Step = (String, List<String>);
KoiNativeProgram build(List<Step> steps) =>
    KoiNativeProgram(protocol: KoiCommandProtocol.escPos, instructions: steps);
const controls = {
  'ESC !': [27, 33],
  'ESC SP': [27, 32],
  'ESC E': [27, 69],
  'ESC G': [27, 71],
  'GS B': [29, 66],
  'ESC -': [27, 45],
  'GS !': [29, 33],
  'ESC @': [27, 64],
};
String bit(bool b) => b ? '开' : '关';
String desc(String id, int n) => switch (id) {
  'ESC !' =>
    '字体 ${n % 2 == 1 ? "B" : "A"}，倍率 ${1 + n ~/ 32 % 2}×${1 + n ~/ 16 % 2}，强调${bit(n ~/ 8 % 2 == 1)}，下划线${bit(n >= 128)}',
  'ESC E' => '强调${bit(n % 2 == 1)}',
  'ESC G' => '双重打印${bit(n % 2 == 1)}',
  'GS B' => '反色${bit(n % 2 == 1)}',
  'ESC SP' => '右间距 $n 单位',
  'ESC -' => ['下划线关', '下划线开，1 点', '下划线开，2 点'][n % 16],
  'GS !' => '倍率 ${n ~/ 16 + 1}×${n % 16 + 1}',
  _ => '初始化，恢复设备默认值',
};
void main() {
  for (final entry in controls.entries) {
    final id = entry.key;
    test('exhaust octets $id', () {
      int valid = 0;
      for (int n = 0; n < 256; n++) {
        final args = switch (id) {
          'GS !' => ['${n ~/ 16 + 1}', '${n % 16 + 1}'],
          'ESC @' => <String>[],
          _ => ['$n'],
        };
        if (id == 'ESC @' && n != 0) break;
        if (id == 'GS !' && (n ~/ 16 >= 8 || n % 16 >= 8) ||
            id == 'ESC -' && ![0, 1, 2, 48, 49, 50].contains(n)) {
          expect(() => build([(id, args)]), throwsFormatException);
          continue;
        }
        final p = build([(id, args)]);
        final q = KoiNativeProgram.fromJson(jsonDecode(jsonEncode(p.toJson())));
        expect(q.bytes, [...entry.value, if (id != 'ESC @') n]);
        expect(
          KoiPreviewRenderer.nativeTrace(q).single,
          '模拟 · ${id == "ESC @" ? "" : "ESC/POS 单字节排版请求，"}${desc(id, n)} · 无直接回包',
        );
        valid++;
      }
      expect(valid, switch (id) {
        'ESC @' => 1,
        'GS !' => 64,
        'ESC -' => 6,
        _ => 256,
      });
      for (final bad in <List<String>>[
        if (id != 'ESC @') [],
        ['0', '1', '2'],
        ['-1'],
        ['256'],
        ['abc'],
        if (id == 'GS !') ...[
          ['0', '1'],
          ['1', '0'],
          ['1', '9'],
          ['9', '1'],
        ],
      ]) {
        expect(() => build([(id, bad)]), throwsFormatException);
      }
    });
  }
  test('independent mode precedence, reset and unknown barrier', () {
    for (var n = 0; n < 256; n++) {
      final program = build([
        ('ESC -', ['50']),
        ('ESC !', ['$n']),
        ('GS !', ['8', '3']),
        ('ESC E', ['254']),
        ('GS B', ['255']),
        ('ESC @', []),
        ('ESC G', ['1']),
        ('ESC 2', []),
        ('ESC E', ['1']),
      ]);
      final trace = KoiPreviewRenderer.nativeTrace(program);
      expect(trace[1], contains(desc('ESC !', n)));
      if (n >= 128) expect(trace[1], contains('下划线开，2 点'));
      expect(trace[4], contains('倍率 8×3，强调关，反色开'));
      expect(trace[6], endsWith('排版请求，双重打印开 · 无直接回包'));
      expect(trace[8], endsWith('排版请求，强调开 · 无直接回包'));
    }
  });
  for (final proof in [true, false]) {
    testWidgets('editor roundtrip, remove and preview proof=$proof', (
      tester,
    ) async {
      final channel = tester.binding.defaultBinaryMessenger;
      final p = build([
        ('ESC E', ['1']),
        ('GS !', ['8', '2']),
      ]);
      final sent = <List<int>>[];
      String data = jsonEncode(p.toJson());
      channel.setMockMethodCallHandler(SystemChannels.platform, (m) async {
        if (m.method == 'Clipboard.getData') return {'text': data};
        if (m.method == 'Clipboard.setData')
          data = m.arguments['text'] as String;
        return null;
      });
      addTearDown(
        () => channel.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.binding.setSurfaceSize(const Size(1200, 1100));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NativeCommandDialog(
              initialProtocol: KoiCommandProtocol.escPos,
              onProof: proof ? (p, _, _) => sent.add(p.bytes) : null,
            ),
          ),
        ),
      );
      await tester.tap(find.byTooltip('从剪贴板导入序列 JSON'));
      await tester.pumpAndSettle();
      expect(find.textContaining('倍率 8×2，强调开'), findsOneWidget);
      final remove = find.byTooltip('移除此条指令').first;
      await tester.ensureVisible(remove);
      await tester.pumpAndSettle();
      await tester.tap(remove);
      await tester.pumpAndSettle();
      expect(find.textContaining('倍率 8×2 · 无直接回包'), findsOneWidget);
      expect(find.textContaining('强调开'), findsNothing);
      await tester.tap(find.byTooltip('复制序列 JSON（包含参数）'));
      await tester.pumpAndSettle();
      expect(KoiNativeProgram.fromJson(jsonDecode(data)).bytes, [29, 33, 113]);
      final sequence = build([
        ('ESC @', []),
        ('ESC !', ['185']),
        ('ESC SP', ['255']),
        ('ESC -', ['50']),
        ('ESC E', ['0']),
        ('ESC G', ['255']),
        ('GS !', ['8', '7']),
        ('GS B', ['1']),
      ]);
      const expected = [
        27,
        64,
        27,
        33,
        185,
        27,
        32,
        255,
        27,
        45,
        50,
        27,
        69,
        0,
        27,
        71,
        255,
        29,
        33,
        118,
        29,
        66,
        1,
      ];
      data = jsonEncode(sequence.toJson());
      await tester.tap(find.byTooltip('从剪贴板导入序列 JSON'));
      await tester.pumpAndSettle();
      expect(find.textContaining('目标序列已有指令'), findsOneWidget);
      expect(find.textContaining('倍率 8×2 · 无直接回包'), findsOneWidget);
      final last = find.byTooltip('移除此条指令');
      await tester.ensureVisible(last);
      await tester.pumpAndSettle();
      await tester.tap(last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('从剪贴板导入序列 JSON'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('字体 B，倍率 8×7，强调关，双重打印开，反色开，下划线开，2 点，右间距 255 单位'),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('复制序列 JSON（包含参数）'));
      await tester.pumpAndSettle();
      expect(KoiNativeProgram.fromJson(jsonDecode(data)).bytes, expected);
      final send = find.widgetWithText(TextButton, '原生打样');
      if (proof) {
        await tester.tap(find.text('兼容模式'));
        await tester.pumpAndSettle();
        expect(tester.widget<TextButton>(send).onPressed, isNull);
        expect(sent, isEmpty);
        await tester.tap(find.text('严格模式'));
        await tester.pumpAndSettle();
        await tester.tap(send);
        expect(sent, [expected]);
      } else {
        expect(send, findsNothing);
      }
    });
  }
}
