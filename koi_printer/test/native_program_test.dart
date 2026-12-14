import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

Map<String, Object?> _program(
  String protocol,
  List<Object?> commands, {
  String? framing,
  List<Object>? syntax,
}) => {
  'version': 1,
  'protocol': protocol,
  'sgd': framing,
  'syntax': ?syntax,
  'commands': commands,
};

void main() {
  final examples = [
    (
      _program('escPos', [
        [
          'ESC a',
          ['49'],
        ],
        [
          'ESC d',
          ['7'],
        ],
      ]),
      [0x1b, 0x61, 0x31, 0x1b, 0x64, 7],
    ),
    (
      _program('tspl', [
        [
          'SIZE',
          ['mm', '90', '36.5'],
        ],
        ['CLS', <String>[]],
      ]),
      ascii.encode('SIZE 90 mm,36.5 mm\r\nCLS\r\n'),
    ),
    (
      _program(
        'cpcl',
        [
          [
            '! U1 LT',
            ['CR-LF'],
          ],
          [
            '<ESC>}W1',
            ['37'],
          ],
          [
            '! U1 BEEP',
            ['17'],
          ],
        ],
        syntax: [35, 'lf'],
      ),
      ascii.encode('# U1 LT CR-LF\n\x1b}W1%% U1 BEEP 17\r\n'),
    ),
    (
      _program(
        'zpl',
        [
          ['^XA', <String>[]],
          [
            '^FO',
            ['12.5', '20'],
          ],
          [
            '^CD',
            ['7c'],
          ],
          [
            '^FO',
            ['25', '4.5'],
          ],
          ['^XZ', <String>[]],
        ],
        syntax: [35, 33, 59, 'millimeters'],
      ),
      ascii.encode('#XA#FO12.5;20#CD|#FO25|4.5#XZ'),
    ),
  ];

  for (final (document, wire) in examples) {
    final protocol = document['protocol'];
    test('reopens editable commands for $protocol', () {
      final program = KoiNativeProgram.fromJson(document);
      final reopened = KoiNativeProgram.fromJson(
        jsonDecode(jsonEncode(program)),
      );
      for (final actual in [program, reopened]) {
        expect(actual.toJson(), document);
        expect(actual.bytes, wire);
        expect(actual.framing, isNull);
        expect(actual.protocol.name, protocol);
        expect([
          for (final step in actual.steps) [step.command.id, step.values],
        ], document['commands']);
        expect(actual.steps.expand((e) => e.request.bytes), wire);
        if (actual.protocol == KoiCommandProtocol.cpcl) {
          expect(actual.cpcl.startKey, 35);
          expect(actual.cpcl.lineMode, KoiCpclLineMode.lf);
          expect(
            actual.steps.first.request.cpclSyntax.lineMode,
            KoiCpclLineMode.crLf,
          );
          expect(actual.steps.last.request.cpclSyntax.startKey, 37);
        }
        if (actual.protocol == KoiCommandProtocol.zpl) {
          expect(actual.zpl.measurementUnit, KoiZplMeasurementUnit.millimeters);
          expect(actual.zpl.delimiter, 59);
          expect(actual.steps.last.request.zplSyntax.delimiter, 124);
          expect(actual.steps[2].values, ['7c']);
        }
      }
    });
  }

  for (final protocol in [KoiCommandProtocol.cpcl, KoiCommandProtocol.zpl]) {
    const first = 'setvar "comm.baud" "38400"';
    const second = 'getvar "comm.baud"';
    for (final (framing, wire) in [
      (KoiSgdFraming.crLf, '! U1 $first\r\n! U1 $second\r\n'),
      (KoiSgdFraming.space, '! U1 $first ! U1 $second '),
      (KoiSgdFraming.batch, '! U $first $second END \r\n'),
    ]) {
      test('round trips $protocol SGD $framing', () {
        final program = KoiNativeProgram(
          protocol: protocol,
          framing: framing,
          instructions: const [
            ('setvar comm.baud', ['38400']),
            ('getvar comm.baud', <String>[]),
          ],
        );
        final expected = _program(protocol.name, [
          [
            'setvar comm.baud',
            ['38400'],
          ],
          ['getvar comm.baud', <String>[]],
        ], framing: framing.name);
        final reopened = KoiNativeProgram.fromJson(
          jsonDecode(jsonEncode(program)),
        );
        for (final actual in [program, reopened]) {
          expect(actual.toJson(), expected);
          expect(actual.framing, framing);
          expect(actual.bytes, ascii.encode(wire));
          expect(actual.steps.first.request.reply, isNull);
          expect(actual.steps.last.request.reply, isNotNull);
          expect(() => actual.bytes[0] = 0, throwsUnsupportedError);
        }
      });
    }
  }

  test('snapshots the source and protects values, steps and payloads', () {
    final values = ['17'];
    final commands = [('ESC d', values)];
    final program = KoiNativeProgram(
      protocol: KoiCommandProtocol.escPos,
      instructions: commands,
    );
    values[0] = '0';
    commands.clear();
    final document = program.toJson();
    (document['commands']! as List<Object?>).clear();
    expect(program.steps.single.values, ['17']);
    expect(program.steps.clear, throwsUnsupportedError);
    expect(() => program.steps.single.values[0] = '0', throwsUnsupportedError);
    expect(
      () => program.steps.single.request.bytes[0] = 0,
      throwsUnsupportedError,
    );
    expect(() => program.bytes[0] = 0, throwsUnsupportedError);
    expect(program.bytes, [27, 100, 17]);
    expect(KoiNativeProgram.fromJson(program.toJson()).bytes, [27, 100, 17]);
  });

  test('rejects malformed documents and unexpected fields before reuse', () {
    final valid = examples.first.$1;
    for (final invalid in <Object?>[
      null,
      1,
      'JSON',
      <Object?>[],
      <String, dynamic>{},
      for (final version in [null, 0, 1.0, 2, '1'])
        {...valid, 'version': version},
      for (final field in ['version', 'sgd', 'commands', 'protocol'])
        {...valid}..remove(field),
      {...valid, 'syntax': null},
      {
        ...valid,
        'bytes': [27, 64],
      },
      {...valid, 'extra': null},
      {...valid, 'protocol': 'other'},
      {...valid, 'sgd': 'other'},
      for (final commands in <Object?>[
        null,
        <Object?>[],
        'ESC d',
        [false],
        [
          [
            'ESC d',
            ['1'],
            0,
          ],
        ],
        [
          [
            'ESC d',
            [1],
          ],
        ],
        [
          [
            'ESC d',
            ['256'],
          ],
        ],
        [
          ['ESC d', <String>[]],
        ],
        [
          [
            'ESC d',
            ['4'],
          ],
          [
            'ESC d',
            ['-1'],
          ],
        ],
        [
          ['CLS', <String>[]],
        ],
      ])
        {...valid, 'commands': commands},
      for (final syntax in <Object?>[
        null,
        [0],
        [256, 'lf'],
        [33, 'wrong'],
      ])
        {...examples[2].$1, 'syntax': syntax},
      for (final syntax in <Object?>[
        [94, 126, 44],
        [94, 94, 44, 'dots'],
        [94, 126, 44, 'px'],
      ])
        {...examples.last.$1, 'syntax': syntax},
    ]) {
      expect(
        () => KoiNativeProgram.fromJson(invalid),
        throwsFormatException,
        reason: '$invalid',
      );
    }
  });

  test(
    'rejects foreign catalogs, disabled sessions and mixed ~JK sequences',
    () {
      const query = ['getvar comm.baud', <String>[]];
      const cancel = ['~JK', <String>[]];
      const format = ['^XA', <String>[]];
      Map<String, Object?> zpl(List<Object?> rows) =>
          _program('zpl', rows, syntax: [94, 126, 44, 'dots']);
      expect(
        KoiNativeProgram.fromJson(zpl([cancel])).bytes,
        ascii.encode('~JK'),
      );
      for (final invalid in [
        zpl([format, cancel]),
        zpl([cancel, format]),
        zpl([cancel, cancel]),
        zpl([query]),
        _program('cpcl', [query], syntax: [33, 'crLf']),
        _program(
          'cpcl',
          [
            ['! U', <String>[]],
          ],
          syntax: [0, 'crLf'],
        ),
        _program('zpl', [format], framing: 'batch'),
        _program('cpcl', [
          ['PRINT', <String>[]],
        ], framing: 'crLf'),
        _program('tspl', [query], framing: 'batch'),
        _program('escPos', [query], framing: 'space'),
        _program(
          'zpl',
          [query],
          framing: 'space',
          syntax: [94, 126, 44, 'dots'],
        ),
      ]) {
        expect(
          () => KoiNativeProgram.fromJson(invalid),
          throwsFormatException,
          reason: '$invalid',
        );
      }
    },
  );

  test('rejects foreign initial syntax instead of losing it during export', () {
    final customZ = KoiZplSyntax(formatPrefix: 35);
    final customC = KoiCpclSyntax(startKey: 35);
    expect(
      () => KoiNativeProgram(
        protocol: KoiCommandProtocol.cpcl,
        zpl: customZ,
        instructions: const [('PRINT', <String>[])],
      ),
      throwsFormatException,
    );
    expect(
      () => KoiNativeProgram(
        protocol: KoiCommandProtocol.zpl,
        cpcl: customC,
        instructions: const [('^XA', <String>[])],
      ),
      throwsFormatException,
    );
    expect(
      () => KoiNativeProgram(
        protocol: KoiCommandProtocol.cpcl,
        framing: KoiSgdFraming.space,
        cpcl: customC,
        instructions: const [('getvar comm.baud', <String>[])],
      ),
      throwsFormatException,
    );
    expect(
      () => KoiNativeProgram(
        protocol: KoiCommandProtocol.zpl,
        framing: KoiSgdFraming.batch,
        zpl: customZ,
        instructions: const [('getvar comm.baud', <String>[])],
      ),
      throwsFormatException,
    );
  });

  test('editing expands shorthand without replacing persisted input', () {
    for (final (protocol, framing, id, args, editable) in [
      (
        KoiCommandProtocol.zpl,
        null,
        '^GB',
        ['120', '50'],
        ['120', '50', '', '', ''],
      ),
      (KoiCommandProtocol.zpl, null, '^CD', ['7c'], ['7c']),
      (
        KoiCommandProtocol.zpl,
        KoiSgdFraming.batch,
        'do device.unpause',
        <String>[],
        ['now'],
      ),
      (
        KoiCommandProtocol.cpcl,
        KoiSgdFraming.crLf,
        'do device.unpause',
        [''],
        [''],
      ),
      (
        KoiCommandProtocol.cpcl,
        KoiSgdFraming.space,
        'setvar device.user_vars.create',
        ['items:INTEGER:2-20:8'],
        ['items', 'INTEGER', '2-20', '8'],
      ),
    ]) {
      final program = KoiNativeProgram(
        protocol: protocol,
        framing: framing,
        instructions: [(id, args)],
      );
      final step = program.steps.single;
      final fields = step.command.editableValues(step.values);
      expect(fields, editable, reason: id);
      expect(fields.clear, throwsUnsupportedError);
      expect(step.values, args);
      expect(step.command.encode(fields), step.request.bytes);
      expect(
        KoiNativeProgram.fromJson(program.toJson()).steps.single.values,
        args,
      );
    }
  });
}
