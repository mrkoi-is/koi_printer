import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

void main() {
  final forms = {
    for (final form in KoiNativeCommandCatalog.forProtocol(
      KoiCommandProtocol.cpcl,
    ))
      form.id: form,
  };
  for (final verb in ['B', 'VB', 'BARCODE', 'VBARCODE']) {
    for (final binary in [false, true]) {
      final name = '$verb AZTEC' + (binary ? ' <bytes>' : '');
      test('$name preserves ENDQR as data and reserves only ENDAZTEC', () {
        final form = forms[name]!;
        List<String> input(String data) => [
          '30',
          '40',
          '4',
          '47',
          '0',
          '0',
          '0',
          '',
          if (binary)
            ascii
                .encode(data)
                .map((b) => b.toRadixString(16).padLeft(2, '0'))
                .join()
          else
            data.replaceAll('\r\n', '\n'),
        ];
        for (final data in [
          'ENDQR',
          'A\r\nENDQR\r\nB',
          'ENDAZTECX',
          'XENDAZTEC',
        ]) {
          final wire = form.encodeRequest(input(data)).bytes;
          expect(
            wire,
            ascii.encode(
              '$verb AZTEC 30 40 XD 4 EC 47 F 0 ME 0\r\n$data\r\nENDAZTEC\r\n',
            ),
          );
        }
        for (final data in [
          'ENDAZTEC',
          'A\r\nENDAZTEC',
          'ENDAZTEC\r\nB',
          'A\r\nENDAZTEC\r\nB',
        ]) {
          expect(() => form.encodeRequest(input(data)), throwsFormatException);
        }
      });
    }
  }
}
