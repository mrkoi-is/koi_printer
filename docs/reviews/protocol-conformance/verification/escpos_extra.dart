// Epson TM reference, GS ( L functions 48..52 and GS ( M functions 1..3.
// Store 1 is a protocol example. Slot availability depends on the model.
import 'dart:io';

import 'package:koi_printer_command/koi_printer_command.dart';

void main() {
  final forms = KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.escPos);
  stdout.writeln(
    'protocol\tlocator\tform\texpectedHex\tobservedHex\targs\tverdict',
  );
  void check(
    Object row,
    String name,
    List<Object> values,
    List<int>? expected,
  ) {
    String hex(List<int> bytes) =>
        bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    final args = values.map((n) => '$n').toList();
    final command = forms.singleWhere((f) => f.id == name);
    final want = expected == null ? 'reject' : hex(expected);
    String actual;
    try {
      actual = hex(command.encode(args));
    } on FormatException {
      actual = 'reject';
    }
    final verdict = actual == want ? 'PASS' : 'FAIL';
    stdout.writeln(
      ['escPos', row, name, want, actual, args.join(','), verdict].join('\t'),
    );
    if (actual != want) exitCode = 1;
  }

  // FF in page mode. ACK/NAK/CAN are host responses in the GS ( C
  // handshaking section. TEXT is a library alias for literal ASCII only.
  check(3, 'FF', [], [12]);
  check(99, 'ACK', [], [6]);
  check(99, 'NAK', [], [21]);
  check(99, 'CAN <response>', [], [24]);
  check('ASCII', 'TEXT', ['Az 09'], [65, 122, 32, 48, 57]);
  // DLE DC4 function 3, format only. Model-specific limits are separate.
  check(
    10,
    'DLE DC4 <fn=3> <pattern>',
    [1, 1, 1, 1, 1],
    [16, 20, 3, 1, 1, 1, 1, 1],
  );
  check(146, 'GS ( L <fn=64>', [], [29, 40, 76, 4, 0, 48, 64, 75, 67]);
  for (final (row, numbers) in const [
    (141, [0, 48]),
    (143, [2, 50]),
    (144, [3, 51]),
    (145, [4, 52]),
  ]) {
    for (final fn in numbers) {
      check(row, 'GS ( L <fn=$fn>', [], [29, 40, 76, 2, 0, 48, fn]);
    }
  }
  for (final fn in [1, 49]) {
    for (final x in [49, 50, 51, 52]) {
      for (final y in [49, 50, 51, 52]) {
        final ok = (x == 50 && y == 50) || (x == 51 && y == 51);
        check(142, 'GS ( L <fn=$fn>', [
          x,
          y,
        ], ok ? [29, 40, 76, 4, 0, 48, fn, x, y] : null);
      }
    }
  }
  for (final (row, numbers, slots) in const [
    (161, [1, 49], [1]),
    (162, [2, 50], [0, 48, 1]),
    (163, [3, 51], [0, 48, 1]),
  ]) {
    for (final fn in numbers) {
      for (final m in slots) {
        check(row, 'GS ( M <fn=$fn>', [m], [29, 40, 77, 2, 0, fn, m]);
      }
    }
  }
}
