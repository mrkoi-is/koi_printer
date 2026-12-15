import 'dart:convert';
import 'dart:io';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

// P1134473-11EN Rev A, pp. 607–608 and 613–1564. Expectations are
// extracted independently of the Dart registry by tool/sgd_reference.py.
const _responses = {
  'setvar file.dir',
  'do file.dir',
  'do file.type',
  'setvar file.type',
};
const _conflictingHeadings = {
  'setvar device.unpause',
  'setvar usb.mirror.path',
  'getvar wlan.region_code',
  'getvar rfid.antenna_sweep',
};
// These pages require the literal "" with no user-supplied input. [null]
// in the fixture means the wire carries no parameter, even for a mutation.
const _literalEmpty = {
  686,
  737,
  744,
  755,
  783,
  805,
  816,
  825,
  827,
  835,
  839,
  849,
  863,
  900,
  961,
  1063,
  1064,
  1067,
  1068,
  1069,
  1070,
  1085,
  1292,
  1509,
  1564,
};

// Branches, out-of-section examples and documented alternative spellings
// do not count a second time as dedicated manual command sections.
const _extraReads = {
  'all',
  'allc',
  'allcv',
  'allv',
  'device.serial_number.option_board_date',
  'device.user_vars',
  'rfid.adaptive_antenna',
  'rfid.adaptive_sweep',
  'wlan',
  'wlan.region_code',
  'wlan.wep.key_format',
  'ip.telnet.enable',
  'alerts.tracked_settings.log',
  'weblink',
  'alerts',
};

// Closed numeric ranges from the guide's Values blocks. The Kerberos
// ranges on pp. 1469–1473 describe string lengths and are tested separately.
const _ranges = {
  'setvar alerts.http.logging.max_entries': (0, 10000), // p. 624
  'do alerts.http.logging.max_entries': (0, 10000), // p. 624
  'setvar alerts.tracked_settings.max_log_entries': (0, 10000), // p. 631
  'do alerts.tracked_settings.max_log_entries': (0, 10000), // p. 631
  'setvar alerts.tracked_sgds.max_log_entries': (0, 10000), // p. 633
  'do alerts.tracked_sgds.max_log_entries': (0, 10000), // p. 633
  'setvar capture.channel1.max_length': (1, 3000), // p. 650
  'setvar device.download_connection_timeout': (0, 65535), // p. 692
  'setvar ezpl.label_sensor': (0, 255), // p. 815
  'setvar ezpl.take_label': (0, 255), // p. 822
  'setvar ezpl.tear_off': (-120, 120), // p. 824
  'setvar media.present.eject': (0, 255), // p. 874
  'do media.present.eject': (0, 255), // p. 874
  'setvar media.present.length_addition': (0, 255), // p. 875
  'setvar media.present.cut_margin': (2, 9), // p. 878
  'setvar media.present.present_timeout': (0, 300), // p. 879
  'setvar media.speed': (2, 12), // p. 884
  'setvar netmanage.avalanche.terminal_id': (0, 402653183), // p. 916
  'setvar odometer.latch_open_count': (0, 4294967295), // p. 928
  'setvar odometer.media_marker_count': (0, 4294967295), // p. 929
  'setvar odometer.user_label_count': (0, 65000), // p. 942
  'setvar odometer.user_label_count1': (0, 4294967295), // p. 943
  'setvar odometer.user_label_count2': (0, 4294967295), // p. 943
  'setvar power.energy_star.timeout': (180, 65535), // p. 957
  'setvar usb.host.read_list_print_delay': (0, 65535), // p. 1044
  'setvar usb.mirror.error_retry': (0, 65535), // p. 1051
  'setvar usb.mirror.feedback.odometer': (0, 65535), // p. 1053
  'setvar usb.mirror.reset_delay': (0, 900), // p. 1059
  'setvar zpl.label_length': (1, 32000), // p. 1090
  'setvar zpl.left_position': (-9999, 9999), // p. 1093
  'setvar external_wired.ip.arp_interval': (0, 30), // p. 1133
  'setvar external_wired.ip.timeout.value': (1, 3600), // p. 1145
  'setvar internal_wired.ip.arp_interval': (0, 30), // p. 1186
  'setvar internal_wired.ip.timeout.value': (1, 3600), // p. 1214
  'setvar ip.arp_interval': (0, 30), // p. 1234
  'setvar ip.dhcp.request_timeout': (2, 30), // p. 1255
  'setvar ip.dhcp.requests_per_session': (1, 10), // p. 1256
  'setvar ip.dhcp.session_interval': (0, 60), // p. 1257
  'setvar ip.http.port': (0, 65535), // p. 1278
  'setvar ip.mirror.freq': (0, 65535), // p. 1293
  'setvar ip.mirror.freq_hours': (0, 100), // p. 1294
  'setvar ip.mirror.reset_delay': (0, 900), // p. 1301
  'setvar ip.pop3.poll': (0, 65535), // p. 1314
  'setvar ip.port': (1, 65535), // p. 1321
  'setvar weblink.ip.conn1.retry_interval': (1, 600), // p. 1358
  'setvar weblink.ip.conn2.retry_interval': (1, 600), // p. 1358
  'do weblink.ip.conn1.retry_interval': (1, 600), // p. 1358
  'do weblink.ip.conn2.retry_interval': (1, 600), // p. 1358
  'setvar weblink.ip.conn1.retry_interval_random_max': (0, 600), // p. 1362
  'setvar weblink.ip.conn2.retry_interval_random_max': (0, 600), // p. 1362
  'setvar weblink.logging.max_entries': (0, 10000), // p. 1367
  'do weblink.logging.max_entries': (0, 10000), // p. 1367
  'setvar wlan.ip.arp_interval': (0, 30), // p. 1422
  'setvar wlan.ip.dhcp.request_timeout': (2, 30), // p. 1438
  'setvar wlan.ip.dhcp.requests_per_session': (1, 10), // p. 1439
  'setvar wlan.ip.dhcp.session_interval': (0, 60), // p. 1440
  'setvar wlan.ip.port': (1, 65535), // p. 1447
  'setvar wlan.ip.timeout.value': (1, 3600), // p. 1452
  'setvar wlan.keep_alive.timeout': (5, 300), // p. 1468
  'setvar wlan.poor_signal_threshold': (0, 100), // p. 1483
  'setvar wlan.roam.interchannel_delay': (0, 30000), // p. 1487
  'setvar wlan.roam.max_chan_scan_time': (10, 500), // p. 1489
  'setvar wlan.roam.max_fail': (2, 75), // p. 1490
  'setvar wlan.roam.rssi': (60, 125), // p. 1493
};

