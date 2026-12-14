import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

KoiNativeCommand _form(String id) => KoiNativeCommandCatalog.forProtocol(
  KoiCommandProtocol.cpcl,
).singleWhere((command) => command.id == id);

void main() {
  // P1073699-001 pp.124–126. Expected forms are independent of the catalog.
  const text = [
    'TEXT',
    'TEXT90',
    'TEXT180',
    'TEXT270',
    'VTEXT',
    'T',
    'T90',
    'T180',
    'T270',
    'VT',
  ];
  const data = 'One\n\nThree';
  for (final opener in ['ML', 'MULTILINE']) {
    for (final (suffix, verbs, font, header) in [
      ('', text, ['7', '0'], '7 0'),
      (' FG', text, ['1'], 'FG 1'),
      (' <TrueType>', text, ['A.TTF', '20', '30'], 'A.TTF 20 30'),
      (
        ' <scaled>',
        ['SCALE-TEXT', 'VSCALE-TEXT', 'ST', 'VST'],
        ['A.TTF', '10', '10'],
        'A.TTF 10 10',
      ),
      (
        ' <fitted>',
        ['SCALE-TO-FIT', 'VSCALE-TO-FIT', 'STF', 'VSTF'],
        ['B.TTF', '378', '40'],
        'B.TTF 378 40',
      ),
    ]) {
      test('$opener$suffix closing verb and header layout', () {
        final cmd = _form('$opener$suffix');
        for (final verb in verbs) {
          final args = ['24', verb, ...font, '40', '20', data];
          for (final mode in KoiCpclLineMode.values) {
            final syntax = KoiCpclSyntax(startKey: 33, lineMode: mode);
            final eol = switch (mode) {
              KoiCpclLineMode.cr || KoiCpclLineMode.lf => '\n',
              _ => '\r\n',
            };
            for (final split in [true, false]) {
              for (final end in ['ENDML', 'ENDMULTILINE']) {
                final option = split ? 'NEWLINE + $end' : end;
                final wire = cmd.encodeWithCpclSyntax([
                  ...args,
                  option,
                ], syntax);
                final sep = split ? eol : ' ';
                expect(
                  wire.bytes,
                  ascii.encode(
                    '$opener 24$sep$verb $header 40 20$eol'
                    'One$eol${eol}Three$eol$end$eol',
                  ),
                );
                expect(wire.syntax.lineMode, mode);
              }
            }
          }
          expect(cmd.encode(args), cmd.encode([...args, 'ENDMULTILINE']));
        }
      });
    }
  }

  test('invalid terminator or data cannot introduce another command', () {
    final form = _form('ML');
    const head = ['24', 'TEXT', '7', '0', '40', '20'];
    expect(() => form.encode([...head, data, 'PRINT']), throwsFormatException);
    for (final token in ['ENDML', 'ENDMULTILINE']) {
      expect(
        () =>
            form.encode([...head, 'ABC\r\n$token\r\nPRINT', 'NEWLINE + ENDML']),
        throwsFormatException,
      );
    }
    expect(form.encode([...head, 'X' * 8191, 'ENDML']), isNotEmpty);
    expect(
      () => form.encode([...head, 'X' * 8192, 'ENDML']),
      throwsFormatException,
    );
  });
}
