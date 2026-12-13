import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

void main() {
  group('KoiEscPosDisassembler', () {
    test('decodes stored QR data, online queries and unknown code pages', () {
      const wire = [
        0x1d,
        0x28,
        0x6b,
        5,
        0,
        0x31,
        0x50,
        0x30,
        0x41,
        0x42,
        0x10,
        0x04,
        1,
        0x1b,
        0x74,
        0xfe,
        0xe9,
      ];
      final parsed = KoiEscPosDisassembler.parse(wire);
      expect(parsed.expand((entry) => entry.rawBytes), wire);
      expect(parsed[0].description, contains('写入'));
      expect(parsed[1].description, '查询打印机在线状态');
      expect(parsed.last.textContent, 'é');
    });

    test('follows code-page and Chinese-mode selections in wire order', () {
      const wire = [
        0x1b,
        0x40,
        0x1b,
        0x74,
        0,
        0x82,
        0x1b,
        0x74,
        16,
        0x80,
        0x1b,
        0x74,
        20,
        0x8e,
        0xee,
        0xf2,
        0x1c,
        0x26,
        0xd6,
        0xd0,
        0x1c,
        0x2e,
        0xd2,
        0x1b,
        0x40,
        0xd6,
        0xd0,
      ];
      final parsed = KoiEscPosDisassembler.parse(wire);
      expect(parsed.expand((instruction) => instruction.rawBytes), wire);
      expect(parsed.map((item) => item.textContent).whereType<String>(), [
        'é',
        '€',
        '→ิ่ิ์',
        '中',
        'โ',
        '中',
      ]);
    });

    test('UTF-8 selection overrides the code page until disabled or reset', () {
      final commands = KoiNativeCommandCatalog.forProtocol(
        KoiCommandProtocol.escPos,
      );
      final select = commands.singleWhere((c) => c.id == 'FS ( C <fn=48>');
      final on = select.encode(['50']);
      final off = select.encode(['1']);
      expect(on, [0x1c, 0x28, 0x43, 2, 0, 0x30, 0x32]);
      expect(off, [0x1c, 0x28, 0x43, 2, 0, 0x30, 1]);
      final wire = [
        0x1b,
        0x74,
        16,
        ...on,
        ...utf8.encode('中文 €'),
        0x1b,
        0x74,
        0,
        ...utf8.encode('ไทย'),
        ...off,
        0x80,
        ...select.encode(['2']),
        ...utf8.encode('Ω'),
        0x1b,
        0x40,
        0x82,
      ];
      final parsed = KoiEscPosDisassembler.parse(
        wire,
        initialCodePage: KoiCodePage.pc437,
      );
      expect(parsed.expand((entry) => entry.rawBytes), wire);
      expect(parsed.map((entry) => entry.textContent).nonNulls, [
        '中文 €',
        'ไทย',
        '€',
        'Ω',
        'é',
      ]);
    });

    test('uses configured printer slots and reset code page in the output', () {
      final output = KoiEscPosDisassembler.disassemble(
        const [0x1b, 0x74, 81, 0x80, 0x1b, 0x40, 0x82],
        initialCodePage: KoiCodePage.pc437,
        codePageSlots: const {KoiCodePage.wpc1252: 81},
        showHex: false,
      );
      expect(output, contains('"€"'));
      expect(output, contains('"é"'));
    });

    test('reports unrecognized selectors without losing instruction bytes', () {
      const frames = [
        [0x1b, 0x61, 99],
        [0x1d, 0x66, 99],
        [0x1d, 0x28, 0x6b, 2, 0, 99, 98],
        [0x10, 0x04, 99],
        [0x1d, 0x6b, 99, 1, 65],
        [0x81],
      ];
      final parsed = KoiEscPosDisassembler.parse(
        frames.expand((frame) => frame).toList(),
      );
      expect(parsed.map((item) => item.rawBytes), frames);
      expect(parsed[0].description, contains('未知对齐 (99)'));
      expect(parsed[1].description, contains('未知字体 (99)'));
      expect(parsed[2].description, contains('CN 99) 操作 (FN 98)'));
      expect(parsed[3].description, '状态查询 n=99');
      expect(parsed[4].description, contains('Type 99'));
      expect(parsed[5].textContent, '\u0081');
    });

    test('handles empty bytes gracefully', () {
      expect(KoiEscPosDisassembler.disassemble([]), '// (空指令流)');
      expect(KoiEscPosDisassembler.parse([]), isEmpty);
    });

    test('advances past incomplete and unknown control prefixes', () {
      final incompleteEsc = KoiEscPosDisassembler.parse([0x1B]);
      expect(incompleteEsc, hasLength(1));
      expect(incompleteEsc.single.mnemonic, '[UNKNOWN 0x1B]');
      expect(incompleteEsc.single.rawBytes, [0x1B]);

      final incompleteGraphics = KoiEscPosDisassembler.parse([
        0x1D,
        0x28,
        0x4C,
      ]);
      expect(incompleteGraphics, isNotEmpty);
      expect(incompleteGraphics.first.mnemonic, '[UNKNOWN 0x1D]');
    });

    test('parses initialization ESC @', () {
      final bytes = [0x1B, 0x40];
      final instructions = KoiEscPosDisassembler.parse(bytes);
      expect(instructions.length, 1);
      expect(instructions.first.mnemonic, '[ESC @]');
      expect(instructions.first.description, contains('初始化'));
      expect(instructions.first.rawBytes, bytes);
      expect(instructions.first.hexString, '1B 40');
    });

    test('parses alignments ESC a n', () {
      final bytes = [
        0x1B, 0x61, 0x00, // 左
        0x1B, 0x61, 0x01, // 中
        0x1B, 0x61, 0x02, // 右
      ];
      final instructions = KoiEscPosDisassembler.parse(bytes);
      expect(instructions.length, 3);
      expect(instructions[0].mnemonic, '[ESC a 0]');
      expect(instructions[0].description, contains('左对齐'));
      expect(instructions[1].mnemonic, '[ESC a 1]');
      expect(instructions[1].description, contains('居中对齐'));
      expect(instructions[2].mnemonic, '[ESC a 2]');
      expect(instructions[2].description, contains('右对齐'));
    });

    test('parses text styles (bold, underline, reverse, font, size)', () {
      final bytes = [
        0x1B, 0x45, 0x01, // 粗体开
        0x1B, 0x2D, 0x01, // 下划线细
        0x1B, 0x2D, 0x02, // 下划线粗
        0x1D, 0x42, 0x01, // 反白开
        0x1B, 0x4D, 0x01, // Font B
        0x1D, 0x21, 0x11, // 宽高各 2 倍 (w=2, h=2, n=17=0x11)
      ];
      final instructions = KoiEscPosDisassembler.parse(bytes);
      expect(instructions.length, 6);
      expect(instructions[0].description, contains('粗体: 开启'));
      expect(instructions[1].description, contains('细下划线'));
      expect(instructions[2].description, contains('粗下划线'));
      expect(instructions[3].description, contains('反白打印: 开启'));
      expect(instructions[4].description, contains('Font B'));
      expect(instructions[5].description, contains('宽 2x, 高 2x'));
    });

    test('parses line feed, feed n lines, and kanji switches', () {
      final bytes = [
        0x1C, 0x26, // FS &
        0x1B, 0x64, 0x03, // ESC d 3
        0x0A, // LF
        0x0D, // CR
        0x1C, 0x2E, // FS .
      ];
      final instructions = KoiEscPosDisassembler.parse(bytes);
      expect(instructions.length, 5);
      expect(instructions[0].mnemonic, '[FS &]');
      expect(instructions[1].mnemonic, '[ESC d 3]');
      expect(instructions[2].mnemonic, '[LF]');
      expect(instructions[3].mnemonic, '[CR]');
      expect(instructions[4].mnemonic, '[FS .]');
    });

    test('parses cutting commands GS V', () {
      final bytes = [
        0x1D, 0x56, 0x30, // GS V 48 (full)
        0x1D, 0x56, 0x31, // GS V 49 (partial)
        0x1D, 0x56, 65, 50, // GS V 65 50 (feed and cut)
      ];
      final instructions = KoiEscPosDisassembler.parse(bytes);
      expect(instructions.length, 3);
      expect(instructions[0].description, contains('全切'));
      expect(instructions[1].description, contains('半切'));
      expect(instructions[2].description, contains('走纸 50 点后切纸'));
    });

    test('parses peripherals (beep, drawer, left margin, codepage)', () {
      final bytes = [
        0x1B, 0x42, 0x02, 0x03, // ESC B 2 3
        0x1B, 0x70, 0x00, 0x30, 0x30, // ESC p 0
        0x1D, 0x4C, 0x20, 0x00, // GS L 32
        0x1B, 0x74, 0xFF, // ESC t 255
      ];
      final instructions = KoiEscPosDisassembler.parse(bytes);
      expect(instructions.length, 4);
      expect(instructions[0].description, contains('响 2 次, 持续 150ms'));
      expect(instructions[1].description, contains('Pin 2'));
      expect(instructions[2].description, contains('32 点'));
      expect(instructions[3].description, contains('255'));
    });

    test('parses barcode commands GS k', () {
      final code128Data = '123456'.codeUnits;
      final bytes = [
        0x1D, 0x48, 0x02, // GS H 2
        0x1D, 0x68, 60, // GS h 60
        0x1D, 0x77, 2, // GS w 2
        0x1D, 0x6B, 73, code128Data.length, ...code128Data,
      ];
      final instructions = KoiEscPosDisassembler.parse(bytes);
      expect(instructions.length, 4);
      expect(instructions[3].description, contains('CODE128'));
      expect(instructions[3].description, contains('123456'));
    });

    test('parses QR code commands GS ( k', () {
      final bytes = [
        0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x43, 0x06, // module size
        0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x45, 0x31, // ecc level
        0x1D, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x51, 0x30, // print QR
      ];
      final instructions = KoiEscPosDisassembler.parse(bytes);
      expect(instructions.length, 3);
      expect(instructions[0].description, contains('Module Size'));
      expect(instructions[1].description, contains('纠错等级'));
      expect(instructions[2].description, contains('触发打印 QR 码'));
    });

    test('readable diagnostics preserve the bytes of documented commands', () {
      for (final (wire, mnemonic, description) in const [
        ([0x1b, 0x32], '[ESC 2]', '默认行间距'),
        ([0x1b, 0x33, 24], '[ESC 3 24]', '24 点'),
        ([0x1b, 0x2a, 0, 1, 0, 0x1b], '[ESC * 0 1]', '1 字节'),
        (
          [0x1b, 0x2a, 32, 1, 0, 0x1b, 0x1d, 0x0a],
          '[ESC * 32 1]',
          '3 字节',
        ),
        ([0x1d, 0x66, 0], '[GS f 0]', 'Font A'),
        ([0x1d, 0x66, 1], '[GS f 1]', 'Font B'),
        ([0x1d, 0x28, 0x6b, 3, 0, 49, 82, 48], '[GS ( k FN_82]', '查询 QR'),
        ([0x10, 0x04, 3], '[DLE EOT 3]', '错误状态'),
        ([0x10, 0x04, 4], '[DLE EOT 4]', '纸张传感器状态'),
      ]) {
        final instruction = KoiEscPosDisassembler.parse(wire).single;
        expect(instruction.mnemonic, mnemonic);
        expect(instruction.description, contains(description));
        expect(instruction.rawBytes, wire);
        expect(instruction.toString(), contains(instruction.hexString));
      }
      expect(
        KoiEscPosDisassembler.parse([0x41]).single.toString(),
        endsWith(': "A"'),
      );
    });

    test('legacy barcodes end at NUL and leave the next control intact', () {
      final wire = [0x1d, 0x6b, 4, ...'ABC'.codeUnits, 0];
      final parts = KoiEscPosDisassembler.parse([...wire, 0x0a]);
      expect(parts.map((part) => part.mnemonic), ['[GS k 4]', '[LF]']);
      expect(parts.first.description, '条码 (CODE39): "ABC"');
      expect(parts.first.rawBytes, wire);
    });

    test('native linear barcodes keep every mode distinct from line feed', () {
      final commands = KoiNativeCommandCatalog.forProtocol(
        KoiCommandProtocol.escPos,
      );
      for (final (mode, type) in const [
        (0, 'UPC-A'),
        (1, 'UPC-E'),
        (2, 'JAN13/EAN13'),
        (3, 'JAN8/EAN8'),
        (4, 'CODE39'),
        (5, 'ITF'),
        (6, 'CODABAR'),
        (65, 'UPC-A'),
        (66, 'UPC-E'),
        (67, 'JAN13/EAN13'),
        (68, 'JAN8/EAN8'),
        (69, 'CODE39'),
        (70, 'ITF'),
        (71, 'CODABAR'),
        (72, 'CODE93'),
        (73, 'CODE128'),
        (74, 'GS1-128'),
        (75, 'GS1 DataBar Omnidirectional'),
        (76, 'GS1 DataBar Truncated'),
        (77, 'GS1 DataBar Limited'),
        (78, 'GS1 DataBar Expanded'),
        (79, 'CODE128'),
      ]) {
        final command = commands.singleWhere((c) => c.id == 'GS k <m=$mode>');
        final wire = command.encode([command.arguments.single.example]);
        final parts = KoiEscPosDisassembler.parse([...wire, 0x0a]);
        expect(parts.first.description, startsWith('条码 ($type):'));
        expect(parts.map((part) => part.rawBytes), [
          wire,
          [0x0a],
        ]);
      }
    });

    test('GS ( k size queries identify the requested symbol family', () {
      const symbols = [
        'PDF417',
        'QR 码',
        'MaxiCode',
        'GS1 DataBar',
        'Composite',
        'Aztec',
        'DataMatrix',
      ];
      for (final (index, symbol) in symbols.indexed) {
        final wire = [0x1d, 0x28, 0x6b, 3, 0, 48 + index, 82, 48];
        final parts = KoiEscPosDisassembler.parse([...wire, 0x0a]);
        expect(parts.first.description, '查询 $symbol 信息');
        expect(parts.map((part) => part.rawBytes), [
          wire,
          [0x0a],
        ]);
      }
    });

    test('GS f reports both aliases for every supported font', () {
      for (final (selectors, font) in const [
        ([0, 48], 'Font A'),
        ([1, 49], 'Font B'),
        ([2, 50], 'Font C'),
        ([3, 51], 'Font D'),
        ([4, 52], 'Font E'),
        ([97], 'Special font A'),
        ([98], 'Special font B'),
      ]) {
        for (final selector in selectors) {
          final parts = KoiEscPosDisassembler.parse([0x1d, 0x66, selector]);
          expect(parts.single.description, endsWith(font));
        }
      }
    });

    test('DLE EOT extended selectors remain inside the command', () {
      for (final (n, selector, description) in const [
        (7, 1, '墨盒'),
        (8, 3, '取纸'),
        (18, 2, '客显'),
      ]) {
        final wire = [0x10, 0x04, n, selector];
        final parts = KoiEscPosDisassembler.parse([...wire, 0x0a]);
        expect(parts.map((part) => part.rawBytes), [
          wire,
          [0x0a],
        ]);
        expect(parts.first.mnemonic, '[DLE EOT $n $selector]');
        expect(parts.first.description, contains(description));
      }
    });

    test('parses raster image summary GS v 0', () {
      // 10 bytes wide, 2 dots high = 20 bytes data
      final imgData = List<int>.filled(20, 0xAA);
      final bytes = [
        0x1D,
        0x76,
        0x30,
        0x00,
        10,
        0x00,
        2,
        0x00,
        ...imgData,
      ];
      final instructions = KoiEscPosDisassembler.parse(bytes);
      expect(instructions.length, 1);
      expect(instructions[0].mnemonic, contains('GS v 0'));
      expect(instructions[0].description, contains('80x2 点阵'));
      expect(instructions[0].description, contains('20 字节'));
    });

    test('parses real-time status query DLE EOT n', () {
      final bytes = [0x10, 0x04, 0x02];
      final instructions = KoiEscPosDisassembler.parse(bytes);
      expect(instructions.length, 1);
      expect(instructions[0].mnemonic, '[DLE EOT 2]');
      expect(instructions[0].description, contains('离线原因'));
    });

    test('decodes mixed ASCII and Chinese GBK text runs', () {
      const text = '锦鲤科技 No.1024';
      final textBytes = koiGbk.encode(text);
      final bytes = [
        0x1B, 0x40, // init
        ...textBytes,
        0x0A, // LF
      ];

      final instructions = KoiEscPosDisassembler.parse(bytes);
      expect(instructions.length, 3);
      expect(instructions[1].textContent, text);
      expect(instructions[1].description, contains('打印文本'));
    });

    test('disassemble outputs formatted multi-line string', () {
      final bytes = [
        0x1B,
        0x40,
        0x1B,
        0x61,
        0x01,
        ...koiGbk.encode('锦鲤'),
        0x0A,
        0x1D,
        0x56,
        0x30,
      ];

      final outputWithHex = KoiEscPosDisassembler.disassemble(bytes);
      expect(outputWithHex, contains('[ESC @]'));
      expect(outputWithHex, contains('1B 40'));
      expect(outputWithHex, contains('居中对齐'));
      expect(outputWithHex, contains('锦鲤'));
      expect(outputWithHex, contains('[GS V 48]'));

      final outputWithoutHex = KoiEscPosDisassembler.disassemble(
        bytes,
        showHex: false,
      );
      expect(outputWithoutHex, contains('[ESC @]'));
      expect(outputWithoutHex, isNot(contains('1B 40')));
    });

    test('end-to-end integration with KoiEscPosRenderer output', () {
      const doc = KoiTicketDocument(
        elements: [
          KoiTextElement(
            text: '店名: 锦鲤外卖',
            bold: true,
            align: KoiTextAlign.center,
          ),
          KoiDividerElement(),
          KoiCutElement(),
        ],
      );

      final chunks = const KoiEscPosRenderer().render(doc);
      final allBytes = chunks.expand((c) => c).toList();

      final dump = KoiEscPosDisassembler.disassemble(allBytes);
      expect(dump, contains('[ESC @]'));
      expect(dump, contains('锦鲤外卖'));
      expect(dump, contains('粗体: 开启'));
      expect(dump, contains('[GS V'));
    });
  });
}
