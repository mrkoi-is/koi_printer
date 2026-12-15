import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/widgets/native_command_dialog.dart';
import 'package:material_ui/material_ui.dart';

const _profile = KoiPrinterProfile(
  id: 'z',
  name: 'Fixture',
  vendor: 'Zebra',
  protocols: [KoiCommandProtocol.zpl],
  connections: [KoiConnectionType.network],
);
KoiFirmwareBinding _hc({
  String version = 'V54.17.12Z',
  String profile = 'z',
  String model = 'HC100',
}) => KoiFirmwareBinding(
  deviceId: 'local',
  profileId: profile,
  model: model,
  version: version,
  source: KoiFirmwareSource.device,
  confirmedAt: DateTime.utc(2026, 12, 14),
);
final _rate = KoiNativeProgram(
  protocol: KoiCommandProtocol.zpl,
  instructions: const [
    ('^PW', ['812']),
    ('^LT', ['121']),
  ],
);

void main() {
  test('HC100 manual exceptions and exact binding', () async {
    final fixtures = File(Platform.environment['ELEVEN_HC']!).readAsLinesSync();
    final tested = <String>{};
    for (final line in fixtures) {
      final r = jsonDecode(line);
      final cmd = r['command'] as String;
      final args = List<String>.from(r['args']);
      final p = KoiNativeProgram(
        protocol: KoiCommandProtocol.zpl,
        instructions: [(cmd, args)],
      );
      final original = p.bytes.toList();
      final valid =
          cmd == '^PO' && args.first == 'I' ||
          cmd == '^LT' &&
              int.parse(args.first) >= 0 &&
              int.parse(args.first) <= 120;
      final warn = cmd == '~JG';
      tested.add(cmd);
      for (final mode in KoiCompatibilityMode.values) {
        for (final version in ['V54.17.12Z', 'V54.17.12ZP07']) {
          final fw = _hc(version: version);
          final issues = p
              .checkTarget(_profile, firmware: fw, mode: mode)
              .where((e) => e.code != 'unverifiedRaw')
              .toList();
          expect(issues.length, valid ? 0 : 1, reason: line);
          final trace = KoiPreviewRenderer.nativeTrace(p, firmware: fw).single;
          expect(trace.contains('HC100'), !valid);
          if (!valid) {
            expect(issues.single.path, 'commands[0]');
            expect(issues.single.isError, !warn);
            expect(trace, contains(warn ? '不执行校准' : cmd));
          }
          expect(p.bytes, original);
        }
        for (final stale in [_hc(profile: 'other'), _hc(model: 'HC1000')]) {
          expect(
            p
                .checkTarget(_profile, firmware: stale, mode: mode)
                .where((e) => e.code != 'unverifiedRaw'),
            isEmpty,
          );
        }
      }
    }
    expect(tested.length, 13);
  });
  testWidgets('P8 editor HC100 preview and confirmation button agree', (
    tester,
  ) async {
    final channel = tester.binding.defaultBinaryMessenger;
    channel.setMockMethodCallHandler(
      SystemChannels.platform,
      (m) async => m.method == 'Clipboard.getData'
          ? {'text': jsonEncode(_rate.toJson())}
          : null,
    );
    addTearDown(
      () => channel.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.binding.setSurfaceSize(const Size(1200, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(
            profile: _profile,
            firmware: _hc(),
            initialProtocol: KoiCommandProtocol.zpl,
            onProof: (_, _, _) => fail('blocked job escaped'),
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('从剪贴板导入序列 JSON'));
    await tester.pumpAndSettle();
    expect(find.textContaining('HC100 忽略 ^PW'), findsWidgets);
    expect(find.textContaining('0 至 120'), findsWidgets);
    for (final mode in ['兼容模式', '严格模式']) {
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, '原生打样'))
            .onPressed,
        isNull,
      );
      await tester.tap(find.text(mode));
      await tester.pumpAndSettle();
    }
  });
}
