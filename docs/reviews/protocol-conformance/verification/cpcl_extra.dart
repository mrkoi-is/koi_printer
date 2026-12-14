// CPCL for Link-OS, 1073699-001. Pages 22–23 define the difference
// between a utility-session body and a complete single-line ! U1 request.
// All expected bodies below are specified independently of catalog defaults.
// No connection is opened. Destructive actions are never sent to a printer.
import 'dart:convert';
import 'dart:io';

import 'package:koi_printer_command/koi_printer_command.dart';

typedef _Case = (int, String, List<String>, String);

Iterable<_Case> _cases() sync* {
  // Each mnemonic here is itself a complete line in the stated session.
  // Standalone closing markers are tested as fragments, not full jobs.
  for (final (page, token) in const [
    (22, '! U'), (22, '! UTILITIES'),
    (47, 'ENDAZTEC'), (96, 'ENDCONCAT'),
    (85, 'BARCODE-TEXT OFF'), (85, 'BT OFF'),
    (209, 'AUTOCAL'), (212, 'BAR-SENSE'), (216, 'GAP-SENSE'),
    (241, 'NAME'), (241, 'VERSION'), (274, 'MAX-LABEL-HEIGHT'),
    (277, 'RE-RUN'), (288, 'VCHECKSUM'),
    (210, '! U1 AUTO-PACE'), (212, '! U1 BAR-SENSE'),
    (216, '! U1 GAP-SENSE'), (241, '! U1 VERSION'),
    (274, '! U1 MAX-LABEL-HEIGHT'),
    // Page 288 calls this label-only but prints this exact utility example.
    (288, '! U1 VCHECKSUM'),
  ]) {
    final form = token.endsWith('AUTO-PACE') ? '$token <default>' : token;
    yield (page, form, const [], '$token\r\n');
  }
  for (final (page, id, body) in const [
    (210, 'AUTO-PACE <default>', 'AUTO-PACE'),
    (215, 'FORM (Utilities Command)', '! U1 FORM'),
    (262, 'DISPLAY', '! U1 DISPLAY LCD-DBG INFO'),
    (264, 'DUMP <session>', 'DUMP'),
    (321, 'END (File Session Command)', 'END'),
    (324, 'PRINT (File Session Command)', 'PRINT'),
  ]) {
    yield (page, id, const [], '$body\r\n');
  }
  // Device controls have no CR/LF suffix.
  for (final (page, id, wire) in const [
    (183, '<LF>', '\x0a'),
    (184, '<CR>', '\x0d'),
    (237, '<FF>', '\x0c'),
    (242, '<ESC>h', '\x1bh'),
    (243, '<ESC>i', '\x1bi'),
    (244, '<ESC>v', '\x1bv'),
    (291, '<BEL>', '\x07'),
    (292, '<BS>', '\x08'),
    (293, '<ESC>}R1', '\x1b}R1'),
    (294, '<ESC>I', '\x1bI'),
    (294, '<ESC>JRU', '\x1bJRU'),
    (295, '<ESC>N', '\x1bN'),
    (295, '<ESC>p', '\x1bp'),
    (296, '<ESC>V', '\x1bV'),
  ]) {
    yield (page, id, const [], wire);
  }
  // Page 22. A standalone prefix is an incomplete utility request.
  yield (22, '! U1', const [], '! U1 ');
  for (final prefix in ['', '! U1 ']) {
    // Pages 278–280. SET terminates on the final quote. A CR/LF inside
    // the quoted data belongs to the macro and must survive encoding.
    yield (
      280,
      '${prefix}SET',
      ['DEFTEXT', 'TEXT 7 0 0'],
      '${prefix}SET "DEFTEXT"="TEXT 7 0 0"',
    );
    yield (
      279,
      '${prefix}SET <bytes>',
      ['41 0D 0A 42', '43'],
      '${prefix}SET "A\r\nB"="C"',
    );
    // Pages 299–301. Use the documented option order and explicit modes.
    yield (
      299,
      '${prefix}MCR',
      [
        '80',
        '1',
        '0',
        '0',
        'QUERY',
        'SINGLE',
        '',
        '',
        'TN',
        '',
        '',
        '',
        '',
        '',
      ],
      '${prefix}MCR 80 T1 QUERY SINGLE TN\r\n',
    );
    // Page 221 permits either mnemonic in label and utility sessions.
    for (final token in ['OOP', 'ON-OUT-OF-PAPER']) {
      final verb = '$prefix$token';
      yield (221, verb, ['WAIT', '3'], '$verb WAIT 3\r\n');
      yield (221, '$verb PURGE-LP', ['OFF'], '$verb PURGE-LP OFF\r\n');
      yield (221, '$verb RUN', ['E:OUT.BAT', '0'], '$verb RUN E:OUT.BAT 0\r\n');
    }
    // Pages 225–226 require an additional numeric field for GAP and BAR.
    for (final token in ['PAPER-JAM', 'PJ', 'ON-INDEX-MARK-ERROR']) {
      final verb = '$prefix$token';
      yield (225, verb, ['NONE'], '$verb NONE\r\n');
      yield (225, '$verb <sensor>', ['BAR', '0'], '$verb BAR 0\r\n');
      yield (
        225,
        '$verb <alert>',
        ['INDEX', 'ALERT', 'Jam seen'],
        '$verb INDEX ALERT "Jam seen"\r\n',
      );
      yield (
        225,
        '$verb <sensor alert>',
        ['GAP', '0', 'ALERT', 'Jam'],
        '$verb GAP 0 ALERT "Jam"\r\n',
      );
    }
    for (final token in ['ON-LOW-BATTERY', 'OLB']) {
      final verb = '$prefix$token';
      yield (277, '$verb NONE', const [], '$verb NONE\r\n');
      yield (
        276,
        verb,
        ['1', 'Low power', '0', '0'],
        '$verb ALERT "Low power"\r\n',
      );
    }
    for (final token in ['FONT-GROUP', 'FG']) {
      final verb = '$prefix$token';
      yield (107, verb, ['1', '0 3\n0 6'], '$verb 1 0 3 0 6\r\n');
    }
    for (final token in ['BAT-INDICATOR', 'BI']) {
      final verb = '$prefix$token';
      yield (87, verb, ['30', '250', 'S', 'P'], '$verb 30 250 S P\r\n');
    }
  }
  for (final (page, name, values, body) in <_Case>[
    (92, 'CENTER', ['400'], 'CENTER 400'),
    (110, 'IMAGE', ['XOR'], 'IMAGE XOR'),
    (138, 'PERSIST', ['ON'], 'PERSIST ON'),
    (154, 'SETSP', ['20'], 'SETSP 20'),
    (205, 'COUNTRY', ['KOREA'], 'COUNTRY KOREA'),
    (205, 'CHAR-SET', ['KOREA'], 'CHAR-SET KOREA'),
    (210, 'AUTO-PACE', ['0'], 'AUTO-PACE 0'),
    (212, 'BAR-SENSE <threshold>', ['70'], 'BAR-SENSE 70'),
    (213, 'CONTRAST', ['2'], 'CONTRAST 2'),
    (216, 'GAP-SENSE <threshold>', ['50'], 'GAP-SENSE 50'),
    (219, 'MULTI', ['3'], 'MULTI 3'),
    (227, 'POSTFEED', ['50'], 'POSTFEED 50'),
    (228, 'PREFEED', ['50'], 'PREFEED 50'),
    (229, 'PRESENT-AT', ['24', '2'], 'PRESENT-AT 24 2'),
    (229, 'PA', ['24', '2'], 'PA 24 2'),
    (232, 'SETFF', ['1050', '10'], 'SETFF 1050 10'),
    (233, 'SET-TOF', ['50'], 'SET-TOF 50'),
    (234, 'SPEED', ['5'], 'SPEED 5'),
    (235, 'TONE', ['50'], 'TONE 50'),
    (236, 'TURN', ['180'], 'TURN 180'),
    (257, 'BEEP', ['8'], 'BEEP 8'),
    (270, 'GETVAR', ['comm'], 'GETVAR "comm"'),
    (272, 'LT', ['CR-X-LF'], 'LT CR-X-LF'),
    (275, 'ON-FEED', ['FEED'], 'ON-FEED FEED'),
    (285, 'SETVAR', ['comm.baud', '115200'], 'SETVAR "comm.baud" "115200"'),
    (285, 'DO', ['device.reset', ''], 'DO "device.reset" ""'),
  ]) {
    yield (page, '! U1 $name', values, '! U1 $body\r\n');
  }
}

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  final forms = KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.cpcl);
  final ids = <String>{};
  stdout.writeln('protocol\tlocator\tform\texpectedHex\tobservedHex');
  for (final (page, id, values, literal) in _cases()) {
    if (!ids.add(id)) throw StateError('Duplicate form $id');
    final expected = _hex(ascii.encode(literal));
    String actual;
    try {
      actual = _hex(forms.singleWhere((c) => c.id == id).encode(values));
    } on Object catch (error) {
      actual = 'ERROR-${error.runtimeType}';
      stderr.writeln('$page $id $error');
    }
    stdout.writeln('cpcl\t$page\t$id\t$expected\t$actual');
    if (actual != expected) exitCode = 1;
  }
}
