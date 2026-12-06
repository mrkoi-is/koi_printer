import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

void main() {
  group('KoiEscPosDisassembler', () {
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
