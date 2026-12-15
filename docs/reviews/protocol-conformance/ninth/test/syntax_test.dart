import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

/// Only the syntax registers below are invariant. Print rate, tag memory,
/// barcode contents and other printer state are deliberately outside this test.
void main() {
  final out = Platform.environment['KOI_NINTH_OUT']!;
  for (final p in [KoiCommandProtocol.zpl, KoiCommandProtocol.cpcl]) {
    final z = p == KoiCommandProtocol.zpl;
    final allowed = z
        ? const {'^PR', '^RLM', '^B0', '^BO'}
        : const {'B', 'VB', 'BARCODE', 'VBARCODE'};
    final catalog = {
      for (final form in KoiNativeCommandCatalog.forProtocol(p)) form.id: form,
    };
    final raw = File('$out/confirmed-replay/replay/' + p.name + '/cases.jsonl');
    final cases = raw
        .readAsLinesSync()
        .map((s) => jsonDecode(s) as Map<String, dynamic>)
        .where((row) {
          final want = row['expected'] as Map;
          return allowed.contains(row['command']) &&
              want.containsKey('bytes') &&
              !want.containsKey('after');
        })
        .toList();
    for (final custom in [false, true]) {
      test('$p syntax preservation, custom=$custom', () {
        final initialZ = z && custom
            ? KoiZplSyntax(formatPrefix: 35, controlPrefix: 37, delimiter: 59)
            : const KoiZplSyntax.standard();
        final initialC = !z && custom
            ? KoiCpclSyntax(startKey: 35, lineMode: KoiCpclLineMode.lf)
            : const KoiCpclSyntax.standard();
        final initial = z
            ? (custom ? 'ZPL 35/37/59 dots' : 'ZPL 94/126/44 dots')
            : (custom ? 'CPCL 35 lf' : 'CPCL 33 crLf');
        final results = <String>{};
        for (final row in cases) {
          final id = row['id'] as String;
          final command = row['command'] as String;
          final args = (row['args'] as List).cast<String>();
          final baseline = ((row['expected'] as Map)['bytes'] as List)
              .cast<int>();
          final expected = !custom
              ? baseline
              : z
              ? [
                  35,
                  for (final v in baseline.skip(1))
                    if (v == 44) 59 else v,
                ]
              : [...baseline.take(baseline.length - 2), 10];
          final program = KoiNativeProgram(
            protocol: p,
            zpl: initialZ,
            cpcl: initialC,
            instructions: [(command, args)],
          );
          final imported = KoiNativeProgram.fromJson(program.toJson());
          final native = catalog[command]!.encodeRequest(
            args,
            zplSyntax: initialZ,
            cpclSyntax: initialC,
          );
          for (final request in [
            native,
            program.steps.single.request,
            imported.steps.single.request,
          ]) {
            final zs = request.zplSyntax;
            final cs = request.cpclSyntax;
            final end = z
                ? 'ZPL ' +
                      [
                        zs.formatPrefix,
                        zs.controlPrefix,
                        zs.delimiter,
                      ].join('/') +
                      ' ' +
                      zs.measurementUnit.name
                : 'CPCL ' + cs.startKey.toString() + ' ' + cs.lineMode.name;
            expect(end, initial, reason: id);
            expect(request.bytes, expected, reason: id);
          }
          expect(
            KoiPreviewRenderer.nativeTrace(imported).single,
            startsWith('模拟 · $initial · '),
            reason: id,
          );
          expect(results.add(id), isTrue);
        }
        expect(results.length, z ? 8510 : 232);
        File('$out/' + p.name + '-$custom.ids')
            .writeAsStringSync(results.join('\n') + '\n');
      });
    }
  }
}
