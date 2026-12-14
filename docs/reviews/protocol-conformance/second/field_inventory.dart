// Coverage inventory only. Never derive expected wire bytes from a catalog.
import 'dart:convert';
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
        stdout.writeln(
          jsonEncode([
            entry,
            c.id,
            for (final a in c.arguments)
              {
                'label': a.label,
                'choices': a.choices,
                'min': a.minimum,
                'max': a.maximum,
                'optionalNumber': a.canOmitNumber,
              },
          ]),
        );
      }
    }
  }
}
