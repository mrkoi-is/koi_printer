import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/widgets/native_command_dialog.dart';
import 'package:material_ui/material_ui.dart';

const profile = KoiPrinterProfile(
  id: 'T',
  name: 'target',
  vendor: 'TSC',
  protocols: [KoiCommandProtocol.tspl],
  connections: [KoiConnectionType.ble],
);

void main() => verifyVersionCases(80);

void verifyVersionCases(int expectedCount) {
  final dir = Platform.environment['KOI_TARGET_PROBE']!;
  final inputs = jsonDecode(
    File('$dir/versions.json').readAsStringSync(),
  ) as List<dynamic>;
  testWidgets('TSPL version-specific export follows SDK diagnostics', (
    tester,
  ) async {
    final out = File('$dir/version-observed.tsv');
    if (out.existsSync()) out.deleteSync();
    final report = StringBuffer('命令\t参数\t固件\t结论\t手册页\n');
    final messenger = tester.binding.defaultBinaryMessenger;
    String? clip;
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
    for (final raw in inputs) {
      final r = raw as List<dynamic>;
      final version = KoiFirmwareBinding(
        deviceId: 'local',
        profileId: 'T',
        source: KoiFirmwareSource.manual,
        version: r[3] as String,
        confirmedAt: DateTime.utc(2026),
      );
      final doc = {
        'version': 1,
        'protocol': 'tspl',
        'sgd': null,
        'commands': [
          [r[0], r[1]],
        ],
      };
      final program = KoiNativeProgram.fromJson(doc);
      final expected = r[4] as String;
      final why = '${r[0]} ${r[3]}';
      expect(
        program.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
        r[2],
        reason: why,
      );
      for (final mode in KoiCompatibilityMode.values) {
        final issues = program
            .checkTarget(profile, mode: mode, firmware: version)
            .where((e) => e.code != 'unverifiedRaw');
        expect(issues.map((e) => e.code), [
          if (expected != 'ok') expected,
        ], reason: why);
        if (issues.isNotEmpty) {
          expect(
            issues.single.isError,
            expected == 'unsupportedFirmware' ||
                mode == KoiCompatibilityMode.strict,
            reason: why,
          );
        }
      }
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: Scaffold(
            body: NativeCommandDialog(
              initialProtocol: KoiCommandProtocol.tspl,
              profile: profile,
              firmware: version,
            ),
          ),
        ),
      );
      clip = jsonEncode(doc);
      tester
          .widget<IconButton>(
            find.byWidgetPredicate(
              (w) => w is IconButton && w.tooltip == '从剪贴板导入序列 JSON',
            ),
          )
          .onPressed!();
      await tester.pump();
      final copy = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, '复制指令字节'),
      );
      expect(
        copy.onPressed == null,
        expected == 'unsupportedFirmware',
        reason: why,
      );
      expect(
        find.textContaining('commands[0]'),
        expected == 'ok' ? findsNothing : findsOneWidget,
        reason: why,
      );
      if (copy.onPressed != null) {
        clip = null;
        copy.onPressed!();
        await tester.pump();
        expect(clip!.replaceAll(' ', '').toLowerCase(), r[2], reason: why);
      }
      report.writeln([r[0], jsonEncode(r[1]), r[3], expected, r[5]].join('\t'));
    }
    expect(inputs, hasLength(expectedCount));
    out.writeAsStringSync(report.toString());
  }, timeout: const Timeout(Duration(minutes: 5)));
}
