import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

KoiNativeCommand _zpl(String id) =>
    KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.zpl).singleWhere(
      (command) => command.id == id,
    );

void main() {
  test('Zebra ^HW allows its device, wildcards and output mode', () {
    final command = _zpl('^HW');
    for (final (args, expected) in const [
      (['R:*.*'], '^HWR:*.*'),
      (['Z:?.FNT'], '^HWZ:?.FNT'),
      (['Z:'], '^HWZ:'),
      (['', ''], '^HW'),
      (['', 'd'], '^HW,d'),
      (['R:*.*', 'c'], '^HWR:*.*,c'),
    ]) {
      expect(ascii.decode(command.encode(args)), expected);
    }
    expect(
      command.encodeWithZplSyntax(
        ['Z:?.FNT', 'c'],
        KoiZplSyntax(formatPrefix: 0x23, delimiter: 0x3b),
      ).bytes,
      ascii.encode('#HWZ:?.FNT;c'),
    );
    for (final args in const [
      ['X:ITEM.ZPL', ''],
      ['R:ABCDEFGHI.ZPL', ''],
      ['R:ITEM.ZZZZ', ''],
      ['R:*.*', 'x'],
    ]) {
      expect(() => command.encode(args), throwsFormatException);
    }
  });

  test('Zebra object commands preserve documented defaults', () {
    for (final (id, args, expected) in const [
      ('^ID', ['R:SAMPLE'], '^IDR:SAMPLE'),
      ('^ID', [''], '^ID'),
      ('^ID', ['R:.GRF'], '^IDR:.GRF'),
      ('^ID', ['R:*.ZPL'], '^IDR:*.ZPL'),
      ('^HZ <object>', ['R:SAMPLE.GRF', ''], '^HZO,R:SAMPLE.GRF'),
      ('^HZ <object>', ['R:SAMPLE.GRF'], '^HZO,R:SAMPLE.GRF'),
      ('^HZ <object>', ['.GRF', ''], '^HZO,.GRF'),
      ('^HZ <object>', ['E:.PNG', 'Y'], '^HZO,E:.PNG,Y'),
      (
        '^HZ <object>',
        ['R:ABCDEFGHIJKLMNO.ZPL', 'Y'],
        '^HZO,R:ABCDEFGHIJKLMNO.ZPL,Y',
      ),
    ]) {
      expect(_zpl(id).encode(args), ascii.encode(expected));
    }
    expect(() => _zpl('^ID').encode(['Z:ITEM.GRF']), throwsFormatException);
    expect(
      () => _zpl('^HZ <object>').encode(['R:ABCDEFGHIJKLMNO.ZPL', '']),
      throwsFormatException,
    );
    expect(
      () => _zpl('^HZ <object>').encode(['X:.GRF', '']),
      throwsFormatException,
    );
  });

  test('graphics derive separate transmitted and expanded counts', () {
    expect(
      _zpl('^GF').encode(['2', 'HEX', 'aa 55\n00 7e']),
      ascii.encode('^GFA,4,4,2,AA55007E'),
    );
    expect(_zpl('^GF <binary>').encode(['1', '00 5E 7E FF']), [
      ...ascii.encode('^GFB,4,4,1,'),
      0,
      0x5e,
      0x7e,
      0xff,
    ]);
    expect(_zpl('^GF <compressed>').encode(['2', '800', '00 ff']), [
      ...ascii.encode('^GFC,2,800,2,'),
      0,
      0xff,
    ]);
    expect(
      () => _zpl('^GF').encode(['3', 'HEX', '00 01']),
      throwsFormatException,
    );
    expect(
      () => _zpl('^GF <compressed>').encode(['3', '800', '00 ff']),
      throwsFormatException,
    );
  });

  test('encoded downloads keep decoded size and include a base64 CRC', () {
    expect(
      _zpl('~DG').encode(['R:TEST.GRF', '1', 'B64', 'AA 55']),
      ascii.encode('~DGR:TEST.GRF,2,1,:B64:qlU=:CC7F'),
    );
    final z64 = ascii.decode(_zpl('^GF').encode(['2', 'Z64', 'AA 55 00 FF']));
    final [prefix, encoding, payload, crc] = z64.split(':');
    expect(prefix, '^GFA,4,4,2,');
    expect(encoding, 'Z64');
    expect(const ZLibDecoder().decodeBytes(base64.decode(payload)), [
      0xaa,
      0x55,
      0,
      0xff,
    ]);
    expect(crc, matches(r'^[0-9A-F]{4}$'));
  });

  test('encoding tables and glyphs validate their record structures', () {
    expect(
      _zpl('~DE').encode(['R:JIS.DAT', 'HEX', '0031004100320042']),
      ascii.encode('~DER:JIS.DAT,8,0031004100320042'),
    );
    for (final invalid in [
      '00310041AA',
      '0031004200320041',
      '0031004100320041',
    ]) {
      expect(
        () => _zpl('~DE').encode(['R:JIS.DAT', 'HEX', invalid]),
        throwsFormatException,
      );
    }
    final font = ['R:FONT.FNT', '8', '8', '7', '4', 'EXAMPLE', 'HEX'];
    expect(
      _zpl('~DB').encode([...font, '#41.1.8.0.0.8.AA\n#42.1.8.0.0.8.55']),
      ascii.encode(
        '~DBR:FONT.FNT,N,8,8,7,4,2,EXAMPLE,#41.1.8.0.0.8.AA#42.1.8.0.0.8.55',
      ),
    );
    for (final invalid in [
      '#41.2.8.0.0.8.AA',
      '#41.1.9.0.0.8.AA55',
      '#41.1.8.0.0.8.AA#0041.1.8.0.0.8.55',
    ]) {
      expect(
        () => _zpl('~DB').encode([...font, invalid]),
        throwsFormatException,
      );
    }
    expect(
      _zpl('~DT').encode(['R:FONT', 'HEX', '00 01']),
      ascii.encode('~DTR:FONT,2,0001'),
    );
  });

  test('ZPL rejects invalid glyph headers and mismatched PNG signatures', () {
    final font = _zpl('~DB');
    final glyphs = font.arguments.map((argument) => argument.example).toList()
      ..last = '#41.zz.8.0.0.8.AA';
    expect(
      () => font.encode(glyphs),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          contains('字模头'),
        ),
      ),
    );
    final png = _zpl('~DY <png>');
    final invalid = png.arguments.map((argument) => argument.example).toList()
      ..last = '00' * 45;
    expect(() => png.encode(invalid), throwsFormatException);
  });

  test('object downloads use file type and leave non-raster row empty', () {
    final native = _zpl('~DY <binary font>');
    expect(native.deviceOperation, isTrue);
    expect(native.encode(['E:FONT.TTF', 'T', '00 FF 5E']), [
      ...ascii.encode('~DYE:FONT.TTF,B,T,3,,'),
      0,
      0xff,
      0x5e,
    ]);
    expect(
      () => native.encode(['E:FONT.PCX', 'T', '00']),
      throwsFormatException,
    );
    expect(
      () => _zpl('~DY').encode(['R:AUTH.PAC', 'PAC', 'HEX', '00']),
      throwsFormatException,
    );
    expect(
      _zpl('~DY <raster>').encode(['E:TEST.GRF', '2', 'HEX', 'AA5500FF']),
      ascii.encode('~DYE:TEST.GRF,A,G,4,2,AA5500FF'),
    );
  });
}
