import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_command/src/encoding/koi_wire_integer.dart';
import 'package:test/test.dart';

const _asciiControls = {
  'ACK': 0x06,
  'BEL': 0x07,
  'BS': 0x08,
  'CAN': 0x18,
  'CR': 0x0d,
  'DC4': 0x14,
  'DLE': 0x10,
  'ENQ': 0x05,
  'EOT': 0x04,
  'ESC': 0x1b,
  'FF': 0x0c,
  'FS': 0x1c,
  'GS': 0x1d,
  'HT': 0x09,
  'LF': 0x0a,
  'NAK': 0x15,
  'SP': 0x20,
};

final _epsonFormSuffix = RegExp(r' <| \((?:fn=|in )');
final _epsonFunction = RegExp(r'fn=(\d+)');
final _cpclFormSuffix = RegExp(
  r' <| \((?:Line Print|Utilities Command|File Session Command)\)',
);
final _cpclQrVariant = RegExp(r' QR (?:BYTES|MANUAL)$');

// These forms select the CPCL single-line utilities session.
const _cpclUtilities = {
  'GETVAR',
  'getvar',
  'SETVAR',
  'setvar',
  'DO',
  'do',
  'LMARGIN',
  'LP-LF-EQUALS-CRLF',
  'LP-ORIENT',
  'SETLF',
  'SETLP',
  'SETLP-BUFFER',
  'SETLP-TIMEOUT',
  'RX',
  'RY',
  'RXY',
  'FEED',
  'CAPTURE',
  'CHECKSUM',
  'CHAR-COUNT',
  'CC',
  'GET-DATE',
  'GET-TIME',
  'DIR',
  'DISPLAY',
  'DISPLAY TEXT',
  'DISPLAY T',
  'DUMP',
  'TIMEOUT',
  'SET-DATE',
  'SET-TIME',
  'SET-VERSION',
  'DELAYED-ACTIONS',
  'DELETE',
  'DEL',
  'TYPE',
  'FILE',
};

// The Link-OS manual explicitly omits the quoted parameter for these actions.
const _sgdParameterlessActions = {
  'do bluetooth.clear_bonding_cache',
  'do device.print_2key',
  'do mqtt.logging.clear',
  'do usb.mirror.fetch',
  'setvar ezpl.take_label_calibration',
  'setvar mqtt.restore_defaults',
  'setvar rfid.tag.read.execute',
  'setvar rfid.tag.test.execute',
};

List<String> _examples(KoiNativeCommand form) =>
    form.arguments.map((argument) => argument.example).toList();

