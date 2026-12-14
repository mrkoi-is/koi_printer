import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';

const _special = {
  'device.host_status',
  'device.super_host_status',
  'file.dir',
  'rfid.log.entries',
  'zpl.system_status',
};

void main() {
  final guide = File(
    '../docs/reviews/protocol-conformance/sgd-operations.json',
  );
  final rows = (jsonDecode(guide.readAsStringSync()) as List)
      .cast<List<dynamic>>();
  final ordinary = {
    for (final row in rows)
      if (row[1] == 'getvar' &&
          row[3] != 'conflict' &&
          !_special.contains(row[2]))
        row[2] as String,
    'device.serial_number.option_board_date',
    'ip.telnet.enable',
    'alerts.tracked_settings.log',
    'rfid.adaptive_antenna',
    'rfid.adaptive_sweep',
    'wlan.wep.key_format',
  };
  for (final protocol in [KoiCommandProtocol.zpl, KoiCommandProtocol.cpcl]) {
    final catalog = {
      for (final c in KoiNativeCommandCatalog.forZebraSgd(protocol)) c.id: c,
    };

    test('${protocol.name} SGD quoted values keep their response window', () {
      // P1134473-11EN p. 607 specifies "?" for unsupported/unset values.
      // A trailing quote may still be inside a value until the deadline.
      expect(ordinary, hasLength(849));
      for (final name in ordinary) {
        final request = catalog['getvar $name']!.encodeRequest([]);
        for (final framing in [
          koiReplyFramingForNativeRequest(request)!,
          koiReplyFramingForRequest(ascii.encode('! U1 getvar "$name" '))!,
        ]) {
          expect(framing.waitForDeadline, isTrue, reason: name);
          for (final sample in ['"?"', '""', '"a"b"', '"[{"value":"new"}]"']) {
            expect(
              framing.inspect(ascii.encode(sample)),
              KoiReplyProgress.complete,
              reason: name,
            );
          }
          expect(
            framing.inspect(ascii.encode('"abc')),
            KoiReplyProgress.incomplete,
            reason: name,
          );
          expect(
            framing.inspect(ascii.encode('"a\x00b"')),
            KoiReplyProgress.invalid,
            reason: name,
          );
        }
      }
    });

    test('${protocol.name} SGD branches, enumerations and raw files', () {
      KoiReplyFraming read(String id, [List<String> args = const []]) =>
          koiReplyFramingForNativeRequest(catalog[id]!.encodeRequest(args))!;
      for (final name in ['alerts', 'weblink', 'wlan', 'device.user_vars']) {
        final frame = read('getvar $name');
        final payload = ascii.encode('$name.\r\n$name.test : 1\r\n');
        expect(frame.waitForDeadline, isTrue);
        expect(frame.inspect(payload), KoiReplyProgress.complete);
        expect(
          frame.inspect(payload.sublist(0, payload.length - 1)),
          KoiReplyProgress.incomplete,
        );
        expect(
          frame.inspect(ascii.encode('other.\r\nother.name : 1\r\n')),
          KoiReplyProgress.invalid,
        );
      }
      for (final name in ['all', 'allc', 'allv', 'allcv']) {
        final frame = read('getvar $name');
        final payload = ascii.encode('comm.\r\ncomm.baud : 9600\r\n""');
        for (var end = 0; end < payload.length; end++) {
          expect(
            frame.inspect(payload.sublist(0, end)),
            KoiReplyProgress.incomplete,
          );
        }
        expect(frame.inspect(payload), KoiReplyProgress.complete);
      }
      for (final (id, args) in <(String, List<String>)>[
        ('getvar file.dir', []),
        ('setvar file.dir', ['R:']),
        ('do file.dir', ['R:']),
        ('setvar file.type', ['R:TEST.ZPL']),
        ('do file.type', ['R:TEST.ZPL']),
      ]) {
        final frame = read(id, args);
        expect(frame.waitForDeadline, isTrue);
        expect(frame.inspect([]), KoiReplyProgress.incomplete);
        expect(
          frame.inspect([0, 1, 0x0d, 0x0a, 0xff]),
          KoiReplyProgress.complete,
        );
      }
    });
  }
}
