import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

KoiNativeCommand _command(KoiCommandProtocol protocol, String id) =>
    KoiNativeCommandCatalog.forProtocol(protocol).singleWhere(
      (command) => command.id == id,
    );

void main() {
  test('Epson realtime ASB, battery and offline frames decode by type', () {
    expect(KoiEscPosControlReply.isBasicAsbStatus([0x18, 8, 0, 0]), isTrue);
    expect(KoiEscPosControlReply.isBasicAsbStatus([0x12, 8, 0, 0]), isFalse);
    expect(KoiEscPosControlReply.isBasicAsbStatus([0x110, 8, 0, 0]), isFalse);
    expect(KoiEscPosControlReply.isBasicAsbStatus([0x18, 8, 0]), isFalse);
    expect(KoiEscPosControlReply.tryDecodeExtendedAsb([0x39, 0x41, 0x40, 0]), (
      offline: false,
      offlineCommandsDisabled: false,
    ));
    expect(KoiEscPosControlReply.tryDecodeExtendedAsb([0x39, 0x55, 0x40, 0]), (
      offline: true,
      offlineCommandsDisabled: true,
    ));
    for (final status in [0x40, 0x61, 0xc1, 0x141, -191]) {
      expect(
        KoiEscPosControlReply.tryDecodeExtendedAsb([0x39, status, 0x40, 0]),
        isNull,
      );
    }
    expect(
      KoiEscPosControlReply.tryDecodeOfflineCause([0x37, 0x23, 0]),
      isEmpty,
    );
    expect(
      KoiEscPosControlReply.tryDecodeOfflineCause([0x37, 0x23, 0x40, 0x7f, 0]),
      [0x40, 0x7f],
    );
    for (final invalid in const [
      [0x37, 0x23],
      [0x38, 0x23, 0],
      [0x37, 0x22, 0],
      [0x37, 0x23, 1],
      [0x37, 0x23, 0x80, 0],
    ]) {
      expect(KoiEscPosControlReply.tryDecodeOfflineCause(invalid), isNull);
    }
    expect(
      KoiEscPosControlReply.tryDecodeOfflineCause([
        0x37,
        0x23,
        ...List.filled(11, 0x40),
        0,
      ]),
      isNull,
    );
    expect(
      KoiEscPosControlReply.tryDecodeBatteryStatus([0x37, 0x45, 0x30, 0x30, 0]),
      (batteryPowered: false, levelCode: 0),
    );
    expect(
      KoiEscPosControlReply.tryDecodeBatteryStatus([0x37, 0x45, 0x31, 0x36, 0]),
      (batteryPowered: true, levelCode: 6),
    );
    expect(
      KoiEscPosControlReply.tryDecodeBatteryStatus([0x37, 0x45, 0x31, 0x2f, 0]),
      isNull,
    );
    expect(
      KoiEscPosControlReply.tryDecodeBatteryStatus([0x37, 0x45, 0x32, 0x35, 0]),
      isNull,
    );
  });

  test('CPCL clock replies check length, terminator and calendar ranges', () {
    expect(
      KoiCpclStatusReply.tryDecodeDate('02-29-2024\x00'.codeUnits),
      DateTime.utc(2024, 2, 29),
    );
    expect(KoiCpclStatusReply.tryDecodeTime('23:29:15\x00'.codeUnits), (
      hour: 23,
      minute: 29,
      second: 15,
    ));
    for (final invalid in const [
      '02-29-2024',
      '02-29-2023\x00',
      '13-01-2013\x00',
      '05-00-2013\x00',
      '05-01-0000\x00',
      '05/13/2013\x00',
      '05-13-2013\n',
      '05-13-20\xff3\x00',
    ]) {
      expect(KoiCpclStatusReply.tryDecodeDate(invalid.codeUnits), isNull);
    }
    for (final invalid in const [
      '23:59:59',
      '24:00:00\x00',
      '00:60:00\x00',
      '00:00:60\x00',
      '00-00-00\x00',
    ]) {
      expect(KoiCpclStatusReply.tryDecodeTime(invalid.codeUnits), isNull);
    }
  });

  test(
    'CPCL justification emits exactly the optional range and session prefix',
    () {
      const protocol = KoiCommandProtocol.cpcl;
      for (final id in ['LEFT', 'CENTER', 'RIGHT', '! U1 CENTER']) {
        final form = _command(protocol, id);
        expect(form.encode(['']), ascii.encode('$id\r\n'));
        expect(form.encode(['0']), ascii.encode('$id 0\r\n'));
        expect(form.encode(['12.5']), ascii.encode('$id 12.5\r\n'));
        expect(() => form.encode(['-1']), throwsFormatException);
        expect(() => form.encode(['65536']), throwsFormatException);
      }
      final form = _command(protocol, '! U1 CENTER');
      final frame = form.encodeWithCpclSyntax([
        '',
      ], KoiCpclSyntax(startKey: 0x23));
      expect(frame.bytes, ascii.encode('# U1 CENTER\r\n'));
    },
  );

  test('TSPL job status decodes complete sequences from SET RESPONSE ON', () {
    final reports = KoiTsplJobStatus.tryDecodeSequence(
      ascii.encode('{00,00001}{00,00002}{00,00003}'),
    )!;
    expect(reports.map((report) => report.printedLabels), [1, 2, 3]);
    expect(reports.map((report) => report.jobId), [null, null, null]);
    final withJob = KoiTsplJobStatus.tryDecodeSequence(
      ascii.encode('{00,00001,ID1}{0A,00002,ID1}'),
    )!;
    expect(withJob.map((report) => report.status), [0, 10]);
    expect(withJob.map((report) => report.jobId), ['ID1', 'ID1']);
    expect(
      KoiTsplJobStatus.tryDecodeSequence(ascii.encode('{00,00006,CCCC}'))
          ?.single
          .printedLabels,
      6,
    );
    for (final sequence in [
      '',
      '{00,00001}{00,00002',
      '{00,00001}{ZZ,00002}',
      '{00,00001}extra',
    ]) {
      expect(
        KoiTsplJobStatus.tryDecodeSequence(ascii.encode(sequence)),
        isNull,
      );
    }
  });

  group('CPCL utilities and stored files', () {
    KoiNativeCommand cpcl(String id) => _command(KoiCommandProtocol.cpcl, id);

    test(
      'line printing distinguishes utility syntax and binary raster rows',
      () {
        expect(
          cpcl('RXY').encode(['-10', '24']),
          ascii.encode('! U1 RXY -10 24\r\n'),
        );
        expect(cpcl('XY').encode(['-1', '50']), ascii.encode('XY -1 50\r\n'));
        expect(
          cpcl('XY (Line Print)').encode(['-10', '50']),
          ascii.encode('! U1 XY -10 50\r\n'),
        );
        expect(() => cpcl('XY').encode(['-2', '0']), throwsFormatException);
        expect(
          cpcl('SETLP <truetype>').encode(['VERAMONO.TTF', '24', '25', '28']),
          ascii.encode('! U1 SETLP VERAMONO.TTF 24 25 28\r\n'),
        );
        expect(
          () => cpcl('SETLP <truetype>').encode(['7', '24', '25', '28']),
          throwsFormatException,
        );
        expect(cpcl('<ESC>g').encode(['00 ff 0d']), [
          0x1b,
          0x67,
          0,
          3,
          0,
          255,
          13,
        ]);
        expect(
          () => cpcl('<ESC>g').encode(['00 ' * 105]),
          throwsFormatException,
        );
        expect(cpcl('<ESC>}R1').encode([]), [0x1b, 0x7d, 0x52, 0x31]);
        expect(cpcl('<ESC>}W1').encode(['35']), [0x1b, 0x7d, 0x57, 0x31, 35]);
      },
    );

    test(
      'file sessions and reply-enabled commands use the documented framing',
      () {
        expect(
          cpcl('! DF').encode(['E:LABEL.FMT']),
          ascii.encode('! DF E:LABEL.FMT\r\n'),
        );
        expect(
          cpcl('END (File Session Command)').encode([]),
          ascii.encode('END\r\n'),
        );
        expect(
          cpcl('FILE <crc16>').encode(['Z:ABC.TTF']),
          ascii.encode('! U1 FILE Z:ABC.TTF CRC16\r\n'),
        );
        expect(cpcl('FILE <crc16>').expectsReply, isTrue);
        expect(
          cpcl('FILE <crc16 rename>')
              .encode(['E:OLD.FMT', 'CRC16', 'RENAME', 'E:NEW.FMT']),
          ascii.encode('! U1 FILE E:OLD.FMT CRC16 RENAME E:NEW.FMT\r\n'),
        );
        final alternate = cpcl('FILE <rename crc16>');
        expect(
          alternate.encode(['E:OLD.FMT', 'RENAME', 'E:NEW.FMT']),
          ascii.encode('! U1 FILE E:OLD.FMT RENAME E:NEW.FMT CRC16\r\n'),
        );
        expect(alternate.expectsReply, isTrue);
        expect(
          () => alternate.encode(['R:OLD.FMT', 'RENAME', 'E:NEW.FMT']),
          throwsFormatException,
        );
        expect(
          () => cpcl('FILE <rename>').encode(['R:A.FMT', 'RENAME', 'B.FMT']),
          throwsFormatException,
        );
        expect(
          () => cpcl('FILE <rename>').encode(['E:FONT.TTF', 'RENAME', 'B.FMT']),
          throwsFormatException,
        );
        expect(
          cpcl('DELETE').encode(['E:LOG?.TXT']),
          ascii.encode('! U1 DELETE E:LOG?.TXT\r\n'),
        );
        expect(
          () => cpcl('DELETE').encode(['Z:TEST.FMT']),
          throwsFormatException,
        );
        expect(
          () => cpcl('TYPE').encode(['E:FONT.TTF']),
          throwsFormatException,
        );
        expect(
          KoiCpclFileReply.tryDecodeCrc16([0x32, 0x33, 0x33, 0x42, 0]),
          0x233b,
        );
        expect(
          KoiCpclFileReply.tryDecodeCrc16([0x32, 0x33, 0x33, 0x42]),
          isNull,
        );
        expect(
          KoiCpclFileReply.isFileNotFound(ascii.encode('File Not Found\r\n')),
          isTrue,
        );
        expect(
          KoiCpclFileReply.isFileNotFound(ascii.encode('File Not Found\n')),
          isFalse,
        );
      },
    );

    test('sensor, jam, and clock settings reject malformed operands', () {
      expect(
        cpcl('! U1 BAR-SENSE <threshold>').encode(['70']),
        ascii.encode('! U1 BAR-SENSE 70\r\n'),
      );
      expect(
        cpcl('FEED').encode(['-12.5']),
        ascii.encode('! U1 FEED -12.5\r\n'),
      );
      expect(
        cpcl('FORM (Utilities Command)').encode([]),
        ascii.encode('! U1 FORM\r\n'),
      );
      expect(
        cpcl('PJ <sensor alert>').encode(['GAP', '0', 'ALERT', 'JAM']),
        ascii.encode('PJ GAP 0 ALERT "JAM"\r\n'),
      );
      expect(
        () => cpcl('OOP RUN').encode(['R:A.FMT', '0']),
        throwsFormatException,
      );
      expect(
        cpcl('SET-DATE').encode(['02-29-2024']),
        ascii.encode('! U1 SET-DATE 02-29-2024\r\n'),
      );
      expect(
        () => cpcl('SET-DATE').encode(['02-29-2025']),
        throwsFormatException,
      );
      expect(
        () => cpcl('SET-TIME').encode(['24:00:00']),
        throwsFormatException,
      );
    });
  });

  test('ZPL barcode forms apply native symbology ranges and orientation', () {
    KoiNativeCommand zpl(String id) => _command(KoiCommandProtocol.zpl, id);

    expect(
      zpl('^B7').encode(['B', '4', '8', '16', '58', 'Y']),
      ascii.encode('^B7B,4,8,16,58,Y'),
    );
    expect(
      zpl('^B7').encode(['N', '4', '2', '', '', 'N']),
      ascii.encode('^B7N,4,2,,,N'),
    );
    expect(
      () => zpl('^B7').encode(['I', '4', '2', '16', '59', 'N']),
      throwsFormatException,
    );
    expect(
      zpl('^BX').encode(['I', '2', '200', '18', '8', '6', '_', '2']),
      ascii.encode('^BXI,2,200,18,8,6,_,2'),
    );
    expect(
      () => zpl('^BX').encode(['N', '2', '200', '17', '8', '6', '_', '2']),
      throwsFormatException,
    );
    expect(
      () => zpl('^BX').encode(['N', '2', '80', '10', '9', '6', '_', '1']),
      throwsFormatException,
    );
    expect(
      zpl('^BQ').encode(['N', '2', '10', 'H', '3']),
      ascii.encode('^BQN,2,10,H,3'),
    );
    expect(
      () => zpl('^BQ').encode(['R', '2', '10', 'H', '3']),
      throwsFormatException,
    );
    expect(
      zpl('^BC').encode(['R', '80', 'Y', 'N', 'N', 'A']),
      ascii.encode('^BCR,80,Y,N,N,A'),
    );
    expect(
      zpl('^B0').encode(['N', '2', 'N', '104', 'N', '2', 'BATCH1']),
      ascii.encode('^B0N,2,N,104,N,2,BATCH1'),
    );
    expect(
      () => zpl('^BO').encode(['N', '2', 'N', '105', 'N', '2', '']),
      throwsFormatException,
    );
    expect(
      () => zpl('^BB').encode(['N', '8', 'N', '', '2', 'F']),
      throwsFormatException,
    );
  });

  group('ZPL field layout and stored objects', () {
    KoiNativeCommand zpl(String id) => _command(KoiCommandProtocol.zpl, id);

    test(
      'font, numbering and calibrated layouts preserve native separators',
      () {
        expect(
          zpl('^A').encode(['0', 'R', '30', '20']),
          ascii.encode('^A0R,30,20'),
        );
        expect(
          zpl('^A@').encode(['I', '80', '60', 'E:MYFONT.TTF']),
          ascii.encode('^A@I,80,60,E:MYFONT.TTF'),
        );
        expect(
          zpl('^FN <prompt>').encode(['3', 'ITEM NAME']),
          ascii.encode('^FN3"ITEM NAME"'),
        );
        expect(
          zpl('^FM').encode(['10, 20, e, e, 70, 90']),
          ascii.encode('^FM10,20,e,e,70,90'),
        );
        expect(() => zpl('^FM').encode(['0,32001']), throwsFormatException);
        expect(() => zpl('^FM').encode(['0,1,2']), throwsFormatException);
        expect(
          zpl('^MU <dpi>').encode(['D', '200', '600']),
          ascii.encode('^MUD,200,600'),
        );
        expect(
          zpl('^MU <dpi>').encode(['D', '150', '150']),
          ascii.encode('^MUD,150,150'),
        );
        expect(
          () => zpl('^MU <dpi>').encode(['D', '200', '300']),
          throwsFormatException,
        );
        expect(
          zpl('^CI <remap>').encode(['13', '36, 163, 155, 35']),
          ascii.encode('^CI13,36,163,155,35'),
        );
        expect(
          () => zpl('^CI <remap>').encode(['13', '0,256']),
          throwsFormatException,
        );
      },
    );

    test(
      'print fields and geometry retain escapes and dimension boundaries',
      () {
        expect(
          zpl('^FD <hex>').encode(['00 5e 7e e4 b8 ad']),
          ascii.encode('^FH_^FD_00_5E_7E_E4_B8_AD'),
        );
        expect(
          zpl('^FV').encode(['A^FS_~PS']),
          ascii.encode('^FH_^FVA_5EFS_5F_7EPS'),
        );
        expect(
          zpl('^GB').encode(['300', '5', '5', 'B', '0']),
          ascii.encode('^GB300,5,5,B,0'),
        );
        expect(
          () => zpl('^GB').encode(['300', '5', '6', 'B', '0']),
          throwsFormatException,
        );
        expect(
          () => zpl('^GE').encode(['4096', '100', '2', 'W']),
          throwsFormatException,
        );
      },
    );

    test('stored files, RTC and media position use command-specific forms', () {
      expect(zpl('^HF').encode(['E:ITEM.ZPL']), ascii.encode('^HFE:ITEM.ZPL'));
      expect(zpl('^HF').expectsReply, isTrue);
      expect(
        zpl('^XG').encode(['R:IMAGE.GRF', '2', '3']),
        ascii.encode('^XGR:IMAGE.GRF,2,3'),
      );
      expect(
        () => zpl('^XG').encode(['E:IMAGE.PNG', '1', '1']),
        throwsFormatException,
      );
      expect(
        zpl('^TO').encode(['R:*.GRF', 'E:*.GRF']),
        ascii.encode('^TOR:*.GRF,E:*.GRF'),
      );
      expect(
        () => zpl('^TO').encode(['R:ONE.GRF', 'R:TWO.GRF']),
        throwsFormatException,
      );
      expect(() => zpl('^ID').encode(['E:X.GRF^XZ']), throwsFormatException);
      expect(
        zpl('^ST').encode(['2', '29', '2024', '3', '7', '0', 'M']),
        ascii.encode('^ST02,29,2024,03,07,00,M'),
      );
      expect(
        () => zpl('^ST').encode(['2', '29', '2026', '3', '7', '0', 'M']),
        throwsFormatException,
      );
      expect(zpl('~TA').encode(['-5']), ascii.encode('~TA-05'));
      expect(zpl('~TA').encode(['5']), ascii.encode('~TA005'));
      expect(zpl('~SD').encode(['5']), ascii.encode('~SD05'));
    });
  });

  group('TSPL setup and device configuration', () {
    KoiNativeCommand tspl(String id) => _command(KoiCommandProtocol.tspl, id);

    test(
      'media dimensions retain unit syntax and reject incompatible numbers',
      () {
        expect(
          tspl('SIZE').encode(['mm', '100', '50.8']),
          ascii.encode('SIZE 100 mm,50.8 mm\r\n'),
        );
        expect(
          tspl('SIZE').encode(['inch', '4', '2.5']),
          ascii.encode('SIZE 4,2.5\r\n'),
        );
        expect(
          tspl('SIZE <width>').encode(['dot', '800.0']),
          ascii.encode('SIZE 800 dot\r\n'),
        );
        expect(
          () => tspl('SIZE').encode(['dot', '800.5', '100']),
          throwsFormatException,
        );
        expect(
          () => tspl('SIZE').encode(['mm', '0', '100']),
          throwsFormatException,
        );
        expect(
          tspl('BLINE').encode(['mm', '127', '0']),
          ascii.encode('BLINE 127 mm,0 mm\r\n'),
        );
        expect(
          () => tspl('BLINE').encode(['mm', '127.1', '0']),
          throwsFormatException,
        );
        expect(
          tspl('OFFSET').encode(['inch', '-1']),
          ascii.encode('OFFSET -1\r\n'),
        );
        expect(
          () => tspl('OFFSET').encode(['inch', '1.001']),
          throwsFormatException,
        );
        expect(tspl('GAPDETECT').encode([]), ascii.encode('GAPDETECT\r\n'));
        expect(
          tspl('GAPDETECT <size>').encode(['400', '24']),
          ascii.encode('GAPDETECT 400,24\r\n'),
        );
        expect(
          () => tspl('GAPDETECT <size>').encode(['400', '401']),
          throwsFormatException,
        );
      },
    );

    test(
      'device settings encode option tokens, version fields, and RTC values',
      () {
        expect(
          tspl('SET COM1').encode(['115', 'E', '7', '2']),
          ascii.encode('SET COM1 115,E,7,2\r\n'),
        );
        expect(
          tspl('SET CUTTER <pieces>').encode(['5']),
          ascii.encode('SET CUTTER 5\r\n'),
        );
        expect(
          tspl('SET CUTTER').encode(['BATCH']),
          ascii.encode('SET CUTTER BATCH\r\n'),
        );
        expect(tspl('SET GAP').encode(['0,']), ascii.encode('SET GAP 0,\r\n'));
        expect(
          tspl('SET MENULOCK <password>').encode(['5']),
          ascii.encode('SET MENULOCK 0005\r\n'),
        );
        expect(
          tspl('SET KEY3 PRINT').encode(['20']),
          ascii.encode('SET KEY3 PRINT 20\r\n'),
        );
        expect(
          tspl('SET KEY3 INPUT').encode(['hello']),
          ascii.encode('SET KEY3 INPUT "hello"\r\n'),
        );
        expect(
          tspl('SET COUNTER').encode(['60', '-2']),
          ascii.encode('SET COUNTER @60 -2\r\n'),
        );
        expect(
          tspl('@n=').encode(['60', '0001']),
          ascii.encode('@60="0001"\r\n'),
        );
        expect(tspl('YEAR').encode(['2']), ascii.encode('YEAR = 02\r\n'));
        expect(tspl('@HOUR').encode(['8']), ascii.encode('@HOUR = "08"\r\n'));
        expect(
          tspl('EXPORT CONFIG <device>').encode(['C', 'AUTO.CFG']),
          ascii.encode('EXPORT CONFIG C,"AUTO.CFG"\r\n'),
        );
        expect(
          () => tspl('EXPORT FIRMWARE').encode(['AUTO.CFG']),
          throwsFormatException,
        );
        expect(
          () => tspl('EXPORT CONFIG').encode(['bad|name.cfg']),
          throwsFormatException,
        );
      },
    );

    test('network setup validates addresses and key encodings', () {
      final ip = tspl('NET IP');
      expect(ip.deviceOperation, isTrue);
      expect(
        ip.encode(['10.0.0.5', '255.255.255.0', '10.0.0.1']),
        ascii.encode('NET IP "10.0.0.5","255.255.255.0","10.0.0.1"\r\n'),
      );
      expect(
        () => ip.encode(['10.0.256.5', '255.255.255.0', '10.0.0.1']),
        throwsFormatException,
      );
      expect(
        () => ip.encode(['10.0.0.5', '255.0.255.0', '10.0.0.1']),
        throwsFormatException,
      );
      expect(tspl('WLAN WPA OFF').encode([]), ascii.encode('WLAN WPA OFF\r\n'));
      final hexKey = 'a' * 64;
      expect(
        tspl('WLAN WPA').encode([hexKey]),
        ascii.encode('WLAN WPA "$hexKey"\r\n'),
      );
      expect(() => tspl('WLAN WPA').encode(['x' * 64]), throwsFormatException);
      expect(
        () => tspl('WLAN WEP').encode(['1', 'XXXXXXXXXX']),
        throwsFormatException,
      );
      expect(
        tspl('WLAN WEP').encode(['4', '4142434445']),
        ascii.encode('WLAN WEP 4,"4142434445"\r\n'),
      );
      expect(
        tspl('BT MODE <wlan>').encode(['BT4.0']),
        ascii.encode('BT MODE "BT4.0"\r\n'),
      );
    });

    test(
      'job status decodes one complete report and validates its field widths',
      () {
        final batch = KoiTsplJobStatus.tryDecode(
          ascii.encode('{0A,99999,JOB1}'),
        )!;
        expect(batch.status, 10);
        expect(batch.printedLabels, 99999);
        expect(batch.jobId, 'JOB1');
        expect(
          KoiTsplJobStatus.tryDecode(ascii.encode('{00,00001}'))?.jobId,
          isNull,
        );
        for (final frame in [
          '{ZZ,00001}',
          '{00,00000}',
          '{00,001}',
          '{00,00001',
          '{00,00001}{00,00002}',
          '{00,00001,{\r}}',
        ]) {
          expect(KoiTsplJobStatus.tryDecode(ascii.encode(frame)), isNull);
        }
      },
    );
  });

  group('Epson control commands', () {
    KoiNativeCommand esc(String id) => _command(KoiCommandProtocol.escPos, id);

    test('print controls encode page mode, alignment, spacing, and size', () {
      expect(esc('FF (in Page mode)').encode([]), [0x0c]);
      expect(esc('FF (in Standard mode)').encode([]), [0x0c]);
      expect(esc('ESC 2').encode([]), [0x1b, 0x32]);
      expect(esc('ESC 3').encode(['25']), [0x1b, 0x33, 25]);
      expect(esc('ESC a').encode(['49']), [0x1b, 0x61, 0x31]);
      expect(esc('ESC t').encode(['255']), [0x1b, 0x74, 0xff]);
      expect(esc('GS !').encode(['2', '8']), [0x1d, 0x21, 0x17]);
      expect(() => esc('GS !').encode(['1', '0']), throwsFormatException);
      expect(() => esc('ESC a').encode(['3']), throwsFormatException);
      expect(() => esc('ESC t').encode(['10']), throwsFormatException);
    });

    test(
      'legacy nonvolatile access and page geometry use exact wire fields',
      () {
        expect(esc('FS g 1').encode(['260', '41 fe']), [
          0x1c,
          0x67,
          0x31,
          0,
          4,
          1,
          0,
          0,
          2,
          0,
          65,
          254,
        ]);
        expect(esc('FS g 2').encode(['1023', '1']), [
          0x1c,
          0x67,
          0x32,
          0,
          255,
          3,
          0,
          0,
          1,
          0,
        ]);
        expect(
          () => esc('FS g 2').encode(['1023', '2']),
          throwsFormatException,
        );
        expect(() => esc('FS g 1').encode(['0', '1f']), throwsFormatException);
        expect(esc('GS ( Q <fn=49>').encode(['0', '1', '258', '3', '1', '2']), [
          0x1d,
          0x28,
          0x51,
          14,
          0,
          49,
          0,
          0,
          1,
          0,
          2,
          1,
          3,
          0,
          1,
          2,
          48,
          48,
          1,
        ]);
        expect(esc('GS g 2').encode(['198']), [0x1d, 0x67, 0x32, 0, 198, 0]);
        expect(() => esc('GS g 0').encode(['198']), throwsFormatException);
        expect(esc('ACK').encode([]), [6]);
        expect(esc('NAK').encode([]), [21]);
        expect(esc('CAN <response>').encode([]), [24]);
      },
    );

    test(
      'control replies distinguish terminal records and fragmented blocks',
      () {
        final free = KoiEscPosNvUserMemoryReply.tryDecode([
          0x37,
          0x29,
          49,
          50,
          48,
          0,
        ])!;
        expect(free.capacityBytes, 120);
        expect(free.availableCapacity, isTrue);
        expect(free.hasMore, isFalse);
        final used = KoiEscPosNvUserMemoryReply.tryDecode([0x37, 0x28, 48, 0])!;
        expect(used.capacityBytes, 0);
        expect(used.availableCapacity, isFalse);
        final records = KoiEscPosNvUserMemoryReply.tryDecode([
          0x37,
          0x70,
          0x41,
          0x20,
          0xfe,
          0,
        ])!;
        expect(records.record, [0x20, 0xfe]);
        expect(records.hasMore, isTrue);
        expect(
          KoiEscPosNvUserMemoryReply.tryDecode([0x37, 0x70, 0x40, 0])?.record,
          isEmpty,
        );
        final keys = KoiEscPosNvUserMemoryReply.tryDecode([
          0x37,
          0x71,
          0x40,
          65,
          66,
          67,
          68,
          0,
        ])!;
        expect(keys.keys, ['AB', 'CD']);
        expect(keys.hasMore, isFalse);
        for (final invalid in [
          [0x37, 0x28, 0],
          [0x37, 0x28, 0x2f, 0],
          [0x37, 0x70, 0x41, 0],
          [0x37, 0x70, 0x41, 0xff, 0],
          [0x37, 0x70, 0x40, 0xff, 65, 0],
          [0x37, 0x71, 0x40, 65, 0],
          [0x37, 0x71, 0x40, 65, 66],
        ]) {
          expect(KoiEscPosNvUserMemoryReply.tryDecode(invalid), isNull);
        }
        expect(
          KoiEscPosControlReply.tryDecodeMaintenanceCounter([
            0x5f,
            49,
            50,
            48,
            0,
          ]),
          120,
        );
        expect(
          KoiEscPosControlReply.tryDecodeMaintenanceCounter([
            0x5f,
            49,
            0,
            50,
            0,
          ]),
          isNull,
        );
        expect(
          KoiEscPosControlReply.tryDecodeProcessId([
            0x37,
            0x22,
            ...ascii.encode('AB12'),
            0,
          ]),
          'AB12',
        );
        expect(
          KoiEscPosControlReply.isUserSettingModeNotice([0x37, 0x20, 0]),
          isTrue,
        );
        expect(
          KoiEscPosControlReply.isUserSettingModeNotice([0x37, 0x20, 0, 0]),
          isFalse,
        );
      },
    );

    test(
      'setup sessions, cut variants and word fields encode independently',
      () {
        expect(esc('GS ( E <fn=1>').encode([]), [
          0x1d,
          0x28,
          0x45,
          3,
          0,
          1,
          73,
          78,
        ]);
        expect(esc('GS ( E <fn=1>').expectsReply, isTrue);
        expect(esc('GS ( E <fn=2>').encode([]), [
          0x1d,
          0x28,
          0x45,
          4,
          0,
          2,
          79,
          85,
          84,
        ]);
        expect(esc('GS ( E <fn=50>').encode(['80']), [
          0x1d,
          0x28,
          0x45,
          2,
          0,
          50,
          80,
        ]);
        expect(esc('GS ( H <fn=48>').encode(['JOB1']), [
          0x1d,
          0x28,
          0x48,
          6,
          0,
          48,
          48,
          74,
          79,
          66,
          49,
        ]);
        expect(
          () => esc('GS ( H <fn=48>').encode(['ABC\n']),
          throwsFormatException,
        );
        expect(esc('GS ( P <fn=48>').encode(['4096']), [
          0x1d,
          0x28,
          0x50,
          8,
          0,
          48,
          255,
          255,
          0,
          16,
          0,
          0,
          1,
        ]);
        expect(esc('GS V').encode(['49']), [0x1d, 0x56, 49]);
        expect(esc('GS V <B>').encode(['66', '255']), [0x1d, 0x56, 66, 255]);
        expect(esc('GS V <C>').encode(['98', '40']), [0x1d, 0x56, 98, 40]);
        expect(esc('GS V <D>').encode(['104', '1']), [0x1d, 0x56, 104, 1]);
        expect(() => esc('GS V').encode(['65']), throwsFormatException);
        expect(esc('GS C ;').encode(['100', '0', '1', '2', '32']), [
          0x1d,
          0x43,
          0x3b,
          ...ascii.encode('100;0;1;2;32;'),
        ]);
        expect(esc('GS Q 0').encode(['51', '2', '1', '0f f0']), [
          0x1d,
          0x51,
          0x30,
          51,
          2,
          0,
          1,
          0,
          0x0f,
          0xf0,
        ]);
        expect(
          () => esc('GS v 0').encode(['0', '2', '1', '00']),
          throwsFormatException,
        );
      },
    );

    test(
      'tab positions, column graphics, and user glyphs validate structure',
      () {
        expect(esc('ESC D').encode(['']), [0x1b, 0x44, 0]);
        expect(esc('ESC D').encode(['08 10 ff']), [0x1b, 0x44, 8, 16, 255, 0]);
        for (final positions in ['10 08', '08 08', '00 01', '01 ' * 33]) {
          expect(() => esc('ESC D').encode([positions]), throwsFormatException);
        }
        expect(esc('ESC *').encode(['33', '2', '0123456789ab']), [
          0x1b,
          0x2a,
          33,
          2,
          0,
          0x01,
          0x23,
          0x45,
          0x67,
          0x89,
          0xab,
        ]);
        expect(
          () => esc('ESC *').encode(['32', '2', 'unknown']),
          throwsFormatException,
        );
        expect(
          () => esc('ESC *').encode(['32', '2', '1234']),
          throwsFormatException,
        );
        expect(esc('ESC &').encode(['2', '65', '66', '01 7e 81 00']), [
          0x1b,
          0x26,
          2,
          65,
          66,
          1,
          0x7e,
          0x81,
          0,
        ]);
        for (final input in [
          ['2', '66', '65', '00'],
          ['3', '65', '66', '00'],
          ['2', '65', '65', '01 7e'],
          ['2', '65', '65', '00 00'],
          ['2', '65', '65', '09'],
        ]) {
          expect(() => esc('ESC &').encode(input), throwsFormatException);
        }
        expect(esc('FS ?').encode(['236', '128']), [0x1c, 0x3f, 0xec, 0x80]);
        expect(() => esc('FS ?').encode(['236', '127']), throwsFormatException);
        expect(
          () => esc('FS 2').encode(['254', '161', '00 ' * 60]),
          throwsFormatException,
        );
      },
    );

    test(
      'realtime recovery, shutdown and status preserve their fixed bytes',
      () {
        final powerOff = esc('DLE DC4 <fn=2>');
        expect(powerOff.encode([]), [0x10, 0x14, 2, 1, 8]);
        expect(powerOff.expectsReply, isTrue);
        expect(powerOff.deviceOperation, isTrue);
        final clear = esc('DLE DC4 <fn=8>');
        expect(clear.encode([]), [0x10, 0x14, 8, 1, 3, 20, 1, 6, 2, 8]);
        expect(clear.expectsReply, isTrue);
        expect(esc('DLE DC4 <fn=7>').encode(['5']), [0x10, 0x14, 7, 5]);
        expect(esc('DLE ENQ').encode(['2']), [0x10, 5, 2]);
        expect(esc('GS ( D').encode(['01 01 02 30']), [
          0x1d,
          0x28,
          0x44,
          5,
          0,
          20,
          1,
          1,
          2,
          48,
        ]);
        for (final malformed in ['01', '00 01', '01 02']) {
          expect(
            () => esc('GS ( D').encode([malformed]),
            throwsFormatException,
          );
        }
      },
    );

    test(
      'length-prefixed NV and logo commands match documented wire fields',
      () {
        expect(esc('GS ( C <fn=1>').encode(['49', '0', '65', '66', '20 fe']), [
          0x1d,
          0x28,
          0x43,
          7,
          0,
          0,
          49,
          0,
          65,
          66,
          32,
          254,
        ]);
        expect(esc('GS ( C <fn=2>').encode(['2', '0', '65', '66']), [
          0x1d,
          0x28,
          0x43,
          5,
          0,
          0,
          2,
          0,
          65,
          66,
        ]);
        expect(esc('GS ( C <fn=2>').expectsReply, isTrue);
        expect(esc('GS ( C <fn=6>').encode(['54', '0']), [
          0x1d,
          0x28,
          0x43,
          6,
          0,
          0,
          54,
          0,
          67,
          76,
          82,
        ]);
        expect(
          () => esc('GS ( C <fn=1>').encode(['1', '0', '65', '66', 'ff']),
          throwsFormatException,
        );
        expect(esc('FS ( E <fn=60>').encode(['49']), [
          0x1c,
          0x28,
          0x45,
          6,
          0,
          60,
          2,
          49,
          67,
          76,
          82,
        ]);
        expect(esc('FS ( E <fn=64>').encode(['30 31 41 31']), [
          0x1c,
          0x28,
          0x45,
          6,
          0,
          64,
          2,
          48,
          49,
          65,
          49,
        ]);
        expect(
          esc('FS ( E <fn=64>').encode(['41 30']),
          [0x1c, 0x28, 0x45, 4, 0, 64, 2, 65, 48],
        );
        expect(
          () => esc('FS ( E <fn=64>').encode(['41 32']),
          throwsFormatException,
        );
        expect(esc('FS ( L <fn=34>').encode(['80']), [
          0x1c,
          0x28,
          0x4c,
          2,
          0,
          34,
          80,
        ]);
      },
    );
  });

  test('Zebra SGD settings use their own lower-case getter commands', () {
    final counts = <int>[];
    for (final protocol in [KoiCommandProtocol.zpl, KoiCommandProtocol.cpcl]) {
      final forms = KoiNativeCommandCatalog.forZebraSgd(protocol);
      final settings = forms.where((form) => form.id.startsWith('getvar '));
      counts.add(settings.length);
      expect(
        forms.map((setting) => setting.id).toSet(),
        hasLength(forms.length),
      );
      expect(
        KoiNativeCommandCatalog.forProtocol(protocol).map((item) => item.id),
        isNot(contains('getvar device.languages')),
      );
      for (final setting in settings) {
        expect(setting.protocol, protocol);
        expect(setting.deviceOperation, isTrue);
        expect(setting.expectsReply, isTrue);
        final name = setting.id.substring('getvar '.length);
        if (name == 'device.user_vars.*') {
          expect(
            setting.encode(['John.Doe']),
            ascii.encode('! U1 getvar "device.user_vars.john_doe"\r\n'),
          );
        } else {
          expect(setting.encode([]), ascii.encode('! U1 getvar "$name"\r\n'));
        }
      }
      final ids = settings.map((setting) => setting.id);
      expect(
        ids,
        containsAll([
          'getvar device.languages',
          'getvar internal_wired.ip.addr',
          'getvar mqtt.conn2.server_address',
          'getvar wep.key_format',
        ]),
      );
      expect(ids, isNot(contains('getvar device.reset')));
    }
    expect(counts.first, counts.last);
    expect(
      KoiNativeCommandCatalog.forZebraSgd(KoiCommandProtocol.tspl),
      isEmpty,
    );
  });

  KoiNativeCommand sgdForm(String id) =>
      KoiNativeCommandCatalog.forZebraSgd(KoiCommandProtocol.zpl)
          .singleWhere((form) => form.id == id);

  test(
    'Zebra SGD mutations expose valid examples in either editor protocol',
    () {
      for (final protocol in [
        KoiCommandProtocol.zpl,
        KoiCommandProtocol.cpcl,
      ]) {
        final forms = KoiNativeCommandCatalog.forZebraSgd(protocol);
        final setters = forms.where((form) => form.id.startsWith('setvar '));
        final actions = forms.where((form) => form.id.startsWith('do '));
        expect(setters, hasLength(592));
        expect(actions, hasLength(50));
        for (final form in [...setters, ...actions]) {
          final arguments = [
            for (final argument in form.arguments) argument.example,
          ];
          final (operation, attribute) = (
            form.id.split(' ')[0],
            form.id.split(' ')[1],
          );
          final wireAttribute = attribute == 'device.user_vars.*'
              ? 'device.user_vars.user_var'
              : attribute;
          final bytes = ascii.decode(form.encode(arguments));
          expect(
            bytes,
            startsWith('! U1 $operation "$wireAttribute"'),
            reason: form.id,
          );
          expect(bytes, endsWith('\r\n'), reason: form.id);
          expect(bytes.split('\r\n'), hasLength(2), reason: form.id);
          expect(form.protocol, protocol);
          expect(form.deviceOperation, isTrue);
          expect(
            () => form.encode([...arguments, 'extra']),
            throwsFormatException,
          );
        }
      }
    },
  );

  test(
    'Zebra SGD distinguishes absent, literal empty, and supplied values',
    () {
      expect(
        sgdForm('do device.print_2key').encode([]),
        ascii.encode('! U1 do "device.print_2key"\r\n'),
      );
      expect(
        sgdForm('setvar device.reset').encode([]),
        ascii.encode('! U1 setvar "device.reset" ""\r\n'),
      );
      expect(
        sgdForm('setvar device.location').encode(['']),
        ascii.encode('! U1 setvar "device.location" ""\r\n'),
      );
      expect(
        sgdForm('setvar device.location').encode(['Desk 1']),
        ascii.encode('! U1 setvar "device.location" "Desk 1"\r\n'),
      );

      final list = sgdForm('do file.dir');
      expect(list.expectsReply, isTrue);
      expect(list.encode(['E:']), ascii.encode('! U1 do "file.dir" "E:"\r\n'));
      expect(() => list.encode(['E:LABEL.ZPL']), throwsFormatException);
      expect(sgdForm('setvar file.type').expectsReply, isTrue);
      expect(
        () => sgdForm('do file.delete').encode(['LABEL.ZPL']),
        throwsFormatException,
      );
    },
  );

  test(
    'Zebra SGD typed inputs enforce choices, ranges, and escaped delimiters',
    () {
      final tone = sgdForm('setvar print.tone');
      expect(
        tone.encode(['+2.1']),
        ascii.encode('! U1 setvar "print.tone" "+2.1"\r\n'),
      );
      expect(() => tone.encode(['-30.1']), throwsFormatException);
      expect(() => tone.encode(['6.25']), throwsFormatException);
      final speed = sgdForm('setvar media.speed');
      expect(
        speed.encode(['up']),
        ascii.encode('! U1 setvar "media.speed" "up"\r\n'),
      );
      expect(() => speed.encode(['99']), throwsFormatException);
      final cut = sgdForm('setvar media.present.cut_amount');
      expect(
        cut.encode(['37']),
        ascii.encode('! U1 setvar "media.present.cut_amount" "37"\r\n'),
      );
      expect(() => cut.encode(['5']), throwsFormatException);
      final parity = sgdForm('setvar comm.parity');
      expect(
        parity.encode(['E']),
        ascii.encode('! U1 setvar "comm.parity" "E"\r\n'),
      );
      expect(() => parity.encode(['v']), throwsFormatException);
      final address = sgdForm('setvar ip.addr');
      expect(
        address.encode(['192.0.2.31']),
        ascii.encode('! U1 setvar "ip.addr" "192.0.2.31"\r\n'),
      );
      expect(() => address.encode(['192.0.2.300']), throwsFormatException);

      final delimiter = sgdForm('setvar capture.channel1.delimiter');
      expect(
        delimiter.encode([r'end\015\012\000']),
        ascii.encode(
          r'! U1 setvar "capture.channel1.delimiter" "end\015\012\000"'
          '\r\n',
        ),
      );
      expect(() => delimiter.encode([r'\012' * 65]), throwsFormatException);
      expect(() => delimiter.encode([r'\400']), throwsFormatException);
      expect(() => delimiter.encode([r'\x22']), throwsFormatException);
      expect(
        () =>
            sgdForm('setvar device.location')
                .encode(['"\r\n! U1 do "power.shutdown"']),
        throwsFormatException,
      );
    },
  );

  test(
    'Zebra SGD validates calendar dates, network masks and alert fields',
    () {
      final date = sgdForm('setvar rtc.date');
      expect(
        date.encode(['02-29-2024']),
        ascii.encode('! U1 setvar "rtc.date" "02-29-2024"\r\n'),
      );
      expect(() => date.encode(['02-29-2025']), throwsFormatException);
      expect(() => date.encode(['2025-02-28']), throwsFormatException);
      expect(
        () => sgdForm('setvar rtc.time').encode(['24:00:01']),
        throwsFormatException,
      );
      final password = sgdForm('setvar display.password.current');
      expect(
        password.encode(['0007']),
        ascii.encode('! U1 setvar "display.password.current" "0007"\r\n'),
      );
      expect(() => password.encode(['7']), throwsFormatException);
      final mask = sgdForm('setvar internal_wired.ip.netmask');
      expect(
        mask.encode(['255.255.248.0']),
        ascii.encode(
          '! U1 setvar "internal_wired.ip.netmask" "255.255.248.0"\r\n',
        ),
      );
      expect(() => mask.encode(['255.0.255.0']), throwsFormatException);

      final add = sgdForm('do alerts.add');
      const serialAlert = 'PAPER OUT,SERIAL,Y,N,,0,,';
      expect(
        add.encode([serialAlert]),
        ascii.encode('! U1 do "alerts.add" "$serialAlert"\r\n'),
      );
      const trackSetting = 'SGD SET,TCP,Y,N,192.0.2.10,9200,N,media.speed';
      expect(
        add.encode([trackSetting]),
        ascii.encode('! U1 do "alerts.add" "$trackSetting"\r\n'),
      );
      expect(
        () => add.encode(['SGD SET,SERIAL,Y,N,,0,,']),
        throwsFormatException,
      );
      expect(
        () => add.encode(['PAPER OUT,TCP,Y,N,192.0.2.10,65536']),
        throwsFormatException,
      );
      expect(
        () => add.encode(['PAPER OUT,SERIAL,Y,FALSE']),
        throwsFormatException,
      );
    },
  );

  test('TSPL file downloads preserve case and count only payload bytes', () {
    const protocol = KoiCommandProtocol.tspl;
    expect(
      _command(protocol, 'DOWNLOAD').encode(['Label.BAS']),
      ascii.encode('DOWNLOAD "Label.BAS"\r\n'),
    );
    expect(
      _command(protocol, 'DOWNLOAD F').encode(['Label.BAS']),
      ascii.encode('DOWNLOAD F,"Label.BAS"\r\n'),
    );
    expect(
      _command(
        protocol,
        'DOWNLOAD DATA E',
      ).encode(['sample.pcx', '00 FF 0D 0A']),
      [
        ...ascii.encode('DOWNLOAD E,"sample.pcx",4,'),
        0,
        255,
        13,
        10,
      ],
    );
    expect(
      _command(protocol, 'DOWNLOAD DATA').encode(['EMPTY', '']),
      ascii.encode('DOWNLOAD "EMPTY",0,'),
    );
    expect(
      _command(protocol, 'KILL F').encode(['*.PCX']),
      ascii.encode('KILL F,"*.PCX"\r\n'),
    );
    expect(
      _command(protocol, 'RUN').encode(['Label']),
      ascii.encode('RUN "Label"\r\n'),
    );
    expect(_command(protocol, 'FILES').expectsReply, isTrue);
    expect(_command(protocol, 'MOVE').encode([]), ascii.encode('MOVE\r\n'));
    expect(_command(protocol, 'EOP').encode([]), ascii.encode('EOP\r\n'));
    expect(
      () => _command(protocol, 'DOWNLOAD').encode(['Overlength.BAS']),
      throwsFormatException,
    );
    expect(
      () => _command(protocol, 'DOWNLOAD').encode(['Label.bas']),
      throwsFormatException,
    );
    expect(
      () => _command(protocol, 'DOWNLOAD DATA').encode(['sample.pcx', 'F']),
      throwsFormatException,
    );
    expect(
      () => _command(protocol, 'KILL').encode(['unsafe"name']),
      throwsFormatException,
    );
  });

  test('TSPL driver bitmap commands preserve fixed-width decimal framing', () {
    const protocol = KoiCommandProtocol.tspl;
    final bitmap = _command(protocol, '!B');
    expect(bitmap.encode(['80 00 FF']), [
      ...ascii.encode('!B003'),
      0x80,
      0,
      0xff,
    ]);
    expect(_command(protocol, '!J').encode(['100']), ascii.encode('!J0100'));
    expect(_command(protocol, '!N').encode(['2']), ascii.encode('!N002'));
    expect(() => bitmap.encode(['00' * 1000]), throwsFormatException);
    expect(
      () => _command(protocol, '!J').encode(['10000']),
      throwsFormatException,
    );
    expect(
      () => _command(protocol, '!N').encode(['1000']),
      throwsFormatException,
    );
  });

  test('TSPL graphics validate bitmap size and preserve parameter order', () {
    const protocol = KoiCommandProtocol.tspl;
    final bitmap = _command(protocol, 'BITMAP');
    expect(bitmap.encode(['10', '20', '2', '2', '1', '80 00 FF 0A']), [
      ...ascii.encode('BITMAP 10,20,2,2,1,'),
      0x80,
      0,
      0xff,
      0x0a,
      0x0d,
      0x0a,
    ]);
    expect(
      () => bitmap.encode(['10', '20', '2', '2', '1', '80 00 FF']),
      throwsFormatException,
    );
    expect(
      _command(
        protocol,
        'PUTBMP BPP CONTRAST',
      ).encode(['10', '20', 'Logo.BMP', '8', '90']),
      ascii.encode('PUTBMP 10,20,"Logo.BMP",8,90\r\n'),
    );
    expect(
      _command(protocol, 'PUTPNG').encode(['10', '20', 'logo.png']),
      ascii.encode('PUTPNG 10,20,"logo.png"\r\n'),
    );
    expect(
      _command(protocol, 'CIRCLE').encode(['10', '20', '60', '2']),
      ascii.encode('CIRCLE 10,20,60,2\r\n'),
    );
    expect(
      _command(
        protocol,
        'BOX RADIUS',
      ).encode(['10', '20', '70', '80', '1', '4']),
      ascii.encode('BOX 10,20,70,80,1,4\r\n'),
    );
    expect(
      () => _command(protocol, 'BOX').encode(['10', '20', '9', '80', '1']),
      throwsFormatException,
    );
    expect(
      _command(protocol, 'DIAGONAL').encode(['10', '80', '70', '20', '4']),
      ascii.encode('DIAGONAL 10,80,70,20,4\r\n'),
    );
  });

  test(
    'CPCL native PDF417 retains vertical alias, dimensions and binary payload',
    () {
      const protocol = KoiCommandProtocol.cpcl;
      final pdf417 = _command(protocol, 'VBARCODE PDF-417');
      expect(
        pdf417.encode([
          '2.5',
          '5',
          '3',
          '7',
          '5',
          '0',
          '2',
          'B1',
          '41 0D 0A FF',
        ]),
        [
          ...ascii.encode(
            'VBARCODE PDF-417 2.5 5 XD 3 YD 7 C 5 R 0 S 2 B1\r\n',
          ),
          0x41,
          13,
          10,
          0xff,
          ...ascii.encode('\r\nENDPDF\r\n'),
        ],
      );
      const digits = '31 32 33 34 35 36 37 38 39 30';
      expect(
        pdf417.encode(['0', '0', '2', '6', '4', '3', '1', 'B0', digits]),
        isNotEmpty,
      );
      expect(
        () => pdf417.encode(['0', '0', '2', '6', '4', '3', '1', 'B1', digits]),
        throwsFormatException,
      );
      expect(
        () => pdf417.encode(['0', '0', '2', '6', '4', '3', '1', 'B0', '41 00']),
        throwsFormatException,
      );
      expect(
        () => pdf417.encode([
          '0',
          '0',
          '2',
          '6',
          '4',
          '3',
          '1',
          'B0',
          '41 0D 0A 45 4E 44 50 44 46',
        ]),
        throwsFormatException,
      );
    },
  );

  test(
    'CPCL PDF417 accepts all combinations of the six optional parameters',
    () {
      const options = [
        ('3', ' XD 3'),
        ('7', ' YD 7'),
        ('5', ' C 5'),
        ('53', ' R 53'),
        ('2', ' S 2'),
        ('B1', ' B1'),
      ];
      for (final verb in ['BARCODE', 'VBARCODE', 'B', 'VB']) {
        final form = _command(KoiCommandProtocol.cpcl, '$verb PDF-417');
        for (var mask = 0; mask < (1 << options.length); mask++) {
          final expected = StringBuffer('$verb PDF-417 40 40');
          final values = ['40', '40'];
          for (final (index, (value, wire)) in options.indexed) {
            final supplied = (mask & (1 << index)) != 0;
            values.add(supplied ? value : '');
            if (supplied) expected.write(wire);
          }
          expected.write('\r\nABC\r\nENDPDF\r\n');
          expect(
            form.encode([...values, '41 42 43']),
            ascii.encode('$expected'),
            reason: '$verb PDF-417 mask $mask',
          );
        }
      }
    },
  );

  test(
    'CPCL QR emits only the supplied model and unit-width parameters',
    () {
      const protocol = KoiCommandProtocol.cpcl;
      for (final verb in ['BARCODE', 'VBARCODE', 'B', 'VB']) {
        for (final (suffix, input, config) in [
          ('', 'ABC', 'MA,ABC'),
          (' BYTES', '41 42 43', 'MA,ABC'),
          (' MANUAL', 'N 012', 'MM,N012'),
        ]) {
          final form = _command(protocol, '$verb QR$suffix');
          for (final model in ['', '1']) {
            for (final width in ['', '4']) {
              final wireModel = model.isEmpty ? '' : ' M 1';
              final wireWidth = width.isEmpty ? '' : ' U 4';
              expect(
                form.encode([
                  '40',
                  '40',
                  model,
                  width,
                  'M',
                  '',
                  '1',
                  '1',
                  '00',
                  input,
                ]),
                ascii.encode(
                  '$verb QR 40 40$wireModel$wireWidth\r\n$config\r\nENDQR\r\n',
                ),
              );
            }
          }
        }
      }
      final form = _command(protocol, 'B QR');
      final data = '1' * 1500;
      final fields = ['', 'L', '', '1', '1', '00', data];
      expect(form.encode(['40', '40', '', ...fields]), isNotEmpty);
      expect(
        () => form.encode(['40', '40', '1', ...fields]),
        throwsFormatException,
      );
    },
  );

  test(
    'CPCL native QR emits exact manual and structured-append sequence bytes',
    () {
      const protocol = KoiCommandProtocol.cpcl;
      final basic = _command(protocol, 'BARCODE QR');
      expect(
        basic.encode(['10', '25', '2', '6', 'L', '', '1', '1', '00', 'SAMPLE']),
        ascii.encode('BARCODE QR 10 25 M 2 U 6\r\nLA,SAMPLE\r\nENDQR\r\n'),
      );
      final manual = _command(protocol, 'VB QR MANUAL');
      const header = ['33', '14', '2', '2', 'Q', '4', '2', '3', 'ab'];
      expect(
        manual.encode([...header, 'N 012\r\nA HELLO\r\nB 2C FF\r\nK 81 40']),
        [
          ...ascii.encode(
            'VB QR 33 14 M 2 U 2\r\nD0203AB,Q4M,N012,AHELLO,B0002',
          ),
          0x2c,
          0xff,
          ...ascii.encode(',K'),
          0x81,
          0x40,
          ...ascii.encode('\r\nENDQR\r\n'),
        ],
      );
      expect(() => manual.encode([...header, 'N 12a']), throwsFormatException);
      expect(() => manual.encode([...header, 'A abc']), throwsFormatException);
      expect(() => manual.encode([...header, 'B 00']), throwsFormatException);
      expect(
        () => manual.encode([...header, 'K 81 7F']),
        throwsFormatException,
      );
      expect(
        () => manual.encode([...header, 'B ${'FF' * 1662}']),
        throwsFormatException,
      );
      expect(
        () => basic.encode([
          '10',
          '25',
          '2',
          '6',
          'L',
          '',
          '3',
          '2',
          '00',
          'SAMPLE',
        ]),
        throwsFormatException,
      );
      expect(_command(protocol, 'ENDQR').encode([]), ascii.encode('ENDQR\r\n'));
      expect(
        _command(protocol, 'ENDPDF').encode([]),
        ascii.encode('ENDPDF\r\n'),
      );
    },
  );

  test('CPCL QR enforces version and correction capacity for both models', () {
    const protocol = KoiCommandProtocol.cpcl;
    final automatic = _command(protocol, 'BARCODE QR');
    const model1 = ['0', '0', '1', '2', 'H', '', '1', '1', '00'];
    expect(automatic.encode([...model1, 'a' * 207]), isNotEmpty);
    expect(
      () => automatic.encode([...model1, 'a' * 208]),
      throwsFormatException,
    );
    final manual = _command(protocol, 'BARCODE QR MANUAL');
    expect(manual.encode([...model1, 'B ${'41' * 207}']), isNotEmpty);
    expect(
      () => manual.encode([...model1, 'B ${'41' * 208}']),
      throwsFormatException,
    );
    const model2 = ['0', '0', '2', '2', 'H', '', '1', '1', '00'];
    expect(automatic.encode([...model2, 'a' * 1273]), isNotEmpty);
    expect(
      () => automatic.encode([...model2, 'a' * 1274]),
      throwsFormatException,
    );
  });

  test('CPCL minimal QR example can omit the automatic mode byte', () {
    const protocol = KoiCommandProtocol.cpcl;
    final text = _command(protocol, 'B QR');
    const fields = ['50', '25', '', '', 'L', '', '1', '1', '00'];
    expect(
      text.encode([...fields, 'Basic QR Code', '']),
      ascii.encode('B QR 50 25\r\nL,Basic QR Code\r\nENDQR\r\n'),
    );
    expect(
      text.encode([...fields, 'Basic QR Code']),
      ascii.encode('B QR 50 25\r\nLA,Basic QR Code\r\nENDQR\r\n'),
    );
    final binary = _command(protocol, 'VB QR BYTES');
    expect(binary.encode([...fields, '81 40', '']), [
      ...ascii.encode('VB QR 50 25\r\nL,'),
      0x81,
      0x40,
      ...ascii.encode('\r\nENDQR\r\n'),
    ]);
    expect(
      () => text.encode([...fields, 'Basic QR Code', 'M']),
      throwsFormatException,
    );
  });

  test('CPCL and TSPL count actual mixed-content QR segment boundaries', () {
    final cpcl = _command(KoiCommandProtocol.cpcl, 'B QR');
    final tspl = _command(KoiCommandProtocol.tspl, 'QRCODE');
    const cpclFields = ['0', '0', '2', '2', 'H', '', '1', '1', '00'];
    const tsplFields = ['0', '0', 'H', '2', '0', '0', '2', '', '0'];
    // Isolated digits cannot reduce the all-alphanumeric bit cost. At
    // 1852 characters, the alphanumeric header and payload use 10203 bits.
    final alternating = 'A1' * 926;
    expect(cpcl.encode([...cpclFields, alternating]), isNotEmpty);
    expect(tspl.encode([...tsplFields, alternating]), isNotEmpty);
    expect(
      () => cpcl.encode([...cpclFields, '${alternating}A']),
      throwsFormatException,
    );
    expect(
      () => tspl.encode([...tsplFields, '${alternating}A']),
      throwsFormatException,
    );

    // A long numeric run saves enough bits to justify a separate segment.
    final split = 'A1' * 250 + '0' * 2100;
    expect(cpcl.encode([...cpclFields, split]), isNotEmpty);
    expect(tspl.encode([...tsplFields, split]), isNotEmpty);

    // Each Shift-JIS pair starts a Kanji segment and each following lowercase
    // letter needs a byte segment. A repeated pair costs 57 bits, not 21.
    final kanji = _command(KoiCommandProtocol.cpcl, 'B QR BYTES');
    expect(kanji.encode([...cpclFields, '81 40 61 ' * 179]), isNotEmpty);
    expect(
      () => kanji.encode([...cpclFields, '81 40 61 ' * 180]),
      throwsFormatException,
    );
  });

  test('CPCL utility and escape requests preserve native framing', () {
    const protocol = KoiCommandProtocol.cpcl;
    for (final (selector, reply) in const [
      ('h', true),
      ('i', true),
      ('v', true),
      ('I', true),
      ('JRU', true),
      ('N', false),
      ('p', false),
      ('V', false),
    ]) {
      final form = _command(protocol, '<ESC>$selector');
      expect(form.encode([]), [0x1b, ...ascii.encode(selector)]);
      expect(form.deviceOperation, isTrue);
      expect(form.expectsReply, reply);
    }
    for (final command in ['AUTOCAL', 'NAME', 'VERSION', 'MAX-LABEL-HEIGHT']) {
      final form = _command(protocol, '! U1 $command');
      expect(form.encode([]), ascii.encode('! U1 $command\r\n'));
      expect(form.expectsReply, isTrue);
    }
    expect(
      _command(protocol, 'BAUD').encode(['115200']),
      ascii.encode('BAUD 115200\r\n'),
    );
    expect(
      () => _command(protocol, 'BAUD').encode(['9600']),
      throwsFormatException,
    );
    expect(
      () => _command(protocol, 'SPEED').encode(['6']),
      throwsFormatException,
    );
  });

  test('CPCL geometry uses the selected-unit decimal syntax', () {
    const protocol = KoiCommandProtocol.cpcl;
    final box = _command(protocol, 'BOX');
    expect(
      box.encode(['20', '.56', '32.5', '68.75', '0.625']),
      ascii.encode('BOX 20 .56 32.5 68.75 0.625\r\n'),
    );
    expect(_command(protocol, 'PW').encode(['0']), ascii.encode('PW 0\r\n'));
    expect(
      _command(protocol, 'PREFEED').encode(['-1.125']),
      ascii.encode('PREFEED -1.125\r\n'),
    );
    for (final malformed in [
      '0.00001',
      '1e2',
      '0x10',
      '12\r\n',
      '65535.0001',
    ]) {
      expect(
        () => box.encode([malformed, '0', '32', '68', '1']),
        throwsFormatException,
      );
    }
  });

  test(
    'CPCL primary and secondary status flags and label count are independent',
    () {
      final primary = KoiCpclStatusReply.tryDecodePrimary([0xf9]);
      expect(primary?.busy, isTrue);
      expect(primary?.paperOut, isFalse);
      expect(primary?.batteryLow, isTrue);
      expect(primary?.resetPending, isTrue);
      expect(primary?.motorReversed, isTrue);
      expect(primary?.contrast, 3);
      final secondary = KoiCpclStatusReply.tryDecodeSecondary([0xf0]);
      expect(secondary?.paperJammed, isTrue);
      expect(secondary?.labelPresent, isTrue);
      expect(secondary?.paperOut, isTrue);
      expect(secondary?.noRibbon, isTrue);
      expect(KoiCpclStatusReply.tryDecodeSecondary([0x91]), isNull);
      expect(KoiCpclStatusReply.tryDecodePrimary([0, 1]), isNull);
      expect(KoiCpclStatusReply.tryDecodeLabelCount([3, 249]), 1017);
      expect(KoiCpclStatusReply.tryDecodeLabelCount([256, 1]), isNull);
    },
  );

  test(
    'ZPL label controls and device queries preserve their native delimiters',
    () {
      const protocol = KoiCommandProtocol.zpl;
      expect(_command(protocol, '^FW').encode(['R', '']), ascii.encode('^FWR'));
      expect(
        _command(protocol, '^FW').encode(['I', '1']),
        ascii.encode('^FWI,1'),
      );
      expect(
        _command(protocol, '^PQ').encode(['50', '10', '1', 'Y', 'Y']),
        ascii.encode('^PQ50,10,1,Y,Y'),
      );
      expect(
        () => _command(protocol, '^LT').encode(['-241']),
        throwsFormatException,
      );
      expect(
        _command(protocol, '^LS').encode(['-9999']),
        ascii.encode('^LS-9999'),
      );

      final comment = _command(protocol, '^FX');
      expect(comment.encode(['Proof 1']), ascii.encode('^FXProof 1^FS'));
      expect(() => comment.encode(['^XA']), throwsFormatException);
      expect(() => comment.encode(['~JR']), throwsFormatException);

      for (final id in ['^HH', '^HT', '~HB', '~HD', '~HI', '~HM', '~HU']) {
        final query = _command(protocol, id);
        expect(query.deviceOperation, isTrue);
        expect(query.expectsReply, isTrue);
        expect(query.encode([]), ascii.encode(id));
      }
      for (final id in ['~JA', '~JP', '~JX']) {
        final cancel = _command(protocol, id);
        expect(cancel.deviceOperation, isTrue);
        expect(cancel.expectsReply, isFalse);
        expect(cancel.encode([]), ascii.encode(id));
      }
      expect(_command(protocol, '^JU').encode(['S']), ascii.encode('^JUS'));
    },
  );

  test('TSPL immediate commands emit only their documented three bytes', () {
    const replies = ['@', 'A', 'C', 'F', 'I', 'T'];
    const protocol = KoiCommandProtocol.tspl;
    for (final selector in '?CDOPQRSF.'.split('')) {
      final form = _command(protocol, '<ESC>!$selector');
      expect(form.encode([]), [0x1b, ...ascii.encode('!$selector')]);
      expect(form.expectsReply, ['?', 'S'].contains(selector));
      expect(form.deviceOperation, isTrue);
    }
    for (final selector in '@ACDEFIT'.split('')) {
      final form = _command(protocol, '~!$selector');
      expect(form.encode([]), ascii.encode('~!$selector'));
      expect(form.expectsReply, replies.contains(selector));
      expect(form.deviceOperation, isTrue);
    }
  });

  test('TSPL extended status keeps simultaneous media and mechanism bits', () {
    const reply = [0x02, 0x45, 0x43, 0x49, 0x62, 0x03, 0x0d, 0x0a];
    final status = KoiTsplExtendedStatus.tryDecode(reply);
    expect(status?.activity, KoiTsplPrinterActivity.error);
    expect(status?.paperLow, isTrue);
    expect(status?.ribbonLow, isTrue);
    expect(status?.printheadOverheated, isTrue);
    expect(status?.cutterJammed, isTrue);
    expect(status?.paperJammed, isTrue);
    expect(status?.printheadOpen, isTrue);
    expect(status?.paperEmpty, isFalse);
    expect(status?.ribbonJammed, isFalse);
    for (final input in [
      [...reply, 0],
      reply.take(7).toList(),
      [0x02, 0x7f, ...reply.skip(2)],
      [...reply.take(4), 0xa0, ...reply.skip(5)],
    ]) {
      expect(KoiTsplExtendedStatus.tryDecode(input), isNull);
    }
  });

  test(
    'ESC/POS decodes complete symbol size replies for all seven families',
    () {
      const identifiers = [0x2f, 0x36, 0x37, 0x4f, 0x50, 0x58, 0x59];
      for (final (index, family) in KoiEscPosSymbolFamily.values.indexed) {
        final input = [
          0x37,
          identifiers[index],
          ...ascii.encode('96\x1f234\x1f1\x1f0'),
          0,
        ];
        final size = KoiEscPosSymbolSize.tryDecode(
          input,
          expectedFamily: family,
        );
        expect(size?.family, family);
        expect(size?.width, 96);
        expect(size?.height, 234);
        expect(size?.printable, isTrue);
        expect(
          KoiEscPosSymbolSize.tryDecode(
            input,
            expectedFamily:
                KoiEscPosSymbolFamily.values[(index + 1) % identifiers.length],
          ),
          isNull,
        );
      }
      final noSymbol = ascii.encode(
        '76'
        '0\x1f0\x1f1\x1f1\x00',
      );
      expect(KoiEscPosSymbolSize.tryDecode(noSymbol)?.printable, isFalse);
      for (final input in [
        noSymbol.sublist(0, noSymbol.length - 1),
        [...noSymbol, 0],
        [0x37, 0x36, ...ascii.encode('96\x1f234\x1f0\x1f0\x00')],
        [0x37, 0x36, ...ascii.encode('96\x1f234\x1f1\x1f0\n\x00')],
        [0x37, 0x36, ...ascii.encode('96\x1f234\x1f1\x1f'), 255, 0],
      ]) {
        expect(KoiEscPosSymbolSize.tryDecode(input), isNull);
      }
    },
  );

  test('Epson graphics encode every indexed function and its fixed tokens', () {
    const protocol = KoiCommandProtocol.escPos;
    const functions = [
      48,
      49,
      50,
      51,
      52,
      64,
      65,
      66,
      67,
      68,
      69,
      80,
      81,
      82,
      83,
      84,
      85,
      112,
      113,
    ];
    const extended = [67, 68, 83, 84, 112, 113];
    for (final fn in functions) {
      for (final isExtended
          in extended.contains(fn) ? [false, true] : [false]) {
        final form = _command(
          protocol,
          'GS ${isExtended ? '8' : '('} L <fn=$fn>',
        );
        final bytes = form.encode([
          for (final argument in form.arguments) argument.example,
        ]);
        final bodyStart = isExtended ? 7 : 5;
        expect(bytes.take(bodyStart), [
          0x1d,
          if (isExtended) 0x38 else 0x28,
          0x4c,
          bytes.length - bodyStart,
          0,
          if (isExtended) ...[0, 0],
        ]);
        expect(bytes.skip(bodyStart).take(2), [48, fn]);
        expect(form.expectsReply, [48, 51, 52, 64, 80].contains(fn));
      }
    }
    expect(_command(protocol, 'GS ( L <fn=64>').encode([]), [
      0x1d,
      0x28,
      0x4c,
      4,
      0,
      48,
      64,
      75,
      67,
    ]);
    expect(_command(protocol, 'GS ( L <fn=81>').encode([]), [
      0x1d,
      0x28,
      0x4c,
      5,
      0,
      48,
      81,
      67,
      76,
      82,
    ]);
    final density = _command(protocol, 'GS ( L <fn=49>');
    expect(density.encode(['51', '51']).skip(5), [48, 49, 51, 51]);
    expect(() => density.encode(['51', '50']), throwsFormatException);
  });

  test(
    'Epson graphics reply codecs validate capacity and key block framing',
    () {
      for (final (index, kind)
          in KoiEscPosGraphicsCapacityKind.values.indexed) {
        final reply = [0x37, 0x30 + index, ...ascii.encode('1024'), 0];
        final capacity = KoiEscPosGraphicsCapacity.tryDecode(reply);
        expect(capacity?.kind, kind);
        expect(capacity?.bytes, 1024);
        expect(KoiEscPosGraphicsCapacity.tryDecode([...reply, 0]), isNull);
      }
      expect(
        KoiEscPosGraphicsCapacity.tryDecode([0x37, 0x32, 0x40, 0]),
        isNull,
      );

      final nv = KoiEscPosGraphicsKeyBlock.tryDecode(
        ascii.encode('7rAAB C\x00'),
      );
      expect(nv?.nonvolatile, isTrue);
      expect(nv?.hasMore, isTrue);
      expect(nv?.keys, ['AB', ' C']);
      final download = KoiEscPosGraphicsKeyBlock.tryDecode(
        ascii.encode('7s@\x00'),
      );
      expect(download?.nonvolatile, isFalse);
      expect(download?.hasMore, isFalse);
      expect(download?.keys, isEmpty);
      for (final reply in [
        '7sA\x00',
        '7r@A\x00',
        '7r@A\x1f\x00',
        '7rBAB\x00',
      ]) {
        expect(
          KoiEscPosGraphicsKeyBlock.tryDecode(ascii.encode(reply)),
          isNull,
        );
      }
      const protocol = KoiCommandProtocol.escPos;
      expect(_command(protocol, 'ACK').encode([]), [0x06]);
      expect(_command(protocol, 'NAK').encode([]), [0x15]);
      expect(_command(protocol, 'CAN').encode([]), [0x18]);
    },
  );

  test(
    'Epson graphics validate orientation, color planes and long frame lengths',
    () {
      const protocol = KoiCommandProtocol.escPos;
      final row = _command(protocol, 'GS ( L <fn=112>');
      final column = _command(protocol, 'GS ( L <fn=113>');
      expect(
        row
            .encode(['48', '1', '2', '49', '1', '9', '80 ' * 9])
            .skip(5)
            .take(10),
        [48, 112, 48, 1, 2, 49, 1, 0, 9, 0],
      );
      expect(column.encode(['1', '2', '49', '1', '9', '80 80']).skip(5), [
        48,
        113,
        48,
        1,
        2,
        49,
        1,
        0,
        9,
        0,
        128,
        128,
      ]);
      expect(
        () => column.encode(['1', '2', '49', '1', '9', '80 ' * 9]),
        throwsFormatException,
      );

      final nv = _command(protocol, 'GS ( L <fn=67>');
      expect(
        nv.encode(['52', '65', '66', '2', '1', '1', '31 80 34 00']).skip(5),
        [48, 67, 52, 65, 66, 2, 1, 0, 1, 0, 49, 128, 52, 0],
      );
      expect(
        () => nv.encode(['52', '65', '66', '2', '1', '1', '31 80 31 FF']),
        throwsFormatException,
      );
      expect(
        () => nv.encode(['52', '65', '66', '2', '1', '1', '31 80 34']),
        throwsFormatException,
      );

      final long = _command(protocol, 'GS 8 L <fn=112>');
      final large = ['48', '1', '1', '49', '8192', '64', '80' * 65536];
      expect(() => row.encode(large), throwsFormatException);
      final bytes = long.encode(large);
      expect(bytes.take(7), [0x1d, 0x38, 0x4c, 10, 0, 1, 0]);
      expect(bytes.length, 65553);
      expect(bytes.last, 128);
    },
  );

  test(
    'ESC/POS page mode program emits native positioning and termination',
    () {
      const protocol = KoiCommandProtocol.escPos;
      final bytes = [
        ..._command(protocol, 'ESC L').encode([]),
        ..._command(protocol, 'ESC W').encode(['6', '9', '320', '240']),
        ..._command(protocol, 'ESC T').encode(['49']),
        ..._command(protocol, r'GS \').encode(['-16']),
        ..._command(protocol, 'TEXT').encode(['A']),
        ..._command(protocol, 'FF').encode([]),
      ];
      expect(bytes, [
        0x1b,
        0x4c,
        0x1b,
        0x57,
        6,
        0,
        9,
        0,
        64,
        1,
        240,
        0,
        0x1b,
        0x54,
        49,
        0x1d,
        0x5c,
        0xf0,
        0xff,
        0x41,
        0x0c,
      ]);
      expect(
        () => _command(protocol, 'ESC W').encode(['0', '0', '0', '24']),
        throwsFormatException,
      );
    },
  );

  test('native CPCL device commands carry quoted values inside utilities', () {
    const protocol = KoiCommandProtocol.cpcl;
    final query = _command(protocol, '! U1 GETVAR');
    expect(query.expectsReply, isTrue);
    expect(
      query.encode(['device.languages']),
      ascii.encode('! U1 GETVAR "device.languages"\r\n'),
    );
    final write = _command(protocol, '! U1 SETVAR');
    expect(write.deviceOperation, isTrue);
    expect(
      write.encode(['device.languages', 'line_print']),
      ascii.encode('! U1 SETVAR "device.languages" "line_print"\r\n'),
    );
    expect(
      write.encode(['device.user_p1', 'Quote: "']),
      ascii.encode(
        r'! U1 SETVAR "device.user_p1" "Quote: \""'
        '\r\n',
      ),
    );
    for (final malformed in ['one\ntwo', r'one\two']) {
      expect(
        () => write.encode(['device.languages', malformed]),
        throwsFormatException,
      );
    }
    expect(() => query.encode(['strange name']), throwsFormatException);
  });

  test('TSPL and ZPL emit distinct command delimiters', () {
    final reference = _command(KoiCommandProtocol.tspl, 'REFERENCE');
    expect(reference.encode(['12', '48']), ascii.encode('REFERENCE 12,48\r\n'));
    final sensor = _command(KoiCommandProtocol.tspl, 'AUTODETECT');
    expect(sensor.encode([]), ascii.encode('AUTODETECT\r\n'));
    final density = _command(KoiCommandProtocol.zpl, '^MD');
    expect(density.encode(['-9']), ascii.encode('^MD-9'));
    final status = _command(KoiCommandProtocol.zpl, '~HQ');
    expect(status.encode(['ES']), KoiZplStatusQuery.queryPrinterStatus());
    expect(() => status.encode(['19']), throwsFormatException);
  });

  test('label sessions and literals follow the selected native language', () {
    const cpcl = KoiCommandProtocol.cpcl;
    expect(
      _command(cpcl, '!').encode(['0', '200', '200', '400', '1']),
      ascii.encode('! 0 200 200 400 1\r\n'),
    );
    expect(
      _command(cpcl, 'POSTFEED').encode(['-4000']),
      ascii.encode('POSTFEED -4000\r\n'),
    );
    expect(
      () => _command(cpcl, 'POSTFEED').encode(['4001']),
      throwsFormatException,
    );
    const zpl = KoiCommandProtocol.zpl;
    expect(
      _command(zpl, '^FD').encode(['^FS_~PS']),
      ascii.encode('^FH_^FD_5EFS_5F_7EPS'),
    );
  });

  test('every editor form exposes a usable example and checks arity', () {
    for (final protocol in KoiCommandProtocol.values) {
      final forms = KoiNativeCommandCatalog.forProtocol(protocol);
      expect(forms.map((form) => form.id).toSet().length, forms.length);
      for (final form in forms) {
        final values = form.arguments
            .map((argument) => argument.example)
            .toList();
        expect(form.encode(values), isNotEmpty, reason: form.id);
        expect(
          () => form.encode([...values, 'invalid']),
          throwsFormatException,
        );
      }
    }
  });

  test('all listed ESC/POS symbol functions frame their body and function', () {
    const expected = {
      48: [65, 66, 67, 68, 69, 70, 80, 81, 82],
      49: [65, 67, 69, 80, 81, 82],
      50: [65, 80, 81, 82],
      51: [67, 71, 80, 81, 82],
      52: [67, 71, 72, 80, 81, 82],
      53: [66, 67, 69, 80, 81, 82],
      54: [66, 67, 80, 81, 82],
    };
    const protocol = KoiCommandProtocol.escPos;
    final forms = KoiNativeCommandCatalog.forProtocol(protocol)
        .where((form) => form.id.startsWith('GS ( k <fn='))
        .toList();
    expect(forms, hasLength(41));
    for (final entry in expected.entries) {
      for (final fn in entry.value) {
        final reference = ((entry.key - 48) * 100 + fn).toString().padLeft(
          3,
          '0',
        );
        final command = _command(protocol, 'GS ( k <fn=$reference>');
        final bytes = command.encode([
          for (final argument in command.arguments) argument.example,
        ]);
        expect(bytes.take(3), [0x1d, 0x28, 0x6b], reason: reference);
        expect(bytes[3] + (bytes[4] << 8), bytes.length - 5, reason: reference);
        expect(bytes.skip(5).take(2), [entry.key, fn], reason: reference);
        expect(command.expectsReply, fn == 82, reason: reference);
      }
    }
    expect(_command(protocol, 'GS ( k <fn=165>').encode(['50']), [
      0x1d,
      0x28,
      0x6b,
      4,
      0,
      49,
      65,
      50,
      0,
    ]);
    expect(_command(protocol, 'GS ( k <fn=371>').encode(['264']), [
      0x1d,
      0x28,
      0x6b,
      4,
      0,
      51,
      71,
      8,
      1,
    ]);
    expect(_command(protocol, 'GS ( k <fn=682>').encode([]), [
      0x1d,
      0x28,
      0x6b,
      3,
      0,
      54,
      82,
      48,
    ]);
  });

  test('symbol payloads preserve binary bytes and encode a 16-bit length', () {
    final store = _command(KoiCommandProtocol.escPos, 'GS ( k <fn=180>');
    expect(store.arguments.single.isHexadecimal, isTrue);
    final bytes = store.encode(['00 FF\n1B ' * 86]);
    expect(bytes.take(8), [0x1d, 0x28, 0x6b, 5, 1, 49, 80, 48]);
    expect(bytes.skip(8), [
      for (var i = 0; i < 86; i++) ...[0, 255, 27],
    ]);
    for (final input in ['', 'abc', 'AB ZZ', '00' * 7090]) {
      expect(() => store.encode([input]), throwsFormatException);
    }
  });

  test('symbol forms reject invalid combinations of dependent parameters', () {
    const protocol = KoiCommandProtocol.escPos;
    for (final (function, values) in const [
      ('066', ['2']),
      ('069', ['48', '40']),
      ('069', ['49', '41']),
      ('371', ['105']),
      ('380', ['72', '41 42']),
      ('480', ['49', '67', '41 42 43']),
      ('480', ['48', '65', '3031']),
      ('566', ['1', '5']),
      ('566', ['0', '3']),
      ('666', ['1', '18', '18']),
      ('666', ['0', '10', '12']),
    ]) {
      expect(
        () => _command(protocol, 'GS ( k <fn=$function>').encode(values),
        throwsFormatException,
        reason: function,
      );
    }
    expect(_command(protocol, 'GS ( k <fn=666>').encode(['49', '8', '32']), [
      0x1d,
      0x28,
      0x6b,
      5,
      0,
      54,
      66,
      49,
      8,
      32,
    ]);
  });
}
