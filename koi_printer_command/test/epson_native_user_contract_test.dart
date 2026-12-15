import 'dart:convert';
import 'dart:typed_data';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

KoiNativeCommand _epson(String id) =>
    KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.escPos)
        .singleWhere((command) => command.id == id);

List<int> _user(int function, List<int> data) {
  final length = data.length + 1;
  return [0x1d, 0x28, 0x45, length & 255, length >> 8, function, ...data];
}

void main() {
  test(
    'FS ( E fn 64 accepts both switches independently of the event default',
    () {
      final form = _epson('FS ( E <fn=64>');
      const events = [48, 64, 65, 66, 67];
      String hex(List<int> data) =>
          data.map((n) => n.toRadixString(16).padLeft(2, '0')).join();
      for (final event in events) {
        for (var n = 0; n <= 255; n++) {
          final pair = [event, n];
          if (n == 48 || n == 49) {
            expect(form.encode([hex(pair)]), [
              28,
              40,
              69,
              4,
              0,
              64,
              2,
              ...pair,
            ]);
          } else {
            expect(() => form.encode([hex(pair)]), throwsFormatException);
          }
        }
      }
      for (var mask = 0; mask < 32; mask++) {
        final data = [
          for (var i = 0; i < events.length; i++) ...[
            events[i],
            48 + ((mask >> i) & 1),
          ],
        ];
        expect(form.encode([hex(data)]), [28, 40, 69, 12, 0, 64, 2, ...data]);
      }
      for (final data in ['4031413042304331', '4031']) {
        expect(form.encode([data]).sublist(7), [
          for (var i = 0; i < data.length; i += 2)
            int.parse(data.substring(i, i + 2), radix: 16),
        ]);
      }
      for (final data in [
        '',
        '403141',
        '40314431',
        '40314130423043323030',
        '303040304130423043303031',
      ]) {
        expect(() => form.encode([data]), throwsFormatException);
      }
    },
  );

  test(
    'malformed replies reject missing terminators, identifiers and digits',
    () {
      for (final frame in const [
        [0x37, 0x32, 0x31, 0x0a],
        [0x37, 0x33, 0x31, 0],
      ]) {
        expect(KoiEscPosGraphicsCapacity.tryDecode(frame), isNull);
      }
      for (final (kind, id) in [
        (KoiEscPosHandshake.nvGraphicsKeys, 0x72),
        (KoiEscPosHandshake.downloadGraphicsKeys, 0x73),
      ]) {
        expect(kind.moreBlocks([0x37, id, 0x40, 0]), isFalse);
        expect(kind.moreBlocks([0x37, id, 0x41, 65, 66, 0]), isTrue);
        expect(kind.moreBlocks([0x37, id, 0x42, 65, 66, 0]), isNull);
      }
      expect(
        KoiEscPosNvUserMemoryReply.tryDecode([0x37, 0x70, 0x42, 0]),
        isNull,
      );
      expect(KoiEscPosNvUserMemoryReply.tryDecode([0x37, 0x28, 0, 0]), isNull);
      expect(
        KoiEscPosNvUserMemoryReply.tryDecode([
          0x37,
          0x28,
          ...ascii.encode('123456789'),
          0,
        ]),
        isNull,
      );
      expect(
        KoiEscPosControlReply.tryDecodeProcessId([
          0x37,
          0x22,
          65,
          66,
          67,
          68,
          10,
        ]),
        isNull,
      );
      const setting = KoiEscPosSettingReplyKind.customized;
      for (final (kind, tag, key, value) in [
        (setting, 39, '0', '1'),
        (setting, 39, '1', '000000'),
        (KoiEscPosSettingReplyKind.serial, 51, '01', '9600'),
        (KoiEscPosSettingReplyKind.serial, 51, '2', '115200'),
        (KoiEscPosSettingReplyKind.usb, 82, '2', '0'),
        (KoiEscPosSettingReplyKind.usb, 82, '32', '01'),
      ]) {
        expect(
          kind.tryDecode([
            55,
            tag,
            ...ascii.encode(key),
            31,
            ...ascii.encode(value),
            0,
          ]),
          isNull,
        );
      }
      expect(
        KoiEscPosSettingReplyKind.serial.tryDecode([
          55,
          51,
          49,
          31,
          ...ascii.encode('115200'),
          0,
        ]),
        (item: 1, value: 115200),
      );
      expect(setting.tryDecode([0x37, 0x27, 0x31, 0x20, 0x31, 0]), isNull);
      expect(setting.tryDecode([0x37, 0x27, 0x31, 0x1f, 0x41, 0]), isNull);
      expect(
        koiTryDecodeEscPosMemorySwitch([
          0x37,
          0x21,
          ...ascii.encode('00000002'),
          0,
        ]),
        isNull,
      );
    },
  );

  test(
    'native ESC/POS validates complete records, event pairs, and mode changes',
    () {
      for (final (id, data) in [
        ('GS ( E <fn=3> <records>', '01 ${'31 ' * 9}'),
        ('GS ( E <fn=99>', '01 ${'00 ' * 13}'),
        ('GS ( E <fn=99>', '06 ${'00 ' * 12}'),
        ('FS ( E <fn=64>', '40 30 43'),
        ('FS ( E <fn=64>', '44 30'),
        ('GS ( D', '01 01 02'),
        ('GS k <m=73>', '7B 43 31 7B 42 32'),
        ('GS k <m=73>', '7B 42 41 7B'),
      ]) {
        expect(
          () => _epson(id).encode([data]),
          throwsFormatException,
          reason: id,
        );
      }
      expect(
        _epson('GS k <m=73>').encode(['7B 43 31 32 7B 42 41']),
        [0x1d, 0x6b, 73, 7, 0x7b, 0x43, 0x31, 0x32, 0x7b, 0x42, 0x41],
      );
      expect(_epson('FS ( E <fn=64>').encode(['40 30 43 30']), [
        0x1c,
        0x28,
        0x45,
        6,
        0,
        64,
        2,
        64,
        48,
        67,
        48,
      ]);
      expect(
        () =>
            _epson('GS ( L <fn=112>')
                .encode(['52', '1', '1', '53', '1', '1', '80']),
        throwsFormatException,
      );
      for (final (id, args) in [
        (
          'GS ( E <fn=49>',
          ['49', '03000', '00100', '03000', '03000', '03000', '00507', '00720'],
        ),
        (
          'FS ( L <fn=33>',
          ['3', '03100', '03000', '-0290', '00015', '-0015', '00800'],
        ),
      ]) {
        expect(
          () => _epson(id).encode(args),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'length',
              contains('长度上限'),
            ),
          ),
        );
      }
    },
  );

  test('BMP and legacy raster reject inconsistent geometry before framing', () {
    final form = _epson('GS D <fn=67>');
    final hex = form.arguments.last.example;
    final bytes = Uint8List.fromList(
      RegExp('[0-9A-F]{2}')
          .allMatches(hex)
          .map((m) => int.parse(m[0]!, radix: 16))
          .toList(),
    );
    for (final (offset, value) in [(28, 3), (34, 5), (22, 2)]) {
      final bitmap = Uint8List.fromList(bytes)..[offset] = value;
      final data = bitmap
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();
      expect(
        () => form.encode(['65', '98', '48', data]),
        throwsFormatException,
      );
    }
    final legacy = _epson('FS q');
    for (final record in [
      '01000100800000000000000001',
      '000001008000000000000000',
      '010000008000000000000000',
    ]) {
      expect(() => legacy.encode([record]), throwsFormatException);
    }
    const record = '010001008000000000000000';
    expect(legacy.encode([record * 255]).take(3), [0x1c, 0x71, 255]);
    expect(() => legacy.encode([record * 256]), throwsFormatException);
  });

  test('Epson legacy NV user-memory read validates header, size and data', () {
    const valid = [0x5f, 0x20, 0xfe, 0];
    expect(
      KoiEscPosNvUserMemoryReply.tryDecodeLegacyRead(valid, byteCount: 2),
      [
        0x20,
        0xfe,
      ],
    );
    for (final badFrame in const [
      [0x37, 0x20, 0xfe, 0],
      [0x5f, 0x1f, 0xfe, 0],
      [0x5f, 0x20, 0xff, 0],
      [0x5f, 0x20, 0xfe, 0x0a],
    ]) {
      expect(
        KoiEscPosNvUserMemoryReply.tryDecodeLegacyRead(badFrame, byteCount: 2),
        isNull,
      );
    }
    for (final badCount in [0, 3, 1025]) {
      expect(
        KoiEscPosNvUserMemoryReply.tryDecodeLegacyRead(
          valid,
          byteCount: badCount,
        ),
        isNull,
      );
    }
  });

  test('Epson handshaking recognizes exactly the documented queries', () {
    const cases = [
      ('GS ( C <fn=2>', ['2', '0', '65', '66'], KoiEscPosHandshake.nvRecord),
      ('GS ( C <fn=2>', ['50', '0', '65', '66'], KoiEscPosHandshake.nvRecord),
      ('GS ( C <fn=5>', ['5', '0'], KoiEscPosHandshake.nvKeys),
      ('GS ( C <fn=5>', ['53', '0'], KoiEscPosHandshake.nvKeys),
      ('GS ( L <fn=64>', <String>[], KoiEscPosHandshake.nvGraphicsKeys),
      ('GS ( L <fn=80>', <String>[], KoiEscPosHandshake.downloadGraphicsKeys),
      ('GS ( E <fn=14>', ['65'], KoiEscPosHandshake.bluetoothName),
      ('GS ( E <fn=52>', ['0'], KoiEscPosHandshake.mediaSettings),
    ];
    for (final (id, arguments, kind) in cases) {
      final query = _epson(id).encode(arguments);
      expect(KoiEscPosHandshake.forRequest(query), kind, reason: id);
      expect(KoiEscPosHandshake.forRequest([...query, 0]), isNull, reason: id);
    }
    expect(KoiEscPosHandshake.forRequest(_user(14, [48])), isNull);
  });

  test(
    'Epson block decoding distinguishes corrupt, absent and continued data',
    () {
      const nv = KoiEscPosHandshake.nvRecord;
      const first = [0x37, 0x70, 0x41, 65, 66, 0];
      const last = [0x37, 0x70, 0x40, 67, 0];
      expect(nv.trySplitBlocks([...first, ...last]), [first, last]);
      expect(nv.trySplitBlocks(first), isNull);
      expect(nv.trySplitBlocks([...last, ...last]), isNull);
      expect(nv.trySplitBlocks(last.sublist(0, 4)), isNull);
      const corrupt = [0x37, 0x70, 0x40, 0xff, 0];
      final decoded = KoiEscPosNvUserMemoryReply.tryDecode(corrupt)!;
      expect(decoded.recordCorrupted, isTrue);
      expect(decoded.record, isNull);
      expect(nv.moreBlocks(corrupt), isFalse);
      final absent = KoiEscPosNvUserMemoryReply.tryDecode([
        0x37,
        0x70,
        0x40,
        0,
      ])!;
      expect(absent.recordCorrupted, isFalse);
      expect(absent.record, isEmpty);
    },
  );

  test(
    'Epson user-setting block formats have distinct identifiers and fields',
    () {
      const name = KoiEscPosHandshake.bluetoothName;
      expect(name.moreBlocks([0x37, 0x7a, 0x40, 65, 0xff, 0]), isFalse);
      expect(name.moreBlocks([0x37, 0x7a, 0x41, 65, 69, 0]), isNull);
      expect(name.moreBlocks([0x37, 0x7a, 0x40, 70, 69, 0]), isNull);
      expect(name.moreBlocks([0x37, 0x7a, 0x40, 65, 0]), isNull);
      const media = KoiEscPosHandshake.mediaSettings;
      expect(media.moreBlocks([0x3f, 0x75, 0x41, 0x1f, 0x31, 0]), isTrue);
      expect(media.moreBlocks([0x3f, 0x75, 0x40, 0x1f, 0]), isFalse);
      expect(media.moreBlocks([0x3f, 0x75, 0x40, 0x30, 0x31, 0]), isNull);
      expect(media.moreBlocks([0x3f, 0x75, 0x40, 0x1f, 0x2f, 0]), isNull);
    },
  );

  test(
    'memory switches and customized values use independent binary fields',
    () {
      expect(
        _epson('GS ( E <fn=3>').encode(['1', ...List.filled(7, '50'), '49']),
        [0x1d, 0x28, 0x45, 10, 0, 3, 1, ...ascii.encode('22222221')],
      );
      expect(
        _epson('GS ( E <fn=3> <records>').encode([
          '01 32 32 32 32 32 32 32 31 08 32 31 32 30 32 32 32 32',
        ]),
        _user(3, [
          1,
          ...ascii.encode('22222221'),
          8,
          ...ascii.encode('21202222'),
        ]),
      );
      expect(
        () =>
            _epson('GS ( E <fn=3> <records>')
                .encode(['01 33 32 32 32 32 32 32 31']),
        throwsFormatException,
      );
      expect(_epson('GS ( E <fn=4>').encode(['8']), _user(4, [8]));
      expect(
        _epson('GS ( E <fn=5>').encode(['118', '120']),
        _user(5, [118, 120, 0]),
      );
      expect(_epson('GS ( E <fn=6>').encode(['118']), _user(6, [118]));
      expect(
        koiTryDecodeEscPosMemorySwitch([
          0x37,
          0x21,
          ...ascii.encode('11000000'),
          0,
        ]),
        0xc0,
      );
      expect(koiTryDecodeEscPosMemorySwitch([0x37, 0x21, 0x31]), isNull);
      final reply = [0x37, 0x27, ...ascii.encode('118\x1f120'), 0];
      expect(KoiEscPosSettingReplyKind.customized.tryDecode(reply), (
        item: 118,
        value: 120,
      ));
      expect(
        KoiEscPosSettingReplyKind.customized.tryDecode(reply.take(6).toList()),
        isNull,
      );
    },
  );

  test(
    'GS ( E function 7 pairs documented and legacy selectors separately',
    () {
      final command = _epson('GS ( E <fn=7>');
      const destinations = {30: 31, 31: 30, 48: 49, 49: 48};
      for (final font in [10, 12, 17, 18]) {
        for (final source in destinations.keys) {
          for (final target in destinations.keys) {
            final args = ['$font', '$source', '$target'];
            if (destinations[source] == target) {
              expect(command.encode(args), [
                29,
                40,
                69,
                4,
                0,
                7,
                font,
                source,
                target,
              ]);
            } else {
              expect(() => command.encodeRequest(args), throwsFormatException);
            }
          }
        }
      }
    },
  );

  test('code-page glyph framing stores one width byte for each character', () {
    expect(
      _epson('GS ( E <fn=7>').encode(['17', '49', '48']),
      _user(7, [17, 49, 48]),
    );
    expect(
      () => _epson('GS ( E <fn=7>').encode(['17', '48', '48']),
      throwsFormatException,
    );
    expect(
      _epson('GS ( E <fn=8>').encode(['17', '128', '129', 'AB ' * 32]),
      _user(8, [
        2,
        128,
        129,
        8,
        ...List.filled(16, 0xab),
        8,
        ...List.filled(16, 0xab),
      ]),
    );
    expect(
      _epson('GS ( E <fn=9>').encode(['17', '128', '128', 'A0 ' * 16]),
      _user(9, [1, 128, 128, 16, ...List.filled(16, 0xa0)]),
    );
    expect(
      () => _epson('GS ( E <fn=9>').encode(['12', '128', '128', 'A0 ' * 16]),
      throwsFormatException,
    );
    expect(
      () => _epson('GS ( E <fn=10>').encode(['129', '128']),
      throwsFormatException,
    );
  });

  test('interface queries preserve ASCII settings and binary selectors', () {
    expect(
      _epson('GS ( E <fn=11>').encode(['115200']),
      _user(11, [1, ...ascii.encode('115200')]),
    );
    expect(_epson('GS ( E <fn=11> <item=4>').encode(['8']), _user(11, [4, 56]));
    expect(_epson('GS ( E <fn=12>').encode(['4']), _user(12, [4]));
    expect(
      _epson('GS ( E <fn=13>').encode(['0AF3']),
      _user(13, [49, ...ascii.encode('0AF3')]),
    );
    expect(
      () => _epson('GS ( E <fn=13>').encode(['12G0']),
      throwsFormatException,
    );
    expect(_epson('GS ( E <fn=14>').encode(['65']), _user(14, [65]));
    expect(_epson('GS ( E <fn=15>').encode(['32', '49']), _user(15, [32, 49]));
    expect(_epson('GS ( E <fn=16>').encode(['32']), _user(16, [32]));
  });

  test('Epson serial speed accepts only documented values', () {
    final form = _epson('GS ( E <fn=11>');
    const speeds = [
      '1200',
      '2400',
      '4800',
      '9600',
      '19200',
      '38400',
      '57600',
      '115200',
    ];
    expect(form.arguments.single.choices, speeds);
    for (final speed in speeds) {
      expect(form.encode([speed]), _user(11, [1, ...ascii.encode(speed)]));
    }
    expect(() => form.encode(['600']), throwsFormatException);
    expect(() => form.encode(['128000']), throwsFormatException);
  });

  test(
    'Epson Bluetooth user settings distinguish modern and legacy payloads',
    () {
      final name = _epson('GS ( E <fn=13> <item=65>');
      final seed = _epson('GS ( E <fn=13> <item=70>');
      final legacySeed = _epson('GS ( E <fn=13> <item=70 legacy>');
      final legacyBytes = _epson('GS ( E <fn=13> <legacy bytes>');
      final auto = _epson('GS ( E <fn=13> <item=73>');
      expect(name.encode(['N !#~']), _user(13, [65, ...ascii.encode('N !#~')]));
      expect(() => name.encode(['N"']), throwsFormatException);
      expect(
        seed.encode(['1234567890']),
        _user(13, [70, ...ascii.encode('1234567890')]),
      );
      for (final input in ['123456789', '12345678901', '123456789"']) {
        expect(() => seed.encode([input]), throwsFormatException);
      }
      expect(legacySeed.encode(['A"']), _user(13, [70, 65, 34]));
      expect(
        legacySeed.encode(['A' * 31]),
        _user(13, [70, ...List.filled(31, 65)]),
      );
      expect(() => legacySeed.encode(['']), throwsFormatException);
      expect(
        legacyBytes.encode(['49', '22 41 80 ff']),
        _user(13, [49, 34, 65, 128, 255]),
      );
      expect(
        () => legacyBytes.encode(['49', '41 42 43']),
        throwsFormatException,
      );
      expect(legacyBytes.encode(['65', 'ff']), _user(13, [65, 255]));
      expect(auto.arguments.single.choices, ['0', '1']);
      expect(auto.encode(['0']), _user(13, [73, 48]));
      expect(auto.encode(['1']), _user(13, [73, 49]));
      expect(() => auto.encode(['2']), throwsFormatException);
    },
  );

  test('paper setup encodes optional decimal fields and media controls', () {
    const mediaPrefix = '{"LinerFreeLabel":';
    expect(
      _epson('GS ( E <fn=49>')
          .encode(['', '400', '', '40', '', '', '50', '500']),
      _user(49, ascii.encode(';400;;40;;;50;500;')),
    );
    expect(
      _epson('GS ( E <fn=51>').encode(['6', 'Specified']),
      _user(
        51,
        ascii.encode(
          '$mediaPrefix{"DensityLevel":"Level 6","StopPosition":"Specified"}}',
        ),
      ),
    );
    expect(
      _epson('GS ( E <fn=52>').encode(['0']),
      _user(52, [0, ...ascii.encode('LinerFreeLabel'), 0]),
    );
    final fields = ascii.encode('3;-10;4;0;;580;');
    expect(
      _epson('FS ( L <fn=33>').encode(['3', '', '-10', '4', '0', '', '580']),
      [0x1c, 0x28, 0x4c, fields.length + 1, 0, 33, ...fields],
    );
    expect(
      _epson('FS ( L <fn=80>').encode(['10']),
      [0x1c, 0x28, 0x4c, 3, 0, 80, 49, 48],
    );
    expect(
      _epson('GS ( M <fn=50>').encode(['0']),
      [0x1d, 0x28, 0x4d, 2, 0, 50, 0],
    );
  });

  test('buzzer forms choose the documented payload sizes and response', () {
    expect(_epson('DLE DC4 (fn=3)').encode([]), [16, 20, 3, 0, 0, 0, 1, 0]);
    expect(koiIsEscPosBuzzerStopResponse([0x37, 0x54, 0x40, 0]), isTrue);
    expect(koiIsEscPosBuzzerStopResponse([0x37, 0x54, 0x40]), isFalse);
    expect(
      _epson('ESC ( A <fn=97>').encode(['7', '0']),
      [0x1b, 0x28, 0x41, 3, 0, 97, 7, 0],
    );
    expect(
      _epson('ESC ( A <fn=97> <timed>').encode(['1', '8', '2']),
      [0x1b, 0x28, 0x41, 5, 0, 97, 100, 1, 8, 2],
    );
    expect(
      () =>
          _epson('GS ( E <fn=99>')
              .encode(['01 01 65 00 00 00 00 00 00 00 00 00 00']),
      throwsFormatException,
    );
  });

  test(
    'Windows BMP and legacy NV image framing use the declared image length',
    () {
      final nv = _epson('GS D <fn=67>');
      final bmp = nv.arguments.last.example;
      expect(
        nv.encode(['65', '98', '48', bmp]).take(11),
        [0x1d, 0x44, 48, 67, 48, 65, 98, 48, 49, 0x42, 0x4d],
      );
      expect(
        () => nv.encode(['65', '98', '48', bmp.substring(0, bmp.length - 3)]),
        throwsFormatException,
      );
      const image = '01 00 01 00 80 00 00 00 00 00 00 00';
      final frame = _epson('FS q').encode(['$image $image']);
      expect(frame.take(3), [0x1c, 0x71, 2]);
      expect(frame.length, 27);
      expect(
        () => _epson('FS q').encode(['$image 02 00 01 00']),
        throwsFormatException,
      );
    },
  );

  test('GS k validates mode-specific data before emitting barcode bytes', () {
    expect(
      _epson('GS k <m=2>').encode(['123456789012']),
      [0x1d, 0x6b, 2, ...ascii.encode('123456789012'), 0],
    );
    expect(
      _epson('GS k <m=73>').encode(['7B 41 00 7B 43 31 32 7B 31 33 34']),
      [0x1d, 0x6b, 73, 11, 123, 65, 0, 123, 67, 49, 50, 123, 49, 51, 52],
    );
    expect(
      _epson('GS k <m=79>').encode(['00 FF']),
      [0x1d, 0x6b, 79, 2, 0, 255],
    );
    for (final invalid in ['7B 43 31', '7B 42 00', '7B 42 41 7B 30']) {
      expect(
        () => _epson('GS k <m=73>').encode([invalid]),
        throwsFormatException,
      );
    }
    expect(
      () => _epson('GS k <m=66>').encode(['1123456']),
      throwsFormatException,
    );
    expect(
      () => _epson('GS k <m=77>').encode(['2001234567890']),
      throwsFormatException,
    );
  });

  test('GS k Code 128 SHIFT affects one symbol and preserves ESC encoding', () {
    final command = _epson('GS k <m=73>');
    for (final payload in [
      [0x7b, 0x41, 0x41, 0x7b, 0x53, 0x61, 0x42],
      [0x7b, 0x41, 0x7b, 0x53, 0x7b, 0x7b, 0x41],
      [0x7b, 0x42, 0x7b, 0x53, 0x00, 0x7b, 0x7b],
    ]) {
      final hex = payload.map((byte) => byte.toRadixString(16).padLeft(2, '0'));
      expect(command.encode([hex.join(' ')]), [
        0x1d,
        0x6b,
        73,
        payload.length,
        ...payload,
      ]);
    }
    for (final invalid in [
      '7B 41 7B 53',
      '7B 41 7B 53 00',
      '7B 42 7B 53 61',
      '7B 41 7B 53 7B 41',
    ]) {
      expect(() => command.encode([invalid]), throwsFormatException);
    }
  });

  test('DataBar accepts escaped AI delimiters and rejects broken escapes', () {
    const data = '{(01{)90012345678908{13102000400';
    const invalidData = ['01ABC{', '01ABC{X', '01ABC@', 'A1ABC'];
    String asHex(String text) => ascii
        .encode(text)
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    final expanded = _epson('GS k <m=78>');
    expect(expanded.encode([data]), [
      0x1d,
      0x6b,
      78,
      data.length,
      ...ascii.encode(data),
    ]);
    final composite = _epson('GS ( k <fn=480>');
    for (final type in ['75', '76']) {
      expect(composite.encode(['48', type, asHex(data)]), [
        0x1d,
        0x28,
        0x6b,
        data.length + 5,
        0,
        52,
        80,
        48,
        48,
        int.parse(type),
        ...ascii.encode(data),
      ]);
      for (final invalid in invalidData) {
        expect(
          () => composite.encode(['48', type, asHex(invalid)]),
          throwsFormatException,
        );
      }
    }
    for (final invalid in invalidData) {
      expect(() => expanded.encode([invalid]), throwsFormatException);
    }
    const gs1 = '(01)9501234567890*';
    expect(composite.encode(['48', '77', asHex(gs1)]), [
      0x1d,
      0x28,
      0x6b,
      gs1.length + 5,
      0,
      52,
      80,
      48,
      48,
      77,
      ...ascii.encode(gs1),
    ]);
    expect(
      () => composite.encode(['48', '77', '30 31 7B 58']),
      throwsFormatException,
    );
  });
}
