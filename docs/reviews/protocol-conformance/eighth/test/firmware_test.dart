import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

void main() {
  final entries = File(Platform.environment['KOI_TSC_BUILDS']!)
      .readAsLinesSync()
      .skip(1);
  final models = <String>{};
  for (final line in entries) {
    final [model, version, date, source] = line.split('\t');
    test('$model $version on $date respects TSPL 3.0 pp. 50 and 313', () async {
      expect(models.add(model), isTrue);
      expect(DateTime.parse(date).year, inInclusiveRange(2018, 2026));
      for (final site in source.split('|')) {
        expect(Uri.parse(site).host, endsWith('.tscprinters.com'));
      }
      final profile = KoiPrinterProfile(
        id: model,
        name: model,
        vendor: 'TSC',
        protocols: const [KoiCommandProtocol.tspl],
        connections: const [KoiConnectionType.network],
      );
      final binding = KoiFirmwareBinding(
        deviceId: 'fixture-$model',
        profileId: model,
        version: version,
        model: model,
        source: KoiFirmwareSource.manual,
        confirmedAt: DateTime.utc(2026, 12, 14),
      );
      // Only explicit V... EZ and A... EZD spellings. Do not silently
      // turn an archive suffix, custom build or different dialect into one.
      for (final (command, argument, expected) in [
        (
          'SET RESPONSE',
          'ON',
          version == 'V7.08 EZ' ? 'unsupportedFirmware' : 'unknownFirmware',
        ),
        (
          'EXPORT CONFIG',
          'Save2026.CFG',
          switch (version) {
            'A2.12 EZD' => 'unsupportedFirmware',
            'A2.18 EZD' => null,
            _ => 'unknownFirmware',
          },
        ),
      ]) {
        final program = KoiNativeProgram(
          protocol: KoiCommandProtocol.tspl,
          instructions: [
            (command, [argument]),
          ],
        );
        for (final mode in KoiCompatibilityMode.values) {
          final diagnostics = program.checkTarget(
            profile,
            firmware: binding,
            mode: mode,
          );
          final issues = diagnostics.where((d) => d.code != 'unverifiedRaw');
          expect(issues.map((d) => d.code), [if (expected != null) expected]);
          if (expected != null) {
            expect(
              issues.single.isError,
              expected == 'unsupportedFirmware' ||
                  mode == KoiCompatibilityMode.strict,
            );
          }
          expect(
            diagnostics.singleWhere((d) => d.code == 'unverifiedRaw').isError,
            mode == KoiCompatibilityMode.strict,
          );
        }
      }
    });
  }
}
