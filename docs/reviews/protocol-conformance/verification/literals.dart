// Offline second pass. The expected literals are transcribed from command
// headings and syntax lines, with the specific context recorded on each row.
// No bytes are sent to a device. Reply contracts are verified separately.
import 'dart:convert';
import 'dart:io';

import 'package:koi_printer_command/koi_printer_command.dart';

typedef _Sample = (int, String, String);

Iterable<_Sample> _zpl() sync* {
  for (final (page, id) in const [
    (177, '~DN'),
    (203, '^FR'),
    (204, '^FS'),
    (218, '~HB'),
    (219, '~HD'),
    (222, '^HH'),
    (224, '~HI'),
    (225, '~HM'),
    (238, '~HU'),
    (251, '~JA'),
    (253, '~JB'),
    (254, '~JC'),
    (255, '~JD'),
    (256, '~JE'),
    (258, '~JG'),
    (265, '~JI'),
    (268, '~JL'),
    (270, '~JN'),
    (271, '~JO'),
    (272, '~JP'),
    (273, '~JQ'),
    (274, '~JR'),
    (280, '~JX'),
    (282, '~KB'),
    (306, '~JK'),
    (325, '~PR'),
    (359, '~WC'),
    (370, '^XA'),
    (371, '^XB'),
    (375, '^XZ'),
    (387, '~NR'),
    (391, '~NT'),
    (397, '~WL'),
    (401, '~WR'),
  ]) {
    yield (page, id, id);
  }
}

Iterable<_Sample> _tspl() sync* {
  for (final (page, id) in const [
    (26, 'CLS'),
    (29, 'FORMFEED'),
    (30, 'HOME'),
    (34, 'CUT'),
    (39, 'EOJ'),
    (45, 'INITIALPRINTER'),
    (152, 'EOP'),
    (153, 'FILES'),
    (156, 'MOVE'),
    (163, 'END'),
    (245, 'BEEP'),
    (367, 'WLAN DHCP'),
    (370, 'NET DHCP'),
    (382, 'RFID COUNTRESET'),
    (392, 'RFIDDETECT'),
    (398, 'NFC FEATURE'),
    (399, 'NFC STATUS'),
    (401, 'NFC READ'),
  ]) {
    yield (page, id, '$id\r\n');
  }
}

Iterable<_Sample> _cpcl() sync* {
  for (final (page, id) in const [
    (44, 'ENDQR'),
    (51, 'ENDDATAMATRIX'),
    (69, 'ENDMAXICODE'),
    (73, 'ENDPDF'),
    (78, 'ENDQR'),
    (104, 'END'),
    (104, 'PRINT'),
    (112, 'IN-CENTIMETERS'),
    (112, 'IN-INCHES'),
    (112, 'IN-DOTS'),
    (112, 'IN-MILLIMETERS'),
    (125, 'ENDML'),
    (125, 'ENDMULTILINE'),
    (215, 'FORM'),
    (217, 'JOURNAL'),
    (218, 'LABEL'),
    (220, 'NO-PACE'),
    (224, 'PACE'),
    (255, 'ABORT'),
    (303, 'MCR-CAN'),
    (304, 'MCR-QUERY'),
    (217, '! U1 JOURNAL'),
    (218, '! U1 LABEL'),
    (220, '! U1 NO-PACE'),
    (224, '! U1 PACE'),
    (209, '! U1 AUTOCAL'),
    (241, '! U1 NAME'),
    (303, '! U1 MCR-CAN'),
    (304, '! U1 MCR-QUERY'),
  ]) {
    yield (page, id, '$id\r\n');
  }
  for (final (page, id) in const [
    (259, 'CHECKSUM'),
    (260, 'CHAR-COUNT'),
    (260, 'CC'),
    (264, 'DUMP'),
    (267, 'GET-DATE'),
    (268, 'GET-TIME'),
    (320, 'DIR'),
  ]) {
    yield (page, id, '! U1 $id\r\n');
  }
}

const _epson = [
  (1, 'HT', '\x09'),
  (2, 'LF', '\x0a'),
  (3, 'FF (in Page mode)', '\x0c'),
  (4, 'FF (in Standard mode)', '\x0c'),
  (5, 'CR', '\x0d'),
  (13, 'CAN', '\x18'),
  (14, 'ESC FF', '\x1b\x0c'),
  (28, 'ESC 2', '\x1b2'),
  (30, 'ESC <', '\x1b<'),
  (33, 'ESC @', '\x1b@'),
  (39, 'ESC L', '\x1bL'),
  (42, 'ESC S', '\x1bS'),
  (54, 'ESC i', '\x1bi'),
  (55, 'ESC m', '\x1bm'),
];

String _hex(List<int> bytes) =>
    bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

void main() {
  stdout.writeln('protocol\tlocator\tform\texpectedHex\tobservedHex');
  for (final (protocol, samples) in [
    (KoiCommandProtocol.escPos, _epson),
    (KoiCommandProtocol.tspl, _tspl()),
    (KoiCommandProtocol.cpcl, _cpcl()),
    (KoiCommandProtocol.zpl, _zpl()),
  ]) {
    final forms = KoiNativeCommandCatalog.forProtocol(protocol);
    for (final (page, id, literal) in samples) {
      final want = _hex(ascii.encode(literal));
      final command = forms.singleWhere((form) => form.id == id);
      final actual = _hex(command.encode(const []));
      stdout.writeln('${protocol.name}\t$page\t$id\t$want\t$actual');
      if (actual != want) exitCode = 1;
    }
  }
}
