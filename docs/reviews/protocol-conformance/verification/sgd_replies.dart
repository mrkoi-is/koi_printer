// Offline verification against Zebra P1134473-11EN Rev A, pp. 1095–1099.
// Run from the repository root and compare stdout to sgd_replies.tsv.
// Each status expectation is paused/error2/error1/warning2/warning1 in
// decimal. The table below pairs printed hexadecimal nibbles with independently
// assigned bit values. No SDK masks, fixtures or encoders produce the inputs.
import 'dart:convert';
import 'dart:io';

import 'package:koi_printer_command/koi_printer_command.dart';

typedef _Bit = (int, String, String, int);

// Table 25. KR403-only bits are exercised as data, not hardware assertions.
const _errors = <_Bit>[
  (1097, 'thermistor-open', '00000200', 512),
  (1097, 'firmware-config', '00000100', 256),
  (1097, 'head-detection', '00000080', 128),
  (1097, 'bad-head-element', '00000040', 64),
  (1098, 'motor-hot', '00000020', 32),
  (1098, 'head-hot', '00000010', 16),
  (1098, 'cutter', '00000008', 8),
  (1098, 'head-open', '00000004', 4),
  (1098, 'ribbon-out', '00000002', 2),
  (1098, 'media-out', '00000001', 1),
  (1098, 'clear-path', '00008000', 32768),
  (1098, 'paper-feed', '00004000', 16384),
  (1098, 'presenter', '00002000', 8192),
  (1098, 'retract-jam', '00001000', 4096),
  (1098, 'mark-missing', '00080000', 524288),
  (1098, 'mark-calibration', '00040000', 262144),
  (1098, 'retract-timeout', '00020000', 131072),
  (1098, 'paused-bit', '00010000', 65536),
];

// Table 26.
const _warnings = <_Bit>[
  (1098, 'paper-near-end', '00000008', 8),
  (1098, 'replace-head', '00000004', 4),
  (1098, 'clean-head', '00000002', 2),
  (1099, 'calibrate-media', '00000001', 1),
  (1099, 'sensor-1', '00000010', 16),
  (1099, 'sensor-2', '00000020', 32),
  (1099, 'sensor-3', '00000040', 64),
  (1099, 'sensor-4', '00000080', 128),
  (1099, 'sensor-5', '00000100', 256),
  (1099, 'sensor-6', '00000200', 512),
  (1099, 'sensor-7', '00000400', 1024),
  (1099, 'sensor-8', '00000800', 2048),
];

final _ids = <String>{};
final _inputs = <String>{};

void _check(
  String scope,
  int page,
  String name,
  List<int> bytes,
  String expected,
  String Function() observe,
) {
  final id = '$scope\t$page\t$name';
  if (!_ids.add(id)) throw StateError('duplicate case $id');
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  if (!_inputs.add('$scope/$hex')) throw StateError('duplicate input $id');
  String actual;
  try {
    actual = observe();
  } on Object catch (error) {
    actual = 'threw-${error.runtimeType}';
  }
  final pass = actual == expected;
  stdout.writeln('$id\t$hex\t$expected\t$actual\t${pass ? "PASS" : "FAIL"}');
  if (!pass) exitCode = 1;
}

void _status(
  int page,
  String name,
  String frame, [
  String expected = 'reject',
]) {
  final bytes = latin1.encode(frame);
  _check('parseSgd', page, name, bytes, expected, () {
    final result = KoiZplStatusQuery.parseSgd(bytes);
    if (result == null) return 'reject';
    return '${result.paused ? 1 : 0}/${result.errors.$1}/${result.errors.$2}/'
        '${result.warnings.$1}/${result.warnings.$2}';
  });
}

// Page 1097 documents a single quoted CSV and one quoted string per field.
void _both(int page, String name, String fields, String expected) {
  _status(page, '$name-csv', '"$fields"', expected);
  _status(page, '$name-fields', '"${fields.replaceAll(',', '","')}"', expected);
}