void main() {
  final path = File('../docs/reviews/protocol-conformance/sgd-operations.json');
  final rows = (jsonDecode(path.readAsStringSync()) as List)
      .cast<List<dynamic>>();
  for (final protocol in [KoiCommandProtocol.zpl, KoiCommandProtocol.cpcl]) {
    final catalog = {
      for (final c in KoiNativeCommandCatalog.forZebraSgd(protocol)) c.id: c,
    };
    test(
      '${protocol.name} SGD manual operations have exact bytes and reply types',
      () {
        final ids = <String>{};
        final conflicts = <String>{};
        final missing = <String>[];
        for (final row in rows) {
          final [
            int page,
            String verb,
            String name,
            String status,
            List<dynamic> values,
          ] = row;
          final id = '$verb $name';
          expect(ids.add(id), isTrue, reason: 'Duplicate entry $id');
          if (status == 'conflict') {
            conflicts.add(id);
            expect(values, isEmpty);
            continue;
          }
          expect(status, anyOf('review', 'syntax'));
          expect(values, isNotEmpty, reason: 'No independent input for $id');
          final command = catalog[id];
          if (command == null) {
            missing.add('p.$page $id');
            continue;
          }
          for (final value in values.cast<String?>()) {
            final args = [
              if (value != null && !_literalEmpty.contains(page)) value,
            ];
            final request = command.encodeRequest(args);
            final suffix = value == null ? '' : ' "$value"';
            final why = '$protocol p.$page $id';
            expect(
              request.bytes,
              ascii.encode('! U1 $verb "$name"$suffix\r\n'),
              reason: why,
            );
            if (verb == 'getvar') {
              expect((request.reply! as KoiSgdReply).name, name, reason: why);
            } else {
              expect(
                request.reply,
                _responses.contains(id)
                    ? KoiNativeReplyFormat.responseWindow
                    : null,
                reason: why,
              );
            }
          }
        }
        expect(ids, hasLength(1490));
        expect(conflicts, _conflictingHeadings);
        expect(missing, isEmpty);
        expect(catalog.keys.toSet(), {
          ...ids.difference(conflicts),
          'setvar usb.mirror.path',
          'getvar rfid.antenna_sweep',
          for (final name in _extraReads) 'getvar $name',
          'getvar device.user_vars.*',
          'setvar device.user_vars.*',
          'setvar device.diagnostic_print',
          'do device.reset',
        });
      },
    );

    test('${protocol.name} historical names, branches and literal targets', () {
      for (final name in _extraReads) {
        final request = catalog['getvar $name']!.encodeRequest([]);
        expect(request.bytes, ascii.encode('! U1 getvar "$name"\r\n'));
        expect((request.reply! as KoiSgdReply).name, name);
      }
      final variable = catalog['getvar device.user_vars.*']!.encodeRequest([
        'Qty.One',
      ]);
      expect(
        variable.bytes,
        ascii.encode('! U1 getvar "device.user_vars.qty_one"\r\n'),
      );
      expect((variable.reply! as KoiSgdReply).name, 'device.user_vars.qty_one');
      void write(String id, List<String> values, String body) {
        final request = catalog[id]!.encodeRequest(values);
        expect(request.bytes, ascii.encode('! U1 $body\r\n'));
        expect(request.reply, isNull);
      }

      write('setvar device.user_vars.*', [
        'Qty.One',
        '5',
      ], 'setvar "device.user_vars.qty_one" "5"');
      write('setvar device.diagnostic_print', [
        'disabled',
      ], 'setvar "device.diagnostic_print" "disabled"');
      write('do device.reset', [], 'do "device.reset" ""');
      write('do device.unpause', [], 'do "device.unpause" "now"');
      write('do device.unpause', [''], 'do "device.unpause" ""');
      expect(
        () => catalog['do device.unpause']!.encode(['later']),
        throwsFormatException,
      );
      // ZE511/521 p.115, ZD421/621 p.235 and P1134473-11EN p.1058.
      write('setvar usb.mirror.path', [
        'zebra',
      ], 'setvar "usb.mirror.path" "zebra"');
      write('setvar usb.mirror.path', [
        'a' * 255,
      ], 'setvar "usb.mirror.path" "${'a' * 255}"');
      expect(
        () => catalog['setvar usb.mirror.path']!.encode(['a' * 256]),
        throwsFormatException,
      );
      // RFID P1062165-004 p.82 prints the historical antenna_sweep name.
      final legacy = catalog['getvar rfid.antenna_sweep']!.encodeRequest([]);
      expect(
        legacy.bytes,
        ascii.encode('! U1 getvar "rfid.antenna_sweep"\r\n'),
      );
      expect((legacy.reply! as KoiSgdReply).name, 'rfid.antenna_sweep');
      // Literal commands printed on pp. 791, 1058, 1486 and 1527, without
      // inferring that they implement the different target in the heading.
      write('setvar device.pause', [], 'setvar "device.pause" ""');
      write('do device.pause', [], 'do "device.pause" ""');
      write('setvar usb.mirror.appl_path', [
        'zebra',
      ], 'setvar "usb.mirror.appl_path" "zebra"');
      for (final name in ['wlan.country_code', 'rfid.adaptive_sweep']) {
        expect(
          catalog['getvar $name']!.encode([]),
          ascii.encode('! U1 getvar "$name"\r\n'),
        );
      }
    });

    test(
      '${protocol.name} SGD framing preserves validation and reply order',
      () {
        final page608 = KoiSgdFraming.batch.encode([
          (catalog['getvar ip.telnet.enable']!, []),
          (catalog['getvar ip.dhcp.enable']!, []),
          (catalog['getvar ip.dhcp.cid_prefix']!, []),
        ]);
        expect(
          page608.bytes,
          ascii.encode(
            '! U getvar "ip.telnet.enable" getvar "ip.dhcp.enable" '
            'getvar "ip.dhcp.cid_prefix" END \r\n',
          ),
        );
        final operations = <(KoiNativeCommand, List<String>)>[
          (catalog['setvar device.user_vars.*']!, ['Note', 'A END ! U1 B']),
          (catalog['getvar ip.dhcp.enable']!, []),
          (catalog['do file.dir']!, ['R:']),
          (catalog['do device.unpause']!, ['']),
        ];
        const body = [
          'setvar "device.user_vars.note" "A END ! U1 B"',
          'getvar "ip.dhcp.enable"',
          'do "file.dir" "R:"',
          'do "device.unpause" ""',
        ];
        for (final framing in KoiSgdFraming.values) {
          final request = framing.encode(operations);
          final wire = switch (framing) {
            KoiSgdFraming.crLf => body.map((s) => '! U1 $s\r\n').join(),
            KoiSgdFraming.space => body.map((s) => '! U1 $s ').join(),
            KoiSgdFraming.batch => '! U ${body.join(' ')} END \r\n',
          };
          expect(request.bytes, ascii.encode(wire));
          expect(request.replies, hasLength(4));
          expect(request.replies[0], isNull);
          expect((request.replies[1]! as KoiSgdReply).name, 'ip.dhcp.enable');
          expect(request.replies[2], KoiNativeReplyFormat.responseWindow);
          expect(request.replies[3], isNull);
          final other = protocol == KoiCommandProtocol.zpl
              ? KoiCommandProtocol.cpcl
              : KoiCommandProtocol.zpl;
          expect(() => framing.encode([]), throwsFormatException);
          expect(
            () => framing.encode([
              ...operations,
              (KoiNativeCommandCatalog.forProtocol(protocol).first, []),
            ]),
            throwsFormatException,
          );
          expect(
            () => framing.encode([
              ...operations,
              (KoiNativeCommandCatalog.forZebraSgd(other).first, []),
            ]),
            throwsFormatException,
          );
          expect(
            () => framing.encode([
              ...operations,
              (catalog['setvar device.user_vars.*']!, ['Note', 'a"\r\n']),
            ]),
            throwsFormatException,
          );
        }
      },
    );

    test('${protocol.name} validates newly mapped mutation boundaries', () {
      void check(String id, List<String> good, List<String> bad) {
        final command = catalog[id]!;
        final [verb, variable] = id.split(' ');
        for (final v in good) {
          expect(
            command.encode([v]),
            ascii.encode('! U1 $verb "$variable" "$v"\r\n'),
          );
        }
        for (final v in bad) {
          expect(
            () => command.encode([v]),
            throwsFormatException,
            reason: '$id accepts $v',
          );
        }
      }

      for (final entry in _ranges.entries) {
        final (low, high) = entry.value;
        check(entry.key, ['$low', '$high'], ['${low - 1}', '${high + 1}', 'a']);
      }
      for (final field in ['kdc', 'password', 'realm', 'username']) {
        final size = field == 'realm' ? 64 : 32;
        check(
          'setvar wlan.kerberos.$field',
          ['', 'A' * size],
          ['A' * (size + 1)],
        );
      }
      expect(
        catalog['setvar alerts.http.logging.clear']!.encode([]),
        ascii.encode('! U1 setvar "alerts.http.logging.clear" ""\r\n'),
      );
      for (final verb in ['do', 'setvar']) {
        check('$verb alerts.http.logging.clear', ['', 'clear'], ['bad"field']);
      }
      check(
        'setvar apl.enable',
        [
          'none',
          'apl-d',
          'apl-i',
          'apl-e',
          'apl-l',
          'apl-m',
          'apl-mi',
          'apl-o',
          'apl-t',
          'pdf',
        ],
        ['unknown'],
      );
      check(
        'setvar apl.settings',
        [
          'scale-to-fit',
          'scale=1x100',
          'orient=N',
          'orient=I',
          'no-varlen',
          'zpl-attach',
        ],
        ['scale', 'orient', 'scale=0x1', 'scale=1x101'],
      );
      check(
        'setvar cradle.comm.baud',
        [
          '1200',
          '2400',
          '4800',
          '9600',
          '19200',
          '38400',
          '57600',
          '230400',
          '460800',
          '921600',
        ],
        ['1'],
      );
      check('setvar zpl.label_orientation', ['180', '270'], ['360']);
      check('setvar ip.address_mode', ['all'], ['unknown']);
      check('setvar wlan.allowed_band', ['5'], ['unknown']);
      check('setvar wlan.tx_rate', ['2', '5.5', '11'], ['127']);
      check(
        'do alerts.tracked_settings.zbi_notified',
        ['', 'media.speed,print.tone'],
        ['x,,y', 'a,b c'],
      );
      check(
        'setvar interface.network.active.arp_interval',
        ['0', '30'],
        ['31', '-1'],
      );
      check('setvar wlan.band_preference', ['2.4', '5', 'none'], ['6', 'off']);
      check('setvar wlan.8021x.peap.peap_username', ['a' * 32], ['a' * 33]);
      check('setvar usb.host.template_list', ['fill', 'up', 'down'], ['store']);
      for (final i in [1, 2]) {
        const root = 'mqtts://broker.example/';
        check(
          'setvar mqtt.conn$i.server_address',
          [
            'mqtts://broker.example',
            'mqtts://192.0.2.1:1',
            'mqtts://[2001:db8::1]:65535/path',
            root + 'x' * (2048 - root.length),
          ],
          [
            'mqtts://',
            'mqtts://:8883',
            'mqtt://broker.example',
            'mqtts://bad_host',
            'mqtts://1.2.3.400',
            'mqtts://a:0',
            'mqtts://a:000/path',
            r'mqtts://a\test',
            'mqtts://a:65536',
            'mqtts://a:',
            'mqtts://a:b',
            'mqtts://a b',
            'mqtts://user@host',
            'mqtts://a/path?x',
            'mqtts://a/#fragment',
            root + 'x' * (2049 - root.length),
          ],
        );
      }
    });
  }
}
