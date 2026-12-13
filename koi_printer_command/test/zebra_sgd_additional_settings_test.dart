import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

void main() {
  final forms = {
    for (final form in KoiNativeCommandCatalog.forZebraSgd(
      KoiCommandProtocol.zpl,
    ))
      form.id: form,
  };

  void expectSetter(String name, String value, List<String> invalid) {
    final form = forms['setvar $name']!;
    expect(
      form.encode([value]),
      ascii.encode('! U1 setvar "$name" "$value"\r\n'),
    );
    for (final bad in invalid) {
      expect(
        () => form.encode([bad]),
        throwsFormatException,
        reason: '$name: $bad',
      );
    }
  }

  test(
    'Zebra documented legacy mode, restore and SMTP values are configurable',
    () {
      expectSetter('device.epl_legacy_mode', 'print_orientation', ['unknown']);
      expectSetter('device.epl_legacy_mode', 'print orientation', []);
      expectSetter(
        'device.restore_defaults',
        'device.download_interactive_mode',
        ['device.unknown'],
      );
      expectSetter('ip.smtp.domain', 'ZBRPrintServer.com', [
        'bad_name.test',
        'a..example',
        'abcdefghijklmnopqrstuvwxyz',
      ]);
      expect(
        forms['getvar wep.key_format']!.encode([]),
        ascii.encode('! U1 getvar "wep.key_format"\r\n'),
      );
    },
  );

  test(
    'network lists validate IP family, prefixes, counts and range order',
    () {
      expectSetter(
        'internal_wired.ip.dns.domain',
        'example.test lab.example.test',
        [
          'bad_name.test',
          'a.example b.example c.example d.example e.example f.example',
        ],
      );
      expectSetter('internal_wired.ip.dns.domain', 'example.test.', []);
      expectSetter('wlan.ip.dns.servers', '192.0.2.53 2001:db8::53', [
        '192.0.2.999',
        '2001:::53',
        '192.0.2.1 192.0.2.2 192.0.2.3 192.0.2.4',
      ]);
      expectSetter(
        'internal_wired.ipv6.static.addresses',
        'fd04:1796::e0b/64,2001:db8::53/128',
        [
          'fd04:1796::e0b/129',
          '192.0.2.53/24',
          '2001:db8::53/64,',
        ],
      );
      expectSetter('internal_wired.ipv6.static.addresses', '2001:db8::53', []);
      expectSetter('wlan.ipv6.static.gateways', 'fe80::1', [
        'fe80::1/64',
        'fe80::1,fe80::2',
      ]);
      expectSetter(
        'ip.firewall.whitelist_in',
        '192.0.2.1-192.0.2.128, 192.0.2.200',
        [
          '192.0.2.128-192.0.2.1',
          '192.0.2.1-2001:db8::53',
          '192.0.2.300',
          '192.0.2.1-192.0.2.2-192.0.2.3',
        ],
      );
      expectSetter(
        'ip.firewall.authentication.add',
        'printer.example  sample',
        [
          'https://printer.example value',
          'printer.example too many arguments',
        ],
      );
      expectSetter('ip.mirror.appl_path', r'program\current', ['folder"file']);
    },
  );

  test('SGD validates the values inside network and device settings', () {
    expectSetter('alerts.http.proxy', 'http://proxy.example:8080', [
      'http://proxy example:8080',
    ]);
    expectSetter('device.command_override.add', '^FO', [
      'device.command_override.clear',
    ]);
    expectSetter('rfid.position.program', 'up', ['F${'9' * 29}', 'X10']);
    final alerts = forms['do alerts.add']!;
    for (final fields in [
      'PAPER OUT,TCP,Y,N,192.0.2.10,9100,X',
      'PAPER OUT,TCP,Y,N,${'a' * 256},9100',
    ]) {
      expect(() => alerts.encode([fields]), throwsFormatException);
    }
  });

  test(
    'user variable operations use the documented grammar and normalize names',
    () {
      expectSetter('device.user_vars.create', 'userVar1:INTEGER:-10--1:-2', [
        'userVar1:INTEGER:-10--1:0',
        'userVar1:INTEGER:1-10',
        'userVar1:CHOICES:red,blue:green',
        'userVar1:DOUBLE:-1e2-1e2:Infinity',
        'userVar1:INTEGER:-2147483649-5:1',
        'userVar1:STRING:2-4:a',
      ]);
      expectSetter('device.user_vars.set_range', 'userVar1:INTEGER:1-10', [
        'userVar1:INTEGER:10-1',
        'userVar1:STRING:-1-5',
        'userVar1:UNKNOWN:0-10',
      ]);
      expectSetter('device.user_vars.set_range', 'userVar1:CHOICES:', []);
      expect(
        forms['setvar device.user_vars.*']!.encode(['John.Doe', 'blue']),
        ascii.encode('! U1 setvar "device.user_vars.john_doe" "blue"\r\n'),
      );
      expect(
        () =>
            forms['getvar device.user_vars.*']!.encode(['name\r\nunexpected']),
        throwsFormatException,
      );
    },
  );

  test('device formats cover WLAN, coordinates, POSIX time and RFID', () {
    expectSetter('wlan.encryption_key1', 'A1B2C3D4F5', ['short', 'Z1B2C3D4F5']);
    expectSetter('wlan.user_channel_list', '1,6,11,36', ['1,12', 'all,6']);
    expectSetter('wlan.wpa.psk', 'f' * 64, ['f' * 63, 'z' * 64]);
    expectSetter('device.position.latitude', '-12.345678', [
      '90.000001',
      '0.1234567',
    ]);
    expectSetter('rtc.timezone', 'EST5EDT4,M3.2.0/02:00:00,M11.1.0/02:00:00', [
      'America/New_York',
      'EST5EDT4,M13.2.0,M11.1.0',
      'EST5EDT4,M3.2.0',
    ]);
    expectSetter('device.syslog.configuration', 'crit,local;debug,192.0.2.60', [
      'fatal,local',
      'crit,printer.example',
      'crit,192.0.2.400',
    ]);
    expectSetter('device.syslog.configuration', 'emerg,local;crit,local;', [
      'emerg,local;;',
    ]);
    expectSetter('rfid.position.program', 'B30', ['B31', 'F1000', 'F-1']);
    expectSetter('rfid.reader_1.power.write', 'up', ['31', '-1']);
    expectSetter('rfid.profile_save', 'RFIDCAL1.RPF', ['RFIDCAL12.RPF']);
  });

  test('Zebra user variables accept structured and legacy packed values', () {
    for (final protocol in [KoiCommandProtocol.cpcl, KoiCommandProtocol.zpl]) {
      final catalog = KoiNativeCommandCatalog.forZebraSgd(protocol);
      for (final (id, args) in const [
        ('create', ['price', 'DOUBLE', '-1e2-1e2', '2.5']),
        ('create', ['offset', 'UPDOWNDOUBLE', '', '']),
        ('create', ['notice', 'STRING', '', '']),
        ('create', ['menu', 'UPDOWNCHOICES', 'red,blue', 'blue']),
        ('set_range', ['menu', 'CHOICES', '']),
      ]) {
        final name = 'device.user_vars.$id';
        final form = catalog.singleWhere((form) => form.id == 'setvar $name');
        final packed = args.join(':');
        final expected = ascii.encode('! U1 setvar "$name" "$packed"\r\n');
        expect(form.encode(args), expected);
        expect(form.encode([packed]), expected);
      }
      final create = catalog.singleWhere(
        (form) => form.id == 'setvar device.user_vars.create',
      );
      for (final args in const [
        ['price', 'DOUBLE', '-2e308-2e308', '1'],
        ['price', 'DOUBLE', '-1e2-1e2', '101'],
        ['sample:injection', 'INTEGER', '0-10', '1'],
        ['menu', 'CHOICES', 'red,blue', ''],
      ]) {
        expect(() => create.encode(args), throwsFormatException);
      }
    }
  });

  test('public syntax takes precedence over contradictory manual examples', () {
    expect(
      forms['do device.unpause']!.encode([]),
      ascii.encode('! U1 do "device.unpause" "now"\r\n'),
    );
    expect(
      forms['getvar rfid.tag.test.result_line1']!.encode([]),
      ascii.encode('! U1 getvar "rfid.tag.test.result_line1"\r\n'),
    );
    expectSetter('mqtt.conn2.retry_intreval_random_max', '600', ['0', '601']);
    expectSetter('weblink.ip.conn2.retry_interval_random_max', '0', [
      '-1',
      '601',
    ]);
  });

  test('CPCL SGD supports both letter cases and documented quoted data', () {
    final cpcl = {
      for (final form in KoiNativeCommandCatalog.forProtocol(
        KoiCommandProtocol.cpcl,
      ))
        form.id: form,
    };
    for (final verb in ['GETVAR', 'getvar']) {
      expect(
        cpcl[verb]!.encode(['allcv']),
        ascii.encode('! U1 $verb "allcv"\r\n'),
      );
      expect(cpcl[verb]!.expectsReply, isTrue);
      expect(
        cpcl['$verb <session>']!.encode(['comm']),
        ascii.encode('$verb "comm"\r\n'),
      );
    }
    for (final verb in ['SETVAR', 'setvar', 'DO', 'do']) {
      expect(
        cpcl[verb]!.encode(['device.location', 'Desk "A"\r\nFloor 1']),
        ascii.encode(
          '! U1 $verb "device.location" "Desk \\"A\\"\r\nFloor 1"\r\n',
        ),
      );
      expect(
        cpcl['$verb <session>']!.encode(['device.location', '']),
        ascii.encode('$verb "device.location" ""\r\n'),
      );
      expect(
        () => cpcl[verb]!.encode(['device.location', 'nul\x00']),
        throwsFormatException,
      );
    }
    final prefix = cpcl['! U1']!;
    expect(prefix.encode([]), ascii.encode('! U1 '));
    expect(
      prefix.encodeWithCpclSyntax([], KoiCpclSyntax(startKey: 35)).bytes,
      ascii.encode('# U1 '),
    );
  });
}
