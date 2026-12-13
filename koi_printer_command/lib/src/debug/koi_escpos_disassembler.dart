import 'dart:convert';

import 'package:koi_printer_command/src/model/koi_types.dart';
import 'package:koi_printer_command/src/renderer/koi_codepage.dart';

/// 反汇编后的单条 ESC/POS 指令结构。
class KoiDisassembledInstruction {
  /// 创建反汇编指令实体。
  const KoiDisassembledInstruction({
    required this.mnemonic,
    required this.description,
    required this.rawBytes,
    this.textContent,
  });

  /// ASCII 助记符 (如 "ESC @", "ESC a 1", "GS V 48")。
  final String mnemonic;

  /// 人类可读的功能描述 (如 "初始化打印机", "对齐: 居中", "切纸: 全切")。
  final String description;

  /// 该指令对应的原始字节流。
  final List<int> rawBytes;

  /// 若为文本内容，则携带解码后的明文字符串。
  final String? textContent;

  /// 格式化原始字节为十六进制字符串 (如 "1B 40")。
  String get hexString => rawBytes
      .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
      .join(' ');

  @override
  String toString() {
    final hexPadded = hexString.padRight(18);
    if (textContent != null) {
      return '$mnemonic $hexPadded // $description: "$textContent"';
    }
    return '$mnemonic $hexPadded // $description';
  }
}

/// ESC/POS 字节流反汇编与调试工具类。
///
/// 将低级十六进制/十进制字节序列解析为直观的人类可读 ASCII 助记符流和明文文本。
/// 适用于日志追踪、硬件排障、联调诊断及测试断言。
abstract interface class KoiEscPosDisassembler {
  /// 将 ESC/POS 字节流反汇编为多行格式化字符串。
  ///
  /// [bytes] 原始 ESC/POS 字节序列。
  /// [showHex] 是否输出十六进制原始字节列，默认 true。
  /// [initialCodePage] 是流开头及 ESC @ 后的设备代码页。
  /// [codePageSlots] 覆盖所用机型的 ESC t 编号。
  ///
  /// 示例输出:
  /// ```text
  /// [ESC @]           1B 40              // 初始化打印机
  /// [ESC a 1]         1B 61 01           // 对齐: 居中
  /// "锦鲤点餐"         BD F0 C8 CB        // 文本 (GBK)
  /// [LF]              0A                 // 换行
  /// [GS V 48]         1D 56 30           // 切纸: 全切
  /// ```
  static String disassemble(
    List<int> bytes, {
    bool showHex = true,
    KoiCodePage initialCodePage = KoiCodePage.gbk,
    Map<KoiCodePage, int> codePageSlots = const {},
  }) {
    final instructions = parse(
      bytes,
      initialCodePage: initialCodePage,
      codePageSlots: codePageSlots,
    );
    if (instructions.isEmpty) return '// (空指令流)';

    final buffer = StringBuffer();
    for (final inst in instructions) {
      final mnemonicPadded = inst.mnemonic.padRight(20);
      if (showHex) {
        final hexPadded = inst.hexString.padRight(22);
        if (inst.textContent != null) {
          buffer.writeln(
            '$mnemonicPadded $hexPadded // ${inst.description}: "${inst.textContent}"',
          );
        } else {
          buffer.writeln('$mnemonicPadded $hexPadded // ${inst.description}');
        }
      } else {
        if (inst.textContent != null) {
          buffer.writeln(
            '$mnemonicPadded // ${inst.description}: "${inst.textContent}"',
          );
        } else {
          buffer.writeln('$mnemonicPadded // ${inst.description}');
        }
      }
    }
    return buffer.toString().trimRight();
  }

