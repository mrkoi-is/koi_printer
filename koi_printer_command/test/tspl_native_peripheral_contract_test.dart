import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

KoiNativeCommand _tspl(String id) =>
    KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.tspl)
        .singleWhere((command) => command.id == id);

void main() {
  test('TSPL menu PIN preserves the two spellings on manual page 321', () {
    final pin = _tspl('SET MENULOCK <password>');
    for (final (input, field) in const [
      ('5', '0005'),
      ('0000', '0000'),
      ('9999', '9999'),
      ('"0007"', '"0007"'),
      ('"1234"', '"1234"'),
    ]) {
      expect(pin.encode([input]), ascii.encode('SET MENULOCK $field\r\n'));
    }
    for (final input in [
      '',
      '-1',
      '10000',
      '"123"',
      '"12345"',
      '"1234',
      '1234"',
      '12"3',
      '"12"3"',
      '1234\r\nPRINT 1',
      '"1234"\x00',
      '1234\n',
    ]) {
      expect(() => pin.encode([input]), throwsFormatException, reason: input);
    }
  });

  test(
    'TSPL extended status exposes each documented warning and error bit',
    () {
      for (final (code, activity) in const [
        (0x40, KoiTsplPrinterActivity.normal),
        (0x60, KoiTsplPrinterActivity.paused),
        (0x42, KoiTsplPrinterActivity.backfeeding),
        (0x43, KoiTsplPrinterActivity.cutting),
        (0x45, KoiTsplPrinterActivity.error),
        (0x46, KoiTsplPrinterActivity.formFeeding),
        (0x4b, KoiTsplPrinterActivity.waitingForPrintKey),
        (0x4c, KoiTsplPrinterActivity.waitingForLabelRemoval),
        (0x50, KoiTsplPrinterActivity.printing),
        (0x57, KoiTsplPrinterActivity.imaging),
      ]) {
        final status = KoiTsplExtendedStatus.tryDecode([
          2,
          code,
          0x6b,
          0x5f,
          0x6f,
          3,
          13,
          10,
        ])!;
        expect(status.activity, activity);
        expect([
          status.paperLow,
          status.ribbonLow,
          status.receiveBufferFull,
          status.unhealthyDots,
        ], everyElement(isTrue));
        expect([
          status.printheadOverheated,
          status.motorOverheated,
          status.printheadError,
          status.cutterJammed,
          status.insufficientMemory,
        ], everyElement(isTrue));
        expect([
          status.paperEmpty,
          status.paperJammed,
          status.ribbonEmpty,
          status.ribbonJammed,
          status.printheadOpen,
        ], everyElement(isTrue));
      }
      final status = KoiTsplExtendedStatus.tryDecode([
        2,
        0x40,
        0x44,
        0x40,
        0x40,
        3,
        13,
        10,
      ])!;
      expect(status.warningFlags, 4);
      expect([
        status.paperLow,
        status.ribbonLow,
        status.receiveBufferFull,
        status.unhealthyDots,
      ], everyElement(isFalse));
      expect(
        KoiTsplExtendedStatus.tryDecode([2, 0x44, 0x40, 0x40, 0x40, 3, 13, 10]),
        isNull,
      );
    },
  );

  test('EZC mode selection has no line separator', () {
    expect(_tspl('<ESC> Y').encode([]), [0x1b, 0x59]);
    expect(_tspl('<ESC> Z').encode([]), [0x1b, 0x5a]);
    expect(_tspl('LABELRATIO').expectsReply, isTrue);
    expect(_tspl('LABELRATIO').encode([]), ascii.encode('LABELRATIO\r\n'));
  });

  test('RFID offsets, modes and conditional field layouts follow TSPL', () {
    expect(
      _tspl('RFID POSITION').encode(['dot', '60']),
      ascii.encode('RFID POSITION 60 dot\r\n'),
    );
    expect(
      _tspl('RFID WRITE <UHF>').encode(['1234', 'H', '0', '8', 'EPC', '1234']),
      ascii.encode('RFID WRITE,1234,H,0,8,EPC,"1234"\r\n'),
    );
    expect(
      _tspl('RFID WRITE <UHF variable>')
          .encode(['0', 'H', '0', '24', 'EPC', r'EPC$']),
      ascii.encode(
        r'RFID WRITE,0,H,0,24,EPC,EPC$'
        '\r\n',
      ),
    );
    expect(
      _tspl('RFID READ <HF>').encode(['15693', 'H', '0', '0', 'UID', 'UID: ']),
      ascii.encode('RFID READ,15693,0,0,H,0,0,UID,"UID: "\r\n'),
    );
    expect(
      () => _tspl('RFID READ <HF>').encode(['15693', 'H', '1', '0', 'UID', '']),
      throwsFormatException,
    );
    expect(
      () =>
          _tspl('RFID WRITE <HF>')
              .encode(['FELICA', '1', 'A', '0', '6', 'DSFID', 'ABC']),
      throwsFormatException,
    );
  });

  test(
    'RFLOCK retains bank positions and rejects a zero temporary lock key',
    () {
      final lock = _tspl('RFID RFLOCK');
      expect(
        lock.encode(['LOCK', 'OFF', 'ON', 'OFF', 'ON', 'H', '12345678']),
        ascii.encode('RFID RFLOCK,LOCK,,USR,,KIL,H,12345678\r\n'),
      );
      expect(
        () => lock.encode(['LOCK', 'ON', 'OFF', 'OFF', 'OFF', 'H', '00000000']),
        throwsFormatException,
      );
      expect(
        _tspl('RFID RFLOCK PERMABLOCK').encode(['1', '2', 'H', '12345678']),
        ascii.encode('RFID RFLOCK,PERMABLOCK,1,2,H,12345678\r\n'),
      );
      expect(
        _tspl('RFID RFLOCK PERMACHIP').encode([]),
        ascii.encode('RFID RFLOCK,PERMACHIP\r\n'),
      );
    },
  );

  test('TSC RFID supports omitted offsets and read prompts', () {
    for (final (id, args, expected) in const [
      (
        'RFID READ <UHF>',
        ['0', 'H', '', '12', 'EPC', 'Read Data: '],
        'RFID READ,0,H,,12,EPC,"Read Data: "\r\n',
      ),
      (
        'RFID READ <UHF>',
        ['0', 'H', '0', '12', 'EPC', ''],
        'RFID READ,0,H,0,12,EPC\r\n',
      ),
      (
        'RFID READ <HF>',
        ['15693', 'H', '', '0', 'UID', ''],
        'RFID READ,15693,0,0,H,0,0,UID\r\n',
      ),
      (
        'RFID WRITE <UHF>',
        ['0', 'H', '', '12', 'EPC', '123456789012'],
        'RFID WRITE,0,H,,12,EPC,"123456789012"\r\n',
      ),
    ]) {
      expect(_tspl(id).encode(args), ascii.encode(expected));
    }
  });

  test('NFC queries and result values are independently decodable', () {
    expect(_tspl('NFC FEATURE').expectsReply, isTrue);
    expect(_tspl('NFC FEATURE').encode([]), ascii.encode('NFC FEATURE\r\n'));
    expect(
      KoiTsplNfcFeature.tryDecode(ascii.encode('not present\r\n')),
      KoiTsplNfcFeature.notInstalled,
    );
    expect(
      KoiTsplNfcStatus.tryDecode(ascii.encode('Idle')),
      KoiTsplNfcStatus.idle,
    );
    expect(KoiTsplNfcStatus.tryDecode(ascii.encode('in prog')), isNull);
    expect(
      KoiTsplNfcStatus.tryDecode(ascii.encode('Idle\r\nsuccessful\r\n')),
      isNull,
    );
    expect(_tspl('NFC READ').expectsReply, isTrue);
    expect(
      _tspl('NFC WRITE').encode(['ABC']),
      ascii.encode('NFC WRITE "ABC"\r\n'),
    );
    expect(() => _tspl('NFC TIMEOUT').encode(['3601']), throwsFormatException);
  });

  test('GPIO encodes numbered ports and conditional action parameters', () {
    final input = _tspl('SET GPI');
    expect(
      input.encode(['1', 'NEG', '100', 'INPUT', '0', 'TEST.BAS', 'ON']),
      ascii.encode(
        r'SET GPI1 NEG,100,INPUT "TEST.BAS"+CHR$(13)+CHR$(10)'
        '\r\n',
      ),
    );
    expect(
      input.encode(['4', 'HIGH', '0', 'PRINT n', '32000', '', 'OFF']),
      ascii.encode('SET GPI4 HIGH,0,PRINT 32000\r\n'),
    );
    expect(
      () => input.encode(['4', 'POS', '100', 'FEED', '0', '', 'OFF']),
      throwsFormatException,
    );
    expect(
      _tspl('SET GPO').encode(['7', 'NEG', '100', '50', '100', '50', 'IDLE']),
      ascii.encode('SET GPO7 NEG,100,50,100,50,IDLE\r\n'),
    );
    expect(_tspl('GPM').encode(['7', '1']), ascii.encode('GPO7 = 1\r\n'));
  });
}
