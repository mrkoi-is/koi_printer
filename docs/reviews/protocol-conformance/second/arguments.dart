// Inventory only. No encoder output, field examples or range information is
// used as an oracle. Run at the workspace root and redirect stdout to a file.
import 'dart:io';

import 'package:koi_printer_command/koi_printer_command.dart';

void main() {
  for (final p in KoiCommandProtocol.values) {
    for (final sgd in [false, true]) {
      final entry = p.name + (sgd ? '.sgd' : '');
      final commands = sgd
          ? KoiNativeCommandCatalog.forZebraSgd(p)
          : KoiNativeCommandCatalog.forProtocol(p);
      for (final c in commands) {
        stdout.writeln('$entry\t${c.id}\t${c.arguments.length}');
      }
    }
  }
}
