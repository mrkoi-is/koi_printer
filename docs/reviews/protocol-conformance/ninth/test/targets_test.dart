import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

const _key = 'media.small_label.enhanced_length_calibration';
const _profile = KoiPrinterProfile(
  id: 'candidate',
  name: 'Fixture',
  vendor: 'Test',
  protocols: [
    KoiCommandProtocol.tspl,
    KoiCommandProtocol.zpl,
    KoiCommandProtocol.cpcl,
  ],
  connections: [KoiConnectionType.network],
);
KoiFirmwareBinding _manual(String model, String version) => KoiFirmwareBinding(
  model: model,
  profileId: _profile.id,
  deviceId: 'fixture',
  source: KoiFirmwareSource.manual,
  confirmedAt: DateTime.utc(2026, 12, 14),
  version: version,
);

Iterable<List<String>> _rows(String name) =>
    File(Platform.environment['KOI_NINTH_OUT']! + '/$name.tsv')
        .readAsLinesSync()
        .skip(1)
        .map((l) => l.split('\t'));

void main() {
  test('TSPL 3.0 version thresholds on 80 candidate pairs and both modes', () {
    var checks = 0;
    for (final row in _rows('targets')) {
      final binding = _manual(row[1], row[2]);
      for (final mode in KoiCompatibilityMode.values) {
        for (final (form, argument, want) in [
          ('SET MENULOCK', 'ON', row[6]),
          ('EXPORT CONFIG', 'Save2026.CFG', row[7]),
          ('SET RESPONSE', 'ON', row[8]),
        ]) {
          final program = KoiNativeProgram(
            protocol: KoiCommandProtocol.tspl,
            instructions: [
              (form, [argument]),
            ],
          );
          final issues = program.checkTarget(
            _profile,
            mode: mode,
            firmware: binding,
          );
          final strict = mode == KoiCompatibilityMode.strict;
          expect(issues.map((e) => (e.code, e.isError)), [
            if (want != 'ok') (want, strict || want == 'unsupportedFirmware'),
            ('unverifiedRaw', strict),
          ], reason: '$row $form $mode');
          checks++;
        }
      }
    }
    expect(checks, 480);
  });

  test('a Link-OS build match never grants a disputed verb or an option', () {
    var cells = 0;
    for (final row in _rows('disputes')) {
      final [model, build, _, _, p, f, outcome] = row;
      final binding = _manual(model, build);
      final protocol = KoiCommandProtocol.values.byName(p);
      final framing = KoiSgdFraming.values.byName(f);
      expect(outcome, 'unverified');
      final wire = switch (framing) {
        KoiSgdFraming.batch => '! U setvar "device.unpause" "" END \r\n',
        KoiSgdFraming.crLf => '! U1 setvar "device.unpause" ""\r\n',
        KoiSgdFraming.space => '! U1 setvar "device.unpause" "" ',
      };
      for (final mode in KoiCompatibilityMode.values) {
        final strict = mode == KoiCompatibilityMode.strict;
        final problems = koiCompatibilityIssues(
          KoiLabelDocument(elements: [KoiRawCommandElement(wire)]),
          protocol,
          mode: mode,
          firmware: binding,
          profileId: _profile.id,
        );
        expect(problems.map((d) => (d.code, d.isError)), [
          ('ambiguousSgdSetter', strict),
          ('unverifiedRaw', strict),
        ]);
        for (final (verb, params) in [
          ('getvar', <String>[]),
          ('setvar', ['enabled']),
          ('setvar', ['disabled']),
        ]) {
          final program = KoiNativeProgram(
            protocol: protocol,
            framing: framing,
            instructions: [('$verb $_key', params)],
          );
          final issues = program.checkTarget(
            _profile,
            mode: mode,
            firmware: binding,
          );
          expect(issues.map((e) => (e.code, e.isError)), [
            ('unknownFirmware', strict),
            ('unverifiedRaw', strict),
          ], reason: row.join(' '));
        }
        cells++;
      }
    }
    expect(cells, 660);
  });
}
