import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

void main() {
  final dir = Platform.environment['KOI_TARGET_PROBE']!;
  final cases = jsonDecode(
    File('$dir/versions.json').readAsStringSync(),
  ) as List<dynamic>;
  final historical = File(Platform.environment['KOI_MODELS']!)
      .readAsLinesSync()
      .skip(1)
      .map((l) => l.split('\t'))
      .toList();
  test(
    'family alone and bindings from other profiles never establish support',
    () {
      expect(historical, hasLength(62));
      final seen = <String>{};
      final observations = StringBuffer('表页\t行\t系列\t固件族\t无版本\t错绑\t跨系列\n');
      for (final model in historical) {
        final profile = KoiPrinterProfile(
          id: '${model[0]}-${model[1]}',
          name: model[2],
          vendor: 'TSC',
          protocols: const [KoiCommandProtocol.tspl],
          connections: const [KoiConnectionType.ble],
        );
        expect(seen.add(profile.id), isTrue);
        var probes = 0;
        for (final raw in cases) {
          final r = raw as List<dynamic>;
          if (r[4] != 'unsupportedFirmware') continue;
          probes++;
          final program = KoiNativeProgram(
            protocol: KoiCommandProtocol.tspl,
            instructions: [
              (r[0] as String, (r[1] as List<dynamic>).cast<String>()),
            ],
          );
          KoiFirmwareBinding binding(String id, String version) =>
              KoiFirmwareBinding(
                deviceId: 'local',
                profileId: id,
                version: version,
                source: KoiFirmwareSource.device,
                confirmedAt: DateTime.utc(2026),
              );
          for (final version in [
            null,
            binding('other', r[3] as String),
            binding(
              profile.id,
              (r[3] as String).startsWith('V') ? 'A9.99 EZ' : 'V9.99 EZ',
            ),
          ]) {
            for (final mode in KoiCompatibilityMode.values) {
              final issues = program
                  .checkTarget(profile, mode: mode, firmware: version)
                  .where((e) => e.code != 'unverifiedRaw');
              if (issues.length != 1 ||
                  issues.single.code != 'unknownFirmware' ||
                  issues.single.isError !=
                      (mode == KoiCompatibilityMode.strict)) {
                fail('${profile.id} ${r[0]} ${version?.version} $mode $issues');
              }
            }
          }
        }
        expect(probes, 120);
        observations.writeln(
          [
            model[0],
            model[1],
            model[2],
            model[5],
            probes,
            probes,
            probes,
          ].join('\t'),
        );
      }
      File('$dir/models.tsv').writeAsStringSync(observations.toString());
    },
  );
  test('TDP247 SELFTEST SYSTEM and _VERSION\$ carry different information', () {
    const profile = KoiPrinterProfile(
      id: '16-23',
      name: 'TDP247',
      vendor: 'TSC',
      protocols: [KoiCommandProtocol.tspl],
      connections: [KoiConnectionType.ble],
    );
    final reference = historical.singleWhere(
      (r) => r[0] == '16' && r[1] == '23',
    );
    expect(reference[3].split(','), contains('TDP-247'));
    expect(reference[5], 'V');
    final tested = <String>{};
    for (final raw in cases) {
      final r = raw as List<dynamic>;
      if (r[4] != 'unsupportedFirmware') continue;
      final program = KoiNativeProgram(
        protocol: KoiCommandProtocol.tspl,
        instructions: [
          (r[0] as String, (r[1] as List<dynamic>).cast<String>()),
        ],
      );
      final required =
          cases
              .cast<List<dynamic>>()
              .where(
                (s) =>
                    s[0] == r[0] &&
                    jsonEncode(s[1]) == jsonEncode(r[1]) &&
                    s[4] == 'ok',
              )
              .map((s) => s[3] as String)
              .toList()
            ..sort();
      final minimum = required.first;
      for (final version in ['7.00', '7.00 EZ', 'V7.00 EZ']) {
        final confirmed = version.startsWith('V') && minimum.startsWith('V');
        final expected = !confirmed
            ? 'unknownFirmware'
            : minimum.compareTo('V7.00 EZ') > 0
            ? 'unsupportedFirmware'
            : 'ok';
        final results = program
            .checkTarget(
              profile,
              firmware: KoiFirmwareBinding(
                deviceId: 'reference',
                profileId: profile.id,
                version: version,
                source: KoiFirmwareSource.manual,
                confirmedAt: DateTime.utc(2026),
              ),
            )
            .where((e) => e.code != 'unverifiedRaw');
        expect(results.map((e) => e.code), [
          if (expected != 'ok') expected,
        ], reason: '${r[0]} $version $minimum');
        tested.add(expected);
      }
    }
    expect(tested, {'ok', 'unsupportedFirmware', 'unknownFirmware'});
  });
}
