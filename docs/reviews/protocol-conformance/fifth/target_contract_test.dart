import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/widgets/native_command_dialog.dart';
import 'package:material_ui/material_ui.dart';

String hex(List<int> wire) =>
    wire.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  final directory = Platform.environment['KOI_TARGET_PROBE']!;
  final rows = jsonDecode(
    File('$directory/fixtures.json').readAsStringSync(),
  ) as List<dynamic>;
  testWidgets('APG selectors, limits and imported program copy actions', (
    tester,
  ) async {
    final result = File('$directory/observed.tsv');
    if (result.existsSync()) result.deleteSync();
    final report = StringBuffer('机型\t指令\t槽位\t数值\t结果\t手册页\n');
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
    Future<void> action(String name) async {
      tester
          .widget<IconButton>(
            find.byWidgetPredicate((w) => w is IconButton && w.tooltip == name),
          )
          .onPressed!();
      await tester.pump();
    }

    final batch = <List<dynamic>>[];
    for (final (index, raw) in rows.indexed) {
      final r = raw as List<dynamic>;
      final model = r[0] as String;
      final form = r[1] as String;
      final ok = r[4] as bool;
      final profile = KoiPrinterProfile(
        id: model,
        name: model,
        vendor: 'Epson',
        protocols: const [KoiCommandProtocol.escPos],
        connections: const [KoiConnectionType.ble],
        escPosCapabilities: KoiEscPosCapabilities(
          apg1013: KoiEpsonApg1013.values.singleWhere((m) => m.model == model),
        ),
      );
      final json = {
        'version': 1,
        'protocol': 'escPos',
        'sgd': null,
        'commands': [
          [form, r[5]],
        ],
      };
      final program = KoiNativeProgram.fromJson(json);
      final why = r.take(5).join(' ');
      expect(hex(program.bytes), r[6], reason: why);
      for (final mode in KoiCompatibilityMode.values) {
        final checks = program.checkTarget(profile, mode: mode);
        expect(
          checks.any((x) => x.code == 'unsupportedParameter'),
          !ok,
          reason: why,
        );
        final preview = await KoiPreviewRenderer.prepare(
          document: KoiTicketDocument(
            elements: [KoiRawBytesElement(program.bytes)],
          ),
          profile: profile,
          options: KoiPrintOptions(compatibility: mode),
        );
        expect(
          preview.diagnostics.any((d) => d.code == 'unsupportedParameter'),
          !ok,
          reason: why,
        );
        expect(
          preview.pages.isNotEmpty,
          ok && mode == KoiCompatibilityMode.compatible,
          reason: why,
        );
      }
      report.writeln([...r.take(4), ok ? '编码' : '拦截', r[7]].join('\t'));
      batch.add(r);
      if (index + 1 < rows.length &&
          batch.length < 64 &&
          r[5].toString().length < 128) {
        final next = rows[index + 1] as List<dynamic>;
        if (next[0] == model &&
            next[1] == form &&
            next[2] == r[2] &&
            next[4] == ok)
          continue;
      }
      final grouped = {
        ...json,
        'commands': [
          for (final entry in batch) [form, entry[5]],
        ],
      };
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: Scaffold(
            body: NativeCommandDialog(
              initialProtocol: KoiCommandProtocol.escPos,
              profile: profile,
            ),
          ),
        ),
      );
      clip = jsonEncode(grouped);
      await action('从剪贴板导入序列 JSON');
      clip = null;
      await action('复制序列 JSON（包含参数）');
      expect(jsonDecode(clip!), grouped, reason: why);
      final copy = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, '复制指令字节'),
      );
      expect(copy.onPressed != null, ok, reason: why);
      if (ok) {
        clip = null;
        copy.onPressed!();
        await tester.pump();
        expect(
          clip!.replaceAll(' ', ''),
          equalsIgnoringCase(batch.map((row) => row[6]).join('\n')),
          reason: why,
        );
      } else {
        final labels = tester
            .widgetList<Text>(find.byType(Text))
            .map((text) => text.data)
            .whereType<String>()
            .where((s) => s.startsWith('commands['))
            .toList();
        expect(labels, hasLength(batch.length), reason: why);
        for (final (i, label) in labels.indexed) {
          expect(label, startsWith('commands[$i] · $model '), reason: why);
        }
      }
      batch.clear();
    }
    expect(rows, isNotEmpty);
    result.writeAsStringSync(report.toString());
  }, timeout: const Timeout(Duration(minutes: 10)));
}