void _decode() {
  const ready = '0,0,00000000,00000000,0,00000000,00000000';
  const paused = '1,1,00000000,00000004,0,00000000,00000000';
  _both(1097, 'ready', ready, '0/0/0/0/0');
  _both(1097, 'example', paused, '1/0/4/0/0');
  _both(
    1097,
    'pause-only',
    '1,0,00000000,00000000,0,00000000,00000000',
    '1/0/0/0/0',
  );
  for (final (page, name, mask, amount) in _errors) {
    final pause = name == 'paused-bit' ? 1 : 0;
    _both(
      page,
      name,
      '$pause,1,00000000,$mask,0,00000000,00000000',
      '$pause/0/$amount/0/0',
    );
  }
  for (final (page, name, mask, amount) in _warnings) {
    _both(
      page,
      name,
      '0,0,00000000,00000000,1,00000000,$mask',
      '0/0/0/0/$amount',
    );
  }
  _both(
    1098,
    'head-media-clean',
    '0,1,00000000,00000005,1,00000000,00000002',
    '0/0/5/0/2',
  );
  _both(
    1098,
    'multiple-nibbles',
    '1,1,00000000,0001A00C,1,00000000,0000000F',
    '1/0/106508/0/15',
  );
  // Synthetic group-2 values exercise field order and unsigned 32-bit
  // preservation only. The guide assigns no device meanings to those bits.
  _both(
    1097,
    'synthetic-upper',
    '0,1,80000000,00000001,1,FFFFFFFF,00000002',
    '0/2147483648/1/4294967295/2',
  );

  // A full status is required even when a prefix ends at a closing quote.
  final prefixes = <String>{};
  for (final (mode, frame) in [
    ('csv', '"$paused"'),
    ('fields', '"${paused.replaceAll(',', '","')}"'),
  ]) {
    for (var n = 0; n < frame.length; n++) {
      final prefix = frame.substring(0, n);
      if (prefixes.add(prefix)) _status(1097, 'truncated-$mode-$n', prefix);
    }
  }
  _status(1095, 'system-error-only', '"0,0,00000000,00000000"');
  _status(1097, 'unquoted', ready);
  _status(1097, 'foreign-terminator', '"$ready"\r\n');
  _status(1097, 'competing-status', '"$ready""$paused"');
  _status(1097, 'unknown-value', '"?"');
  _status(
    1097,
    'mixed-quotes',
    '"0","0,00000000,00000000,0,00000000,00000000"',
  );
  _status(1097, 'extra-field', '"$ready,0"');
  for (final (index, label, bad) in const [
    (0, 'pause', '2'),
    (1, 'error-flag', '2'),
    (4, 'warning-flag', '-1'),
    (1, 'empty-error-flag', ''),
    (4, 'empty-warning-flag', ''),
    (1, 'spurious-error', '1'),
    (4, 'spurious-warning', '1'),
    (2, 'missing-error-flag-high', '00000001'),
    (3, 'missing-error-flag-low', '00000004'),
    (5, 'missing-warning-flag-high', '00000001'),
    (6, 'missing-warning-flag-low', '00000002'),
  ]) {
    final fields = ready.split(',')..[index] = bad;
    _both(1097, 'invalid-$label', fields.join(','), 'reject');
  }
  for (final index in [2, 3, 5, 6]) {
    for (final (label, value) in const [
      ('short', '0000001'),
      ('long', '000000001'),
      ('nonhex', '0000000G'),
      ('nonascii', '0000000\xff'),
      ('embedded-nul', '0000000\x00'),
    ]) {
      final fields = ready.split(',')
        ..[index < 4 ? 1 : 4] = '1'
        ..[index] = value;
      _both(1097, 'invalid-group-$index-$label', fields.join(','), 'reject');
    }
  }
}

// The two SDK entry points select a reply type. This checks the declaration
// only and does not count a file window or host status as a decoded payload.
void _contracts(KoiCommandProtocol protocol) {
  final entries = KoiNativeCommandCatalog.forZebraSgd(protocol);
  for (final (page, verb, variable, args, expected)
      in <(int, String, String, List<String>, String)>[
        (714, 'getvar', 'device.host_status', [], 'read/device.host_status'),
        (
          782,
          'getvar',
          'device.super_host_status',
          [],
          'read/device.super_host_status',
        ),
        (831, 'getvar', 'file.dir', [], 'read/file.dir'),
        (831, 'setvar', 'file.dir', ['R:'], 'window'),
        (831, 'do', 'file.dir', ['R:'], 'window'),
        (833, 'setvar', 'file.type', ['R:TEST.ZPL'], 'window'),
        (833, 'do', 'file.type', ['R:TEST.ZPL'], 'window'),
        (839, 'do', 'head.element_test', [], 'none'),
        (839, 'getvar', 'head.element_test', [], 'read/head.element_test'),
        (1095, 'getvar', 'zpl.system_error', [], 'read/zpl.system_error'),
        (1097, 'getvar', 'zpl.system_status', [], 'read/zpl.system_status'),
        (1563, 'getvar', 'rfid.log.entries', [], 'read/rfid.log.entries'),
      ]) {
    final id = '$verb $variable';
    final arg = args.isNotEmpty
        ? ' "${args.single}"'
        : verb == 'do'
        ? ' ""'
        : '';
    final query = ascii.encode('! U1 $verb "$variable"$arg\r\n');
    _check('contract-${protocol.name}', page, id, query, expected, () {
      final request = entries
          .singleWhere((c) => c.id == id)
          .encodeRequest(args);
      if (latin1.decode(request.bytes) != latin1.decode(query))
        return 'wrong-query';
      return switch (request.reply) {
        null => 'none',
        KoiSgdReply(:final name) => 'read/$name',
        KoiNativeReplyFormat.responseWindow => 'window',
        _ => 'other',
      };
    });
  }
}

void main() {
  stdout.writeln('scope\tpage\tcase\tinputHex\texpected\tobserved\tverdict');
  _decode();
  _contracts(KoiCommandProtocol.zpl);
  _contracts(KoiCommandProtocol.cpcl);
}