void main() {
  test('unsigned frame lengths encode exact limits and reject truncation', () {
    for (final (width, maximum) in [(2, 0xffff), (4, 0xffffffff)]) {
      expect(koiUnsignedLittleEndian(0, width), List.filled(width, 0));
      expect(koiUnsignedLittleEndian(maximum, width), List.filled(width, 0xff));
      expect(
        () => koiUnsignedLittleEndian(maximum + 1, width),
        throwsFormatException,
      );
      expect(() => koiUnsignedLittleEndian(-1, width), throwsFormatException);
    }
    expect(koiUnsignedLittleEndian(0x12345678, 4), [0x78, 0x56, 0x34, 0x12]);
  });

  group('Manufacturer wire structure', () {
    test('Epson mnemonics, little-endian lengths and function codes', () {
      final forms = KoiNativeCommandCatalog.forProtocol(
        KoiCommandProtocol.escPos,
      );
      for (final form in forms) {
        final values = _examples(form);
        final bytes = form.encode(values);
        final mnemonic = form.id.split(_epsonFormSuffix).first;
        if (mnemonic == 'TEXT') {
          expect(form.encode(['Receipt 42']), ascii.encode('Receipt 42'));
          continue;
        }
        final header = [
          for (final token in mnemonic.split(' '))
            _asciiControls[token] ?? ascii.encode(token).single,
        ];
        expect(bytes.take(header.length), header, reason: form.id);
        final lengthWidth = switch (mnemonic) {
          'GS 8 L' => 4,
          _ when header.length == 3 && header[1] == 0x28 => 2,
          _ => 0,
        };
        final payloadStart = header.length + lengthWidth;
        if (lengthWidth != 0) {
          final bodyLength = bytes.length - payloadStart;
          expect(bytes.sublist(header.length, payloadStart), [
            for (var i = 0; i < lengthWidth; i++) (bodyLength >> (i * 8)) & 255,
          ], reason: form.id);
        }
        final match = _epsonFunction.firstMatch(form.id);
        if (match == null) continue;
        final fn = int.parse(match[1]!);
        final functionBytes = switch (mnemonic) {
          'GS ( k' => [0x30 + fn ~/ 100, fn % 100],
          'GS ( C' => [0, fn],
          'GS ( L' || 'GS 8 L' || 'GS D' => [0x30, fn],
          _ => [fn],
        };
        expect(
          bytes.skip(payloadStart).take(functionBytes.length),
          functionBytes,
          reason: form.id,
        );
      }
    });

    test('ZPL catalog mnemonics use standard field and control markers', () {
      final forms = KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.zpl);
      for (final form in forms) {
        final mnemonic = form.id.length == 2
            ? form.id
            : form.id.substring(0, 3);
        final header = switch (form.id) {
          '^HV <binary>' => '^FH_^HV',
          _ when const {'^FD', '^FV', '^SN'}.contains(mnemonic) =>
            '^FH_$mnemonic',
          _ => mnemonic,
        };
        expect(
          form.encode(_examples(form)).take(header.length),
          ascii.encode(header),
          reason: form.id,
        );
      }
    });

    test(
      'ZPL cache settings support shortened manual examples and delimiters',
      () {
        final cache = KoiNativeCommandCatalog.forProtocol(
          KoiCommandProtocol.zpl,
        ).singleWhere((form) => form.id == '^CO');
        for (final (parameters, expected) in [
          (['Y', '40', ''], '^COY,40'),
          (['Y', '78', ''], '^COY,78'),
          (['Y', '', '1'], '^COY,,1'),
          (['N', '', ''], '^CON'),
          (['', '', ''], '^CO'),
        ]) {
          expect(cache.encode(parameters), ascii.encode(expected));
        }
        expect(
          cache.encodeWithZplSyntax(
            ['Y', '', '1'],
            KoiZplSyntax(formatPrefix: 0x2f, delimiter: 0x3b),
          ).bytes,
          ascii.encode('/COY;;1'),
        );
        expect(() => cache.encode(['Y', '0', '']), throwsFormatException);
        expect(() => cache.encode(['Y', '10000', '']), throwsFormatException);
      },
    );

    test('TSC immediate commands, data headers and line endings', () {
      final forms = KoiNativeCommandCatalog.forProtocol(
        KoiCommandProtocol.tspl,
      );
      for (final form in forms) {
        final id = form.id;
        final wire = latin1.decode(form.encode(_examples(form)));
        if (id.startsWith('<ESC>')) {
          expect(wire, '\x1b${id.substring(5).trimLeft()}', reason: id);
        } else if (id.startsWith('~!')) {
          expect(wire, id, reason: id);
        } else if (id.startsWith('DOWNLOAD DATA')) {
          final device = id.split(' ').skip(2).singleOrNull;
          final name = device == null ? '' : '$device,';
          expect(wire, 'DOWNLOAD $name"SAMPLE.BMP",4,AB\x00\xff', reason: id);
        } else if (id == '!B' || id == '!J' || id == '!N') {
          expect(
            wire,
            const {
              '!B': '!B003\x80\xff\x00',
              '!J': '!J0100',
              '!N': '!N001',
            }[id],
          );
        } else {
          expect(wire, endsWith('\r\n'), reason: id);
          if (id.startsWith('BARCODE ') || id.startsWith('RSS ')) {
            final [mnemonic, symbol] = id.split(' ');
            expect(wire, startsWith('$mnemonic '), reason: id);
            final expected = symbol == '<bytes>' ? '128' : symbol;
            expect(wire.split(',')[2], '"$expected"', reason: id);
          }
        }
      }
    });

    test('CPCL mnemonics, session introducers and line endings', () {
      final forms = KoiNativeCommandCatalog.forProtocol(
        KoiCommandProtocol.cpcl,
      );
      for (final form in forms) {
        final id = form.id;
        final wire = latin1.decode(form.encode(_examples(form)));
        if (id == 'LINE PRINT TEXT') {
          expect(form.encode(['Receipt 42']), ascii.encode('Receipt 42\r\n'));
          continue;
        }
        if (id.startsWith('<ESC>')) {
          final mnemonic = '\x1b${id.substring(5)}';
          expect(wire, startsWith(mnemonic), reason: id);
          if (id != '<ESC>g' && id != '<ESC>}W1') {
            expect(wire, mnemonic, reason: id);
          }
          continue;
        }
        if (id.startsWith('<') && id.endsWith('>')) {
          expect(wire.codeUnits, [
            _asciiControls[id.substring(1, id.length - 1)],
          ], reason: id);
          continue;
        }
        final mnemonic = switch (id) {
          'MULTILINE FG' || 'ML FG' => id.split(' ').first,
          _ =>
            id
                .split(_cpclFormSuffix)
                .first
                .replaceFirst(' type ', ' ')
                .replaceFirst(_cpclQrVariant, ' QR'),
        };
        final utility = switch (id) {
          _ when id.endsWith(' <session>') => false,
          'FORM (Utilities Command)' ||
          'REVERSE (Utilities Command)' ||
          'X (Line Print)' ||
          'Y (Line Print)' ||
          'XY (Line Print)' => true,
          _ => _cpclUtilities.contains(mnemonic),
        };
        final header = utility ? '! U1 $mnemonic' : mnemonic;
        expect(wire, startsWith(header), reason: id);
        if (header == 'SET' ||
            header == '! U1 SET' ||
            header == '! U1' ||
            header.startsWith('! CISDF')) {
          continue;
        }
        expect(wire, endsWith('\r\n'), reason: id);
      }
    });

    for (final protocol in KoiCommandProtocol.values) {
      test(
        '${protocol.name} rejects numeric values outside the catalog ranges',
        () {
          final forms = [
            ...KoiNativeCommandCatalog.forProtocol(protocol),
            if (protocol == KoiCommandProtocol.cpcl ||
                protocol == KoiCommandProtocol.zpl)
              ...KoiNativeCommandCatalog.forZebraSgd(protocol),
          ];
          for (final form in forms) {
            final defaults = _examples(form);
            for (final (index, argument) in form.arguments.indexed) {
              final minimum = argument.minimum;
              final maximum = argument.maximum;
              if (minimum == null || maximum == null) continue;
              for (final invalid in [minimum - 1, maximum + 1]) {
                final values = [...defaults]..[index] = '$invalid';
                expect(
                  () => form.encode(values),
                  throwsFormatException,
                  reason: '${form.id}: ${argument.label} = $invalid',
                );
              }
            }
          }
        },
      );
    }

    for (final protocol in [KoiCommandProtocol.cpcl, KoiCommandProtocol.zpl]) {
      test(
        '${protocol.name} SGD defaults and alternatives match the wire grammar',
        () {
          for (final form in KoiNativeCommandCatalog.forZebraSgd(protocol)) {
            final defaults = _examples(form);
            _expectSgdWire(form, defaults);
            for (final (index, argument) in form.arguments.indexed) {
              for (final choice in argument.choices) {
                final values = [...defaults]..[index] = choice;
                if (form.id.startsWith('setvar device.user_vars.') &&
                    choice.endsWith('CHOICES')) {
                  values[2] = '5,6';
                }
                _expectSgdWire(form, values);
              }
            }
          }
        },
      );
    }
  });
}

void _expectSgdWire(KoiNativeCommand form, List<String> values) {
  final [verb, name] = form.id.split(' ');
  final target = name.endsWith('.*')
      ? name.substring(0, name.length - 1) + values.first
      : name;
  final value = switch (form.id) {
    'do device.unpause' => 'now',
    'setvar device.user_vars.create' ||
    'setvar device.user_vars.set_range' => values.join(':'),
    _ => values.lastOrNull ?? '',
  };
  final hasParameter =
      verb != 'getvar' && !_sgdParameterlessActions.contains(form.id);
  final parameter = hasParameter ? ' "$value"' : '';
  expect(
    form.encode(values),
    ascii.encode('! U1 $verb "$target"$parameter\r\n'),
    reason: '${form.id} [${values.join(', ')}]',
  );
}