  /// 结构化解析 ESC/POS 字节序列，返回指令列表。
  ///
  /// Use [initialCodePage] and [codePageSlots] for the captured printer setup.
  static List<KoiDisassembledInstruction> parse(
    List<int> bytes, {
    KoiCodePage initialCodePage = KoiCodePage.gbk,
    Map<KoiCodePage, int> codePageSlots = const {},
  }) {
    final instructions = <KoiDisassembledInstruction>[];
    final pages = <int, KoiCodePage>{
      for (final page in KoiCodePage.values)
        if (!codePageSlots.containsKey(page)) page.value: page,
      for (final entry in codePageSlots.entries) entry.value: entry.key,
    };
    KoiCodePage? page = initialCodePage;
    var kanji = false;
    var utf8Mode = false;
    var i = 0;
    final len = bytes.length;

    while (i < len) {
      final b = bytes[i];

      // 1. ESC 指令 (0x1B)
      if (b == 0x1B && i + 1 < len) {
        final b2 = bytes[i + 1];
        switch (b2) {
          // ESC @ (初始化)
          case 0x40:
            page = initialCodePage;
            kanji = false;
            utf8Mode = false;
            instructions.add(
              KoiDisassembledInstruction(
                mnemonic: '[ESC @]',
                description: '初始化打印机 (Initialize)',
                rawBytes: bytes.sublist(i, i + 2),
              ),
            );
            i += 2;
            continue;

          // ESC a n (对齐)
          case 0x61:
            if (i + 2 < len) {
              final n = bytes[i + 2];
              final alignStr = switch (n) {
                0 || 48 => '左对齐',
                1 || 49 => '居中对齐',
                2 || 50 => '右对齐',
                _ => '未知对齐 ($n)',
              };
              instructions.add(
                KoiDisassembledInstruction(
                  mnemonic: '[ESC a $n]',
                  description: '对齐方式: $alignStr',
                  rawBytes: bytes.sublist(i, i + 3),
                ),
              );
              i += 3;
              continue;
            }

          // ESC E n (加粗)
          case 0x45:
            if (i + 2 < len) {
              final n = bytes[i + 2];
              instructions.add(
                KoiDisassembledInstruction(
                  mnemonic: '[ESC E $n]',
                  description: '粗体: ${n != 0 ? "开启" : "关闭"}',
                  rawBytes: bytes.sublist(i, i + 3),
                ),
              );
              i += 3;
              continue;
            }

          // ESC - n (下划线)
          case 0x2D:
            if (i + 2 < len) {
              final n = bytes[i + 2];
              final underStr = switch (n) {
                1 || 49 => '细下划线 (1 dot)',
                2 || 50 => '粗下划线 (2 dots)',
                _ => '关闭下划线',
              };
              instructions.add(
                KoiDisassembledInstruction(
                  mnemonic: '[ESC - $n]',
                  description: '下划线: $underStr',
                  rawBytes: bytes.sublist(i, i + 3),
                ),
              );
              i += 3;
              continue;
            }

          // ESC M n (字体选择)
          case 0x4D:
            if (i + 2 < len) {
              final n = bytes[i + 2];
              final fontDesc = n == 0 ? 'Font A (12x24)' : 'Font B (9x17)';
              instructions.add(
                KoiDisassembledInstruction(
                  mnemonic: '[ESC M $n]',
                  description: '字体选择: $fontDesc',
                  rawBytes: bytes.sublist(i, i + 3),
                ),
              );
              i += 3;
              continue;
            }

          // ESC d n (进纸 n 行)
          case 0x64:
            if (i + 2 < len) {
              final n = bytes[i + 2];
              instructions.add(
                KoiDisassembledInstruction(
                  mnemonic: '[ESC d $n]',
                  description: '进纸 $n 行',
                  rawBytes: bytes.sublist(i, i + 3),
                ),
              );
              i += 3;
              continue;
            }

          // ESC t n (选择代码页)
          case 0x74:
            if (i + 2 < len) {
              final n = bytes[i + 2];
              if (!utf8Mode) page = pages[n];
              instructions.add(
                KoiDisassembledInstruction(
                  mnemonic: '[ESC t $n]',
                  description: '字符代码页: $n',
                  rawBytes: bytes.sublist(i, i + 3),
                ),
              );
              i += 3;
              continue;
            }

          // ESC B n t (蜂鸣器)
          case 0x42:
            if (i + 3 < len) {
              final n = bytes[i + 2];
              final t = bytes[i + 3];
              instructions.add(
                KoiDisassembledInstruction(
                  mnemonic: '[ESC B $n $t]',
                  description: '蜂鸣提示: 响 $n 次, 持续 ${t * 50}ms',
                  rawBytes: bytes.sublist(i, i + 4),
                ),
              );
              i += 4;
              continue;
            }

          // ESC p m t1 t2 (开启钱箱)
          case 0x70:
            if (i + 4 < len) {
              final m = bytes[i + 2];
              final t1 = bytes[i + 3];
              final t2 = bytes[i + 4];
              instructions.add(
                KoiDisassembledInstruction(
                  mnemonic: '[ESC p $m $t1 $t2]',
                  description: '打开钱箱: 针脚 ${m == 0 ? "Pin 2" : "Pin 5"}',
                  rawBytes: bytes.sublist(i, i + 5),
                ),
              );
              i += 5;
              continue;
            }

          // ESC 2 / ESC 3 (行间距)
          case 0x32:
            instructions.add(
              KoiDisassembledInstruction(
                mnemonic: '[ESC 2]',
                description: '恢复默认行间距',
                rawBytes: bytes.sublist(i, i + 2),
              ),
            );
            i += 2;
            continue;
          case 0x33:
            if (i + 2 < len) {
              final n = bytes[i + 2];
              instructions.add(
                KoiDisassembledInstruction(
                  mnemonic: '[ESC 3 $n]',
                  description: '设置行间距为 $n 点',
                  rawBytes: bytes.sublist(i, i + 3),
                ),
              );
              i += 3;
              continue;
            }

          // ESC * m nL nH (位图)
          case 0x2A:
            if (i + 4 < len) {
              final m = bytes[i + 2];
              final nL = bytes[i + 3];
              final nH = bytes[i + 4];
              final numDots = nL + nH * 256;
              final bytesPerCol = (m == 0 || m == 1) ? 1 : 3;
              final dataLen = numDots * bytesPerCol;
              final totalEnd = (i + 5 + dataLen).clamp(0, len);
              instructions.add(
                KoiDisassembledInstruction(
                  mnemonic: '[ESC * $m $numDots]',
                  description: '列格式位图 (模式 $m, 宽 $numDots 点, $dataLen 字节)',
                  rawBytes: bytes.sublist(i, totalEnd),
                ),
              );
              i = totalEnd;
              continue;
            }
        }
      }

      // 2. GS 指令 (0x1D)
      if (b == 0x1D && i + 1 < len) {
        final b2 = bytes[i + 1];
        switch (b2) {
          // GS ! n (字符大小)
          case 0x21:
            if (i + 2 < len) {
              final n = bytes[i + 2];
              final w = ((n >> 4) & 0x0F) + 1;
              final h = (n & 0x0F) + 1;
              instructions.add(
                KoiDisassembledInstruction(
                  mnemonic: '[GS ! $n]',
                  description: '字符倍率: 宽 ${w}x, 高 ${h}x',
                  rawBytes: bytes.sublist(i, i + 3),
                ),
              );
              i += 3;
              continue;
            }

          // GS B n (反白)
          case 0x42:
            if (i + 2 < len) {
              final n = bytes[i + 2];
              instructions.add(
                KoiDisassembledInstruction(
                  mnemonic: '[GS B $n]',
                  description: '反白打印: ${n != 0 ? "开启 (黑底白字)" : "关闭"}',
                  rawBytes: bytes.sublist(i, i + 3),
                ),
              );
              i += 3;
              continue;
            }

          // GS V m [n] (切纸)
          case 0x56:
            if (i + 2 < len) {
              final m = bytes[i + 2];
              if ((m == 65 || m == 66) && i + 3 < len) {
                final n = bytes[i + 3];
                instructions.add(
                  KoiDisassembledInstruction(
                    mnemonic: '[GS V $m $n]',
                    description: '走纸 $n 点后切纸 (${m == 65 ? "全切" : "半切"})',
                    rawBytes: bytes.sublist(i, i + 4),
                  ),
                );
                i += 4;
                continue;
              } else {
                final isFull = m == 0 || m == 48;
                final cutDesc = isFull ? '全切 (Full Cut)' : '半切 (Partial Cut)';
                instructions.add(
                  KoiDisassembledInstruction(
                    mnemonic: '[GS V $m]',
                    description: '切纸: $cutDesc',
                    rawBytes: bytes.sublist(i, i + 3),
                  ),
                );
                i += 3;
                continue;
              }
            }

          // GS L / GS W nL nH (左边距 / 打印区域宽度)
          case 0x4C:
          case 0x57:
            if (i + 3 < len) {
              final nL = bytes[i + 2];
              final nH = bytes[i + 3];
              final length = nL + nH * 256;
              final isMargin = b2 == 0x4C;
              instructions.add(
                KoiDisassembledInstruction(
                  mnemonic: '[GS ${isMargin ? 'L' : 'W'} $length]',
                  description: isMargin
                      ? '设置左边距: $length 点'
                      : '设置打印区域宽度: $length 水平单位',
                  rawBytes: bytes.sublist(i, i + 4),
                ),
              );
              i += 4;
              continue;
            }

          // GS H n (条码文字位置)
          case 0x48:
            if (i + 2 < len) {
              final n = bytes[i + 2];
              instructions.add(
                KoiDisassembledInstruction(
                  mnemonic: '[GS H $n]',
                  description: '条码文字位置: $n',
                  rawBytes: bytes.sublist(i, i + 3),
                ),
              );
              i += 3;
              continue;
            }

          // GS f n (条码字体)
          case 0x66:
            if (i + 2 < len) {
              final n = bytes[i + 2];
              final font = switch (n) {
                0 || 48 => 'Font A',
                1 || 49 => 'Font B',
                2 || 50 => 'Font C',
                3 || 51 => 'Font D',
                4 || 52 => 'Font E',
                97 => 'Special font A',
                98 => 'Special font B',
                _ => '未知字体 ($n)',
              };
              instructions.add(
                KoiDisassembledInstruction(
                  mnemonic: '[GS f $n]',
                  description: '条码文字字体: $font',
                  rawBytes: bytes.sublist(i, i + 3),
                ),
              );
              i += 3;
              continue;
            }

          // GS h n (条码高度)
          case 0x68:
            if (i + 2 < len) {
              final n = bytes[i + 2];
              instructions.add(
                KoiDisassembledInstruction(
                  mnemonic: '[GS h $n]',
                  description: '条码高度: $n 点',
                  rawBytes: bytes.sublist(i, i + 3),
                ),
              );
              i += 3;
              continue;
            }

          // GS w n (条码宽度)
          case 0x77:
            if (i + 2 < len) {
              final n = bytes[i + 2];
              instructions.add(
                KoiDisassembledInstruction(
                  mnemonic: '[GS w $n]',
                  description: '条码模块宽度: $n 点',
                  rawBytes: bytes.sublist(i, i + 3),
                ),
              );
              i += 3;
              continue;
            }

          // GS k (NUL-terminated or length-prefixed barcode)
          case 0x6B:
            if (i + 3 < len) {
              final m = bytes[i + 2];
              final nulTerminated = m >= 0 && m <= 6;
              final dataStart = i + (nulTerminated ? 3 : 4);
              final dataEnd = nulTerminated
                  ? bytes.indexOf(0, dataStart)
                  : dataStart + bytes[i + 3];
              if (dataEnd >= dataStart && dataEnd <= len) {
                final end = dataEnd + (nulTerminated ? 1 : 0);
                final code = ascii.decode(
                  bytes
                      .sublist(dataStart, dataEnd)
                      .where((byte) => byte >= 32 && byte <= 126)
                      .toList(),
                );
                final type = _barcodeTypeName(m);
                final length = dataEnd - dataStart;
                instructions.add(
                  KoiDisassembledInstruction(
                    mnemonic: nulTerminated ? '[GS k $m]' : '[GS k $m $length]',
                    description: '条码 ($type): "$code"',
                    rawBytes: bytes.sublist(i, end),
                  ),
                );
                i = end;
                continue;
              }
            }

          // GS ( k (two-dimensional symbols)
          case 0x28:
            if (i + 4 < len && bytes[i + 2] == 0x6B) {
              final pL = bytes[i + 3];
              final pH = bytes[i + 4];
              final end = i + 5 + pL + pH * 256;
              if (end > i + 6 && end <= len) {
                final cn = bytes[i + 5];
                final fn = bytes[i + 6];
                final symbol = switch (cn) {
                  48 => 'PDF417',
                  49 => 'QR 码',
                  50 => 'MaxiCode',
                  51 => 'GS1 DataBar',
                  52 => 'Composite',
                  53 => 'Aztec',
                  54 => 'DataMatrix',
                  _ => '二维符号 (CN $cn)',
                };
                final parameter = end > i + 7 ? bytes[i + 7].toString() : '?';
                final description = switch (fn) {
                  0x43 when cn == 49 => '设置 QR 码大小 (Module Size: $parameter)',
                  0x45 when cn == 49 => '设置 QR 纠错等级 ($parameter)',
                  0x50 => '写入 $symbol 数据',
                  0x51 => '触发打印 $symbol',
                  0x52 => '查询 $symbol 信息',
                  _ => '$symbol 操作 (FN $fn)',
                };
                instructions.add(
                  KoiDisassembledInstruction(
                    mnemonic: '[GS ( k FN_$fn]',
                    description: description,
                    rawBytes: bytes.sublist(i, end),
                  ),
                );
                i = end;
                continue;
              }
            }

          // GS v 0 (光栅位图)
          case 0x76:
            if (i + 7 < len && bytes[i + 2] == 0x30) {
              final m = bytes[i + 3];
              final xL = bytes[i + 4];
              final xH = bytes[i + 5];
              final yL = bytes[i + 6];
              final yH = bytes[i + 7];
              final widthBytes = xL + xH * 256;
              final heightDots = yL + yH * 256;
              final imgBytesCount = widthBytes * heightDots;
              final totalEnd = (i + 8 + imgBytesCount).clamp(0, len);
              final imgW = widthBytes * 8;
              instructions.add(
                KoiDisassembledInstruction(
                  mnemonic: '[GS v 0 $widthBytes x $heightDots]',
                  description:
                      '光栅位图: ${imgW}x$heightDots 点阵 ($imgBytesCount 字节, 模式 $m)',
                  rawBytes: bytes.sublist(i, totalEnd),
                ),
              );
              i = totalEnd;
              continue;
            }
        }
      }

      // 3. FS 汉字指令 (0x1C)
      if (b == 0x1C && i + 1 < len) {
        final b2 = bytes[i + 1];
        if (b2 == 0x28 && i + 6 < len) {
          switch (bytes.sublist(i + 2, i + 7)) {
            case [0x43, 2, 0, 48, final mode && (1 || 2 || 49 || 50)]:
              utf8Mode = mode == 2 || mode == 50;
              instructions.add(
                KoiDisassembledInstruction(
                  mnemonic: '[FS ( C 48 $mode]',
                  description: utf8Mode ? '字符编码: UTF-8' : '字符编码: 非 Unicode',
                  rawBytes: bytes.sublist(i, i + 7),
                ),
              );
              i += 7;
              continue;
          }
        }
        if (b2 == 0x26) {
          kanji = true;
          instructions.add(
            KoiDisassembledInstruction(
              mnemonic: '[FS &]',
              description: '开启汉字模式 (Kanji ON)',
              rawBytes: bytes.sublist(i, i + 2),
            ),
          );
          i += 2;
          continue;
        } else if (b2 == 0x2E) {
          kanji = false;
          instructions.add(
            KoiDisassembledInstruction(
              mnemonic: '[FS .]',
              description: '关闭汉字模式 (Kanji OFF)',
              rawBytes: bytes.sublist(i, i + 2),
            ),
          );
          i += 2;
          continue;
        }
      }

      // 4. DLE EOT n [a]
      if (b == 0x10 && i + 2 < len && bytes[i + 1] == 0x04) {
        final n = bytes[i + 2];
        final extended = n == 7 || n == 8 || n == 18;
        final end = i + (extended ? 4 : 3);
        if (end <= len) {
          final argument = extended ? ' ${bytes[i + 3]}' : '';
          final queryDesc = switch (n) {
            1 => '查询打印机在线状态',
            2 => '查询离线原因',
            3 => '查询错误状态',
            4 => '查询纸张传感器状态',
            7 => '查询墨盒状态',
            8 => '查询标签剥离或取纸状态',
            18 => '查询接口或客显状态',
            _ => '状态查询 n=$n',
          };
          instructions.add(
            KoiDisassembledInstruction(
              mnemonic: '[DLE EOT $n$argument]',
              description: queryDesc,
              rawBytes: bytes.sublist(i, end),
            ),
          );
          i = end;
          continue;
        }
      }

      // 5. 单字节换行 / 回车
      if (b == 0x0A) {
        instructions.add(
          const KoiDisassembledInstruction(
            mnemonic: '[LF]',
            description: '换行 (Line Feed)',
            rawBytes: [0x0A],
          ),
        );
        i++;
        continue;
      }
      if (b == 0x0D) {
        instructions.add(
          const KoiDisassembledInstruction(
            mnemonic: '[CR]',
            description: '回车 (Carriage Return)',
            rawBytes: [0x0D],
          ),
        );
        i++;
        continue;
      }

      // 6. 连贯文本流 (收集连续非控制字符)
      final textBytes = <int>[];
      final startIdx = i;
      while (i < len) {
        final cur = bytes[i];
        // 遇到控制前缀时停止
        if (cur == 0x1B ||
            cur == 0x1D ||
            cur == 0x1C ||
            cur == 0x10 ||
            cur == 0x0A ||
            cur == 0x0D) {
          break;
        }
        textBytes.add(cur);
        i++;
      }

      if (textBytes.isNotEmpty) {
        String decodedText;
        try {
          final active = kanji ? KoiCodePage.gbk : page;
          decodedText = utf8Mode
              ? utf8.decode(textBytes)
              : active == null
              ? latin1.decode(textBytes)
              : koiDecodeCodePage(textBytes, active);
        } on Object catch (_) {
          decodedText = latin1.decode(textBytes, allowInvalid: true);
        }

        instructions.add(
          KoiDisassembledInstruction(
            mnemonic: '"$decodedText"',
            description: '打印文本 (${textBytes.length} 字节)',
            rawBytes: bytes.sublist(startIdx, i),
            textContent: decodedText,
          ),
        );
      } else {
        // 未知或截断的控制前缀不能留在当前位置，否则外层循环不会推进。
        final controlByte = b.toRadixString(16).padLeft(2, '0').toUpperCase();
        instructions.add(
          KoiDisassembledInstruction(
            mnemonic: '[UNKNOWN 0x$controlByte]',
            description: '未知或不完整的控制指令',
            rawBytes: bytes.sublist(startIdx, startIdx + 1),
          ),
        );
        i++;
      }
    }

    return instructions;
  }

  static String _barcodeTypeName(int typeCode) {
    return switch (typeCode) {
      0 || 65 => 'UPC-A',
      1 || 66 => 'UPC-E',
      2 || 67 => 'JAN13/EAN13',
      3 || 68 => 'JAN8/EAN8',
      4 || 69 => 'CODE39',
      5 || 70 => 'ITF',
      6 || 71 => 'CODABAR',
      72 => 'CODE93',
      73 || 79 => 'CODE128',
      74 => 'GS1-128',
      75 => 'GS1 DataBar Omnidirectional',
      76 => 'GS1 DataBar Truncated',
      77 => 'GS1 DataBar Limited',
      78 => 'GS1 DataBar Expanded',
      _ => 'Type $typeCode',
    };
  }
}
