import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/widgets/native_command_dialog.dart';
import 'package:material_ui/material_ui.dart';

const keyName = 'media.small_label.enhanced_length_calibration';
const profile = KoiPrinterProfile(
  id: 'p',
  name: 'ZT610',
  vendor: 'Zebra',
  protocols: [KoiCommandProtocol.cpcl, KoiCommandProtocol.zpl],
  connections: [KoiConnectionType.ble],
);

KoiFirmwareBinding target(
  String version, {
  String? model = 'ZT610',
  String id = 'p',
}) => KoiFirmwareBinding(
  deviceId: 'local',
  profileId: id,
  version: version,
  source: KoiFirmwareSource.manual,
  confirmedAt: DateTime.utc(2026),
  model: model,
);

void main() {
  final rows = File(Platform.environment['KOI_ZT610']!)
      .readAsLinesSync()
      .skip(1)
      .map((r) => r.split('\t'))
      .toList();
  const good = 'V96.21.38Z';
  final targets = <(KoiFirmwareBinding?, String?)>[
    for (final row in rows)
      (target(row[1]), row.last == 'before' ? 'unsupportedFirmware' : null),
    (null, 'unknownFirmware'),
    (target(good, model: null), 'unknownFirmware'),
    (target(good, model: 'ZT620'), 'unknownFirmware'),
    (target('V96.21.37Z', id: 'other'), 'unknownFirmware'),
    (target('V96.21.39Z'), 'unknownFirmware'),
    (target('V80 .18'), 'unknownFirmware'),
  ];
  for (final p in [KoiCommandProtocol.zpl, KoiCommandProtocol.cpcl]) {
    for (final f in KoiSgdFraming.values) {
      String wrap(String op) => switch (f) {
        KoiSgdFraming.crLf => '! U1 $op\r\n',
        KoiSgdFraming.space => '! U1 $op ',
        KoiSgdFraming.batch => '! U $op END \r\n',
      };
      test('$p $f – release table and standalone elements', () {
        expect(rows, hasLength(15));
        for (final value in [null, 'enabled', 'disabled']) {
          final verb = value == null ? 'getvar' : 'setvar';
          final args = [if (value != null) value];
          final wire = wrap(
            value == null ? 'getvar "$keyName"' : 'setvar "$keyName" "$value"',
          );
          final program = KoiNativeProgram(
            protocol: p,
            framing: f,
            instructions: [('$verb $keyName', args)],
          );
          expect(ascii.decode(program.bytes), wire);
          for (final (fw, expected) in targets) {
            for (final mode in KoiCompatibilityMode.values) {
              Iterable<KoiDiagnostic> raw(String command) =>
                  koiCompatibilityIssues(
                    KoiLabelDocument(elements: [KoiRawCommandElement(command)]),
                    p,
                    mode: mode,
                    profileId: 'p',
                    firmware: fw,
                  );
              for (final (index, issues) in [
                program.checkTarget(profile, mode: mode, firmware: fw),
                raw(wire),
                if (p == KoiCommandProtocol.cpcl && f == KoiSgdFraming.crLf)
                  KoiNativeProgram(
                    protocol: p,
                    instructions: [
                      (verb, [keyName, ...args]),
                    ],
                  ).checkTarget(profile, mode: mode, firmware: fw),
              ].indexed) {
                expect(
                  issues
                      .where((d) => d.code != 'unverifiedRaw')
                      .map((d) => (d.code, d.isError)),
                  [
                    if (expected != null)
                      (
                        expected,
                        expected == 'unsupportedFirmware' ||
                            mode == KoiCompatibilityMode.strict,
                      ),
                  ],
                  reason: '$wire ${fw?.version}',
                );
                if (index == 0 && expected == null) {
                  expect(issues, isEmpty);
                  continue;
                }
                expect(
                  issues.singleWhere((d) => d.code == 'unverifiedRaw').isError,
                  mode == KoiCompatibilityMode.strict,
                );
              }
            }
          }
        }
        for (final mode in KoiCompatibilityMode.values) {
          final setter = wrap('setvar "device.unpause" ""');
          for (final cmd in [
            setter,
            '^FD$setter^FS',
            wrap('do "device.unpause" "now"'),
          ]) {
            final issues = koiCompatibilityIssues(
              KoiLabelDocument(elements: [KoiRawCommandElement(cmd)]),
              p,
              mode: mode,
              profileId: 'p',
            );
            expect(
              issues
                  .where((d) => d.code == 'ambiguousSgdSetter')
                  .map((d) => d.isError),
              [if (cmd == setter) mode == KoiCompatibilityMode.strict],
            );
          }
        }
      });
      testWidgets('$p $f – editor copy, diagnostics and target changes', (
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
        for (final value in [null, 'enabled', 'disabled']) {
          final verb = value == null ? 'getvar' : 'setvar';
          final key = UniqueKey();
          for (final (i, (fw, expected)) in targets.indexed) {
            await tester.pumpWidget(
              MaterialApp(
                home: Scaffold(
                  body: NativeCommandDialog(
                    key: key,
                    initialProtocol: p,
                    profile: profile,
                    firmware: fw,
                  ),
                ),
              ),
            );
            if (i == 0) {
              clip = jsonEncode({
                'version': 1,
                'protocol': p.name,
                'sgd': f.name,
                'commands': [
                  [
                    '$verb $keyName',
                    [if (value != null) value],
                  ],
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
            final copy = tester.widget<FilledButton>(
              find.widgetWithText(FilledButton, '复制指令字节'),
            );
            expect(
              copy.onPressed == null,
              expected == 'unsupportedFirmware',
              reason: '${fw?.version}',
            );
            expect(
              find.textContaining('未核实目标机型及固件'),
              expected == 'unknownFirmware' ? findsOneWidget : findsNothing,
            );
            if (copy.onPressed != null) {
              clip = null;
              copy.onPressed!();
              await tester.pump();
              final wire = wrap(
                value == null
                    ? 'getvar "$keyName"'
                    : 'setvar "$keyName" "$value"',
              );
              expect(
                clip,
                ascii
                    .encode(wire)
                    .map((b) => b.toRadixString(16).padLeft(2, '0'))
                    .join(' ')
                    .toUpperCase(),
              );
            }
          }
        }
      });
    }
  }
}
