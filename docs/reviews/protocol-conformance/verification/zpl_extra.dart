// Zebra P1134473-11EN Rev A. Expected frames are fixed before SDK lookup.
// No commands leave this process. Tests cover the selected wire fields only,
// not authentication, RFID hardware, graphic validity or persistent changes.
import 'dart:convert';
import 'dart:io';

import 'package:koi_printer_command/koi_printer_command.dart';

typedef _Case = (int, String, List<String>, String);

const _examples = <_Case>[
  // Character remapping, prompts, positioning and field hex.
  (155, '^CI <remap>', ['0', '65,66,67,68'], '^CI0,65,66,67,68'),
  (158, '^CI <remap>', ['13', '21,36'], '^CI13,21,36'),
  (157, '^CI <remap>', ['13', '0,255,255,0'], '^CI13,0,255,255,0'),
  (200, '^FN <prompt>', ['9', 'PART ID'], '^FN9"PART ID"'),
  (201, '^FO <align>', ['24', '60', '1'], '^FO24,60,1'),
  (201, '^FO <align>', ['', '60', '2'], '^FO,60,2'),
  (205, '^FT <align>', ['40', '80', '0'], '^FT40,80,0'),
  (205, '^FT <align>', ['', '', '1'], '^FT,,1'),
  (205, '^FT <inline>', [], '^FT'),
  (193, '^FD <hex>', ['00 5E 7E FF'], '^FH_^FD_00_5E_7E_FF'),
  (87, '^FD <Code 93>', ['41 42 43'], '^FH_^FDABC'),
  (
    239,
    '^HV <binary>',
    ['0', '8', '45 50 43 5B', '5D 0D 0A', 'L'],
    '^FH_^HV0,8,_45_50_43_5B,_5D_0D_0A,L',
  ),
  (243, '^HZ <object>', ['R:LOGO.GRF', 'N'], '^HZO,R:LOGO.GRF,N'),
  (
    243,
    '^HZ <object>',
    ['E:LONGFILENAME.ZPL', 'Y'],
    '^HZO,E:LONGFILENAME.ZPL,Y',
  ),
  (277, '^JT <range>', ['10', 'Y', '20', '300'], '^JT0010,Y,20,300'),
  (287, '^KP <level>', ['5678', '2'], '^KP5678,2'),
  (307, '^MN <mark>', ['0'], '^MNM,0'),
  (307, '^MN <mark>', ['-5'], '^MNM,-5'),
  (312, '^MU <dpi>', ['D', '150', '300'], '^MUD,150,300'),
  (312, '^MU <dpi>', ['D', '200', '600'], '^MUD,200,600'),
  (313, '^MU <dpi>', ['d', '600', '600'], '^MUd,600,600'),
  (333, '~SD <decimal>', ['8.3'], '~SD8.3'),
  // Synthetic byte bodies isolate framing, length and row count.
  (215, '^GF <binary>', ['2', '00 5E 7E FF'], '^GFB,4,4,2,\x00^~\xff'),
  (
    215,
    '^GF <compressed>',
    ['2', '16', '01 02 03'],
    '^GFC,3,16,2,\x01\x02\x03',
  ),
  (
    182,
    '~DY <raster>',
    ['R:LOGO.GRF', '2', 'HEX', 'AA5500FF'],
    '~DYR:LOGO.GRF,A,G,4,2,AA5500FF',
  ),
  (
    183,
    '~DY <binary font>',
    ['E:FONT.TTF', 'T', '00 01 00 00'],
    '~DYE:FONT.TTF,B,T,4,,\x00\x01\x00\x00',
  ),
  (
    182,
    '~DY <ar>',
    ['R:LOGO.GRF', '2', '16', '010203'],
    '~DYR:LOGO.GRF,C,G,16,2,\x01\x02\x03',
  ),
  // Documented legacy layouts only. Link-OS 6.0+ ignores WEP (p. 404).
  (394, '^WE', [], '^WEOFF'),
  (
    394,
    '^WE 40',
    ['1', 'O', 'H', '0001020304', '', '', ''],
    '^WE40,1,O,H,0001020304',
  ),
  (
    395,
    '^WE 128',
    ['4', '', 'H', '', '', '', '98765432109876543210987654'],
    '^WE128,4,,H,,,,98765432109876543210987654',
  ),
  (396, '^WL', [], '^WLOFF'),
  (396, '^WL ON', ['demo', 'sample'], '^WLON,demo,sample'),
  (408, '^WX', [], '^WX01'),
  (
    408,
    '^WX 02',
    ['1', 'O', 'H', 'A1B2C3D4F5', '', '', ''],
    '^WX02,1,O,H,A1B2C3D4F5,,,',
  ),
  (
    408,
    '^WX 03',
    ['1', 'O', 'H', '000102030405060708090A0B0C', '', '', ''],
    '^WX03,1,O,H,000102030405060708090A0B0C,,,',
  ),
  (408, '^WX 04', ['sample'], '^WX04,sample'),
  (409, '^WX 05', ['demo', 'sample'], '^WX05,demo,sample'),
  (409, '^WX 06', ['demo', 'sample', 'test'], '^WX06,demo,sample,test'),
  (409, '^WX 07', ['demo', 'sample'], '^WX07,demo,sample'),
  (409, '^WX 08', ['demo', 'sample'], '^WX08,demo,sample'),
  (410, '^WX 10', ['sample'], '^WX10,sample'),
  (410, '^WX 11', ['demo', 'sample'], '^WX11,demo,sample'),
  (410, '^WX 12', ['demo', 'sample', 'test'], '^WX12,demo,sample,test'),
  (411, '^WX 13', ['demo', 'sample'], '^WX13,demo,sample'),
  (411, '^WX 14', ['demo', 'sample'], '^WX14,demo,sample'),
  (
    411,
    '^WX 15',
    ['demo', 'sample', 'lab', 'test'],
    '^WX15,demo,sample,lab,test',
  ),
  (
    409,
    '^WX 09',
    ['0000000000000000000000000000000000000000000000000000000000000000'],
    '^WX09,0000000000000000000000000000000000000000000000000000000000000000',
  ),
  // ^FS is a distinct command. The compound ^RF write forms include it.
  (
    419,
    '^HR <range>',
    ['start', 'end', 'B20', 'F42', 'M', '', '', '', ''],
    '^HRstart,end,B20,F42,M',
  ),
  (424, '^RB', ['96', '10,26,60'], '^RB96,10,26,60'),
  (429, '^RF', ['R', 'H', '0', '8', '2'], '^RFR,H,0,8,2'),
  (
    429,
    '^RF <write>',
    ['W', 'H', '3', '4', '1', '11112222'],
    '^RFW,H,3,4,1^FD11112222^FS',
  ),
  (429, '^RF <write password>', ['', '88887777'], '^RFW,H,P^FD,88887777^FS'),
  (430, '^RF <use password>', ['12345678'], '^RFS,H,P^FD12345678^FS'),
  (431, '^RL', [], '^RLP'),
  (432, '^RLB', ['0', '4'], '^RLB,0,4'),
  (433, '^RLB', ['0', '6'], '^RLB,0,6'),
  (432, '^RLM', ['L', 'L', 'L', 'L'], '^RLM,L,L,L,L'),
  (432, '^RLM', ['', '', '', 'L'], '^RLM,,,,L'),
  (433, '^RLM', ['L', 'L', 'O', ''], '^RLM,L,L,O'),
  (433, '^RLM', ['P', 'P', '', ''], '^RLM,P,P'),
  // pp. 652–653, 1721. Use explicit byte sizes, no final terminator.
  // The simple checksum example on p. 653 is one byte; p. 652 specifies
  // four hex digits. Leave that check disabled for nonzero data.
  (
    652,
    '! CISDFCRC16',
    ['SAMPLE.DAT', '0', '0', '005E7EFF'],
    '! CISDFCRC16\r\n0000\r\nSAMPLE.DAT\r\n00000004\r\n0000\r\n\x00^~\xff',
  ),
  (
    652,
    '! CISDFCRC16',
    ['ZERO.DAT', '1', '1', '00'],
    '! CISDFCRC16\r\n0000\r\nZERO.DAT\r\n00000001\r\n0000\r\n\x00',
  ),
  // P1073699-001 p. 315 update_crc with initial 0 (ZPL p. 653):
  // 0025 -> 2562 -> 16F8 -> 8AA5. The input bytes are the vendor sample.
  (
    653,
    '! CISDFCRC16',
    ['DEMO.DAT', '1', '0', '25623F52'],
    '! CISDFCRC16\r\n8AA5\r\nDEMO.DAT\r\n00000004\r\n0000\r\n%b?R',
  ),
];

String _hex(List<int> data) =>
    data.map((v) => v.toRadixString(16).padLeft(2, '0')).join();

void main() {
  final forms = KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.zpl);
  stdout.writeln('protocol\tlocator\tform\texpectedHex\tobservedHex');
  for (final (page, id, args, expected) in _examples) {
    final want = _hex(latin1.encode(expected));
    final form = forms.singleWhere((f) => f.id == id);
    final actual = _hex(form.encode(args));
    stdout.writeln('zpl\t$page\t$id\t$want\t$actual');
    if (actual != want) {
      stderr.writeln('Wire mismatch on p. $page for $id');
      exitCode = 1;
    }
  }
}
