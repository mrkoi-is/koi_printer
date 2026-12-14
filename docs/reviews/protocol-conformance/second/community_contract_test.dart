// Local wire-only checks. Does not open a printer connection.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';
import 'package:koi_printer_connection/src/transport/koi_io.dart';

void main() {
  test('ZPL pp. 263 and 265 distinguish interactive ZBI headers from silent startup', () {
    final forms = {
      for (final f in KoiNativeCommandCatalog.forProtocol(
        KoiCommandProtocol.zpl,
      ))
        f.id: f,
    };
    for (final syntax in [
      const KoiZplSyntax.standard(),
      KoiZplSyntax(formatPrefix: 33, controlPrefix: 64, delimiter: 59),
    ]) {
      for (final echo in ['Y', 'N']) {
        for (final console in ['Y', 'N']) {
          final r = forms['^JI']!.encodeRequest([
            'R:TEST.BAS',
            console,
            echo,
            '50',
          ], zplSyntax: syntax);
          expect(r.reply != null, console == 'Y');
          expect(koiReplyFramingForNativeRequest(r) != null, console == 'Y');
          expect(
            koiReplyFramingForRequest(r.bytes, zplSyntax: syntax) != null,
            console == 'Y',
          );
        }
      }
      final immediate = forms['~JI']!.encodeRequest([], zplSyntax: syntax);
      expect(
        koiReplyFramingForNativeRequest(immediate)!.waitForDeadline,
        isTrue,
      );
      expect(
        koiReplyFramingForRequest(
          immediate.bytes,
          zplSyntax: syntax,
        )!.waitForDeadline,
        isTrue,
      );
    }
    for (final raw in [
      '^JIR:TEST.BAS',
      '^JIR:TEST.BAS,,N,50',
      '^XA^JIE:TEST.BAE,Y,N,50^XZ',
    ]) {
      expect(koiReplyFramingForRequest(ascii.encode(raw)), isNotNull);
    }
    for (final raw in [
      '^JI',
      '^JIR:TEST.TXT,Y,Y,50',
      '^JIR:TEST.BAS,N,Y,50',
      '^JIR:TEST.BAS,Y,N,50^FO1,2',
    ]) {
      expect(koiReplyFramingForRequest(ascii.encode(raw)), isNull);
    }
  });

  for (final p in [KoiCommandProtocol.cpcl, KoiCommandProtocol.zpl]) {
    test('SmartKiosk settings keep distinct setting keys on ${p.name}', () {
      final forms = {
        for (final f in KoiNativeCommandCatalog.forZebraSgd(p)) f.id: f,
      };
      for (final (key, value) in [
        ('wlan.operating_mode', 'infrastructure'),
        ('wlan.country_code', 'europe'),
        ('wlan.allowed_band', 'all'),
        ('wlan.region_code', 'rest of world'),
        ('ezpl.print_method', 'thermal trans'),
        ('ezpl.media_type', 'gap/notch'),
      ]) {
        final request = forms['setvar $key']!.encodeRequest([value]);
        expect(request.bytes, ascii.encode('! U1 setvar "$key" "$value"\r\n'));
        expect(request.reply, isNull);
      }
      expect(
        forms['do zpl.calibrate']!.encodeRequest([]).bytes,
        ascii.encode('! U1 do "zpl.calibrate" ""\r\n'),
      );
    });
    test('Zebra article 000034877 and Link-OS verbs on ${p.name}', () {
      final catalog = {
        for (final f in KoiNativeCommandCatalog.forZebraSgd(p)) f.id: f,
      };
      final action = catalog['do device.unpause']!.encodeRequest(['now']);
      expect(action.bytes, ascii.encode('! U1 do "device.unpause" "now"\r\n'));
      expect(action.reply, isNull);
      final query = catalog['getvar wlan.country_code']!.encodeRequest([]);
      expect(query.bytes, ascii.encode('! U1 getvar "wlan.country_code"\r\n'));
      final reply = koiReplyFramingForNativeRequest(query)!;
      for (final value in ['"?"', '""', '"europe"']) {
        final bytes = ascii.encode(value);
        for (var i = 0; i < bytes.length; i++) {
          expect(
            reply.inspect(bytes.sublist(0, i)),
            KoiReplyProgress.incomplete,
          );
        }
        expect(reply.inspect(bytes), KoiReplyProgress.complete);
      }
    });
  }

  test('Mobile Wireless Configuration Guide H1, page 21, generic CPCL', () {
    final forms = {
      for (final f in KoiNativeCommandCatalog.forProtocol(
        KoiCommandProtocol.cpcl,
      ))
        f.id: f,
    };
    const key = 'wlan.international_mode';
    final read = forms['getvar']!.encodeRequest([key]);
    expect(
      read.bytes,
      ascii.encode('! U1 getvar "wlan.international_mode"\r\n'),
    );
    expect(read.reply, isNotNull);
    for (final value in ['on', 'off']) {
      final request = forms['setvar']!.encodeRequest([key, value]);
      expect(
        request.bytes,
        ascii.encode('! U1 setvar "wlan.international_mode" "$value"\r\n'),
      );
      expect(request.reply, isNull);
    }
  });

  test('TSPL and CPCL status bytes include non-text data', () {
    for (final packet in [
      [27, 33, 63],
      [27, 104],
    ]) {
      final framing = koiReplyFramingForRequest(packet)!;
      expect(framing.inspect([]), KoiReplyProgress.incomplete);
      for (var byte = 0; byte <= 255; byte++) {
        expect(framing.inspect([byte]), KoiReplyProgress.complete);
        expect(framing.inspect([byte, 10]), KoiReplyProgress.invalid);
      }
    }
  });

  test(
    'TSPL extended status across every partition of an eight-byte frame',
    () async {
      const query = [27, 33, 83];
      const sample = [2, 64, 64, 64, 64, 3, 13, 10];
      final rule = koiReplyFramingForRequest(query)!;
      for (final index in [0, 5, 6, 7]) {
        expect(
          rule.inspect([...sample]..[index] = 0),
          KoiReplyProgress.invalid,
        );
      }
      for (var mask = 0; mask < 128; mask++) {
        final controller = StreamController<List<int>>.broadcast(sync: true);
        final router = KoiByteStreamRouter()..attach(controller.stream);
        try {
          final response = await router.request(query, (sent) async {
            expect(sent, query);
            var start = 0;
            for (var end = 1; end <= sample.length; end++) {
              if (end != sample.length && (mask & (1 << (end - 1))) == 0)
                continue;
              controller.add(sample.sublist(start, end));
              start = end;
              await Future<void>.value();
            }
          }, timeout: const Duration(milliseconds: 5));
          expect(response, sample, reason: 'mask=$mask');
        } finally {
          await router.dispose();
          await controller.close();
        }
      }
    },
  );
}
