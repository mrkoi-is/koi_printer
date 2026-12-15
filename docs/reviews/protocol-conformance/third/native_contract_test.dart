import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

void verify(KoiNativeProgram program, List<int> wire, {bool reply = false}) {
  for (final p in [
    program,
    KoiNativeProgram.fromJson(jsonDecode(jsonEncode(program))),
  ]) {
    expect(p.bytes, wire);
    expect(p.steps.single.request.reply != null, reply);
    expect(p.steps.single.values, program.steps.single.values);
  }
}

void main() {
  const cp = KoiCommandProtocol.cpcl;
  KoiNativeProgram single(
    KoiCommandProtocol p,
    String id,
    List<String> values, {
    KoiSgdFraming? frame,
  }) => KoiNativeProgram(
    protocol: p,
    instructions: [(id, values)],
    framing: frame,
  );

  test('ZPL pp. 349,351 zero padded sensor and clock minima', () {
    verify(
      single(KoiCommandProtocol.zpl, '^SS', [
        '000',
        '000',
        '000',
        '0001',
        '000',
        '000',
        '000',
        '000',
        '000',
      ]),
      ascii.encode('^SS000,000,000,0001,000,000,000,000,000'),
    );
    verify(
      single(KoiCommandProtocol.zpl, '^ST', [
        '01',
        '01',
        '1998',
        '00',
        '00',
        '00',
        'M',
      ]),
      ascii.encode('^ST01,01,1998,00,00,00,M'),
    );
  });
  test('TSPL pp. 65,81 fixed width class, country and ECI', () {
    verify(
      single(KoiCommandProtocol.tspl, 'MAXICODE <postal>', [
        '12',
        '19',
        '3',
        '000',
        '000',
        'X2Q4X9',
        'TEST',
      ]),
      ascii.encode('MAXICODE 12,19,3,000,000,"X2Q4X9","TEST"\r\n'),
    );
    verify(
      single(KoiCommandProtocol.tspl, 'TLC39', [
        '12',
        '19',
        '0',
        '40',
        '2',
        '4',
        '2',
        '4',
        '000000',
        'XY987',
      ]),
      ascii.encode('TLC39 12,19,0,40,2,4,2,4,"000000,XY987"\r\n'),
    );
  });
  test('Epson row 172 both axes must increase', () {
    KoiNativeProgram rect(int x, int y, int u, int v) => single(
      KoiCommandProtocol.escPos,
      'GS ( Q <fn=49>',
      ['$x', '$y', '$u', '$v', '1', '3'],
    );
    for (final (x, y, u, v) in [
      (4799, 0, 4799, 1),
      (0, 4799, 1, 4799),
      (0, 0, 0, 1),
      (0, 0, 1, 0),
    ]) {
      expect(() => rect(x, y, u, v), throwsFormatException);
    }
    verify(rect(0, 0, 1, 1), [
      29,
      40,
      81,
      14,
      0,
      49,
      0,
      0,
      0,
      0,
      1,
      0,
      1,
      0,
      1,
      3,
      48,
      48,
      1,
    ]);
  });
  test('CPCL pp. 44–50 Aztec examples override the QR terminator', () {
    verify(
      single(cp, 'B AZTEC', [
        '42',
        '19',
        '5',
        '25',
        '0',
        '1',
        '2',
        'X7',
        'SKU8',
      ]),
      ascii.encode(
        'B AZTEC 42 19 XD 5 EC 25 F 0 ME 1 M 2 ID X7\r\nSKU8\r\nENDAZTEC\r\n',
      ),
    );
  });
  test('CPCL pp. 232–233 zero is impossible in every unit', () {
    for (final id in ['SETFF', '! U1 SETFF']) {
      for (final offset in ['0', '0.0000']) {
        expect(
          () => single(cp, id, ['130', offset]),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'command',
              startsWith('$id ·'),
            ),
          ),
        );
      }
      for (final offset in ['5', '50']) {
        verify(
          single(cp, id, ['130', offset]),
          ascii.encode('$id 130 $offset\r\n'),
        );
      }
    }
  });
  test('TSPL p. 269 retain sign and index across both EZ extensions', () {
    for (var i = 51; i <= 60; i++) {
      for (final step in ['-999999999', '0', '999999999']) {
        verify(
          single(KoiCommandProtocol.tspl, 'SET COUNTER', ['$i', step]),
          ascii.encode('SET COUNTER @$i $step\r\n'),
        );
      }
      for (final step in ['-1000000000', '1000000000']) {
        expect(
          () => single(KoiCommandProtocol.tspl, 'SET COUNTER', ['$i', step]),
          throwsFormatException,
        );
      }
    }
  });
  test('ESC/POS row 95 NV image width and little endian size', () {
    for (final w in [255, 256, 1023, 1024]) {
      KoiNativeProgram make() => single(
        KoiCommandProtocol.escPos,
        'FS q <image>',
        ['$w', '1', '0080FF1B1C1D0A00' * w],
      );
      if (w == 1024) {
        expect(make, throwsFormatException);
      } else {
        verify(make(), [
          28,
          113,
          1,
          w % 256,
          w ~/ 256,
          1,
          0,
          for (var i = 0; i < w; i++) ...[0, 128, 255, 27, 28, 29, 10, 0],
        ]);
      }
    }
  });
  test('ZPL p. 263 console controls response independently of echo', () {
    for (final console in ['N', 'Y']) {
      for (final echo in ['N', 'Y']) {
        final program = KoiNativeProgram(
          protocol: KoiCommandProtocol.zpl,
          zpl: KoiZplSyntax(formatPrefix: 35, controlPrefix: 33, delimiter: 59),
          instructions: [
            ('^JI', ['R:DEMO.BAS', console, echo, '64']),
          ],
        );
        verify(
          program,
          ascii.encode('#JIR:DEMO.BAS;$console;$echo;64'),
          reply: console == 'Y',
        );
      }
    }
  });
  test('Legacy CPCL generic access does not assert a model capability', () {
    verify(
      single(cp, 'getvar', ['wlan.international_mode']),
      ascii.encode('! U1 getvar "wlan.international_mode"\r\n'),
      reply: true,
    );
  });
  for (final p in [cp, KoiCommandProtocol.zpl]) {
    for (final f in KoiSgdFraming.values) {
      test('$p $f Link-OS 6.3 p. 67 and SGD p. 756 reset button', () {
        for (final value in [null, 'on', 'off']) {
          final op = value == null ? 'getvar' : 'setvar';
          final body = value == null
              ? 'getvar "device.reset_button_enable"'
              : 'setvar "device.reset_button_enable" "$value"';
          final bytes = ascii.encode(switch (f) {
            KoiSgdFraming.batch => '! U $body END \r\n',
            KoiSgdFraming.space => '! U1 $body ',
            KoiSgdFraming.crLf => '! U1 $body\r\n',
          });
          verify(
            single(p, '$op device.reset_button_enable', [?value], frame: f),
            bytes,
            reply: value == null,
          );
        }
      });
      test(
        '$p $f preserve documented action, never substitute ambiguous verbs',
        () {
          const read = 'getvar "wlan.region_code"';
          final query = single(p, 'getvar wlan.region_code', [], frame: f);
          verify(
            query,
            ascii.encode(switch (f) {
              KoiSgdFraming.batch => '! U $read END \r\n',
              KoiSgdFraming.space => '! U1 $read ',
              KoiSgdFraming.crLf => '! U1 $read\r\n',
            }),
            reply: true,
          );
          expect(
            (query.steps.single.request.reply! as KoiSgdReply).name,
            'wlan.region_code',
          );
          const body = 'do "device.unpause" "now"';
          verify(
            single(p, 'do device.unpause', ['now'], frame: f),
            ascii.encode(switch (f) {
              KoiSgdFraming.batch => '! U $body END \r\n',
              KoiSgdFraming.space => '! U1 $body ',
              KoiSgdFraming.crLf => '! U1 $body\r\n',
            }),
          );
          for (final (id, args) in [
            ('getvar wlan.region_code', ['extra']),
            ('setvar device.unpause', ['now']),
          ]) {
            expect(
              () => single(p, id, args, frame: f),
              throwsA(
                isA<FormatException>().having(
                  (e) => e.message,
                  'command',
                  contains(id),
                ),
              ),
            );
          }
        },
      );
    }
  }
}
