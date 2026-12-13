import 'dart:convert';
import 'dart:math' as math;

import 'package:image/image.dart' as img;
import 'package:koi_printer_command/src/encoding/koi_gbk.dart';
import 'package:koi_printer_command/src/encoding/koi_wire_integer.dart';
import 'package:koi_printer_command/src/model/koi_print_document.dart';
import 'package:koi_printer_command/src/model/koi_print_element.dart';
import 'package:koi_printer_command/src/model/koi_types.dart';
import 'package:koi_printer_command/src/renderer/koi_codepage.dart';
import 'package:koi_printer_command/src/renderer/koi_command_renderer.dart';
import 'package:koi_printer_command/src/renderer/koi_esc_pos_capabilities.dart';
import 'package:koi_printer_command/src/renderer/koi_layout.dart';
import 'package:koi_printer_command/src/renderer/koi_render_result.dart';

// ══════════════════════════════════════════════════════════
// ESC/POS 常量 — 直接使用字节, 不依赖字符串编码
// ══════════════════════════════════════════════════════════
const _esc = 0x1B;
const _gs = 0x1D;
const _fs = 0x1C;
// 初始化
const List<int> _cmdInit = [_esc, 0x40]; // ESC @

// 对齐
const List<int> _cmdAlignLeft = [_esc, 0x61, 0x00]; // ESC a 0
const List<int> _cmdAlignCenter = [_esc, 0x61, 0x01]; // ESC a 1
const List<int> _cmdAlignRight = [_esc, 0x61, 0x02]; // ESC a 2

// 字体样式
const List<int> _cmdBoldOn = [_esc, 0x45, 0x01]; // ESC E 1
const List<int> _cmdBoldOff = [_esc, 0x45, 0x00]; // ESC E 0
const List<int> _cmdUnderlineOn = [_esc, 0x2D, 0x01]; // ESC - 1
const List<int> _cmdUnderlineOff = [_esc, 0x2D, 0x00]; // ESC - 0
const List<int> _cmdReverseOn = [_gs, 0x42, 0x01]; // GS B 1
const List<int> _cmdReverseOff = [_gs, 0x42, 0x00]; // GS B 0

// 字体选择
const List<int> _cmdFontA = [_esc, 0x4D, 0x00]; // ESC M 0
const List<int> _cmdFontB = [_esc, 0x4D, 0x01]; // ESC M 1

// 字符大小 GS !
const List<int> _cmdSizePrefix = [_gs, 0x21]; // GS ! n

// 切纸
const List<int> _cmdCutFull = [_gs, 0x56, 0x30]; // GS V '0'
const List<int> _cmdCutPartial = [_gs, 0x56, 0x31]; // GS V '1'

// 换行
const _newLine = [0x0A]; // \n

// 中文模式
const List<int> _cmdKanjiOn = [_fs, 0x26]; // FS &
const List<int> _cmdKanjiOff = [_fs, 0x2E]; // FS .

// 蜂鸣器
const List<int> _cmdBeep = [_esc, 0x42]; // ESC B count duration

// 钱箱
const List<int> _cmdDrawerPin2 = [_esc, 0x70, 0x00, 0x30, 0x30]; // ESC p 0
const List<int> _cmdDrawerPin5 = [_esc, 0x70, 0x01, 0x30, 0x30]; // ESC p 1

// 进纸
const List<int> _cmdFeedN = [_esc, 0x64]; // ESC d n

// 左边距
const List<int> _cmdLeftMargin = [_gs, 0x4C]; // GS L nL nH
const List<int> _cmdPrintWidth = [_gs, 0x57]; // GS W nL nH

// 代码页
const List<int> _cmdCodePage = [_esc, 0x74]; // ESC t n

// QR 码头部
const List<int> _cmdQrHeader = [_gs, 0x28, 0x6B]; // GS ( k
const List<int> _cmdQrModel2 = [..._cmdQrHeader, 4, 0, 49, 65, 50, 0];

// 光栅图像
const List<int> _cmdRasterImg = [_gs, 0x76, 0x30]; // GS v 0

/// ESC/POS 指令渲染器。
/// Converts [KoiTicketDocument] (flow layout) into ESC/POS byte sequences.
///
/// 支持功能: 文本/多列/QR(6策略)/条码/图片/分隔线/切纸/蜂鸣/钱箱。
/// 来源: 旧 EscPosGenerator (904 LOC, 8 文件) 的逻辑重组。
class KoiEscPosRenderer implements KoiCommandRenderer {
  /// 创建 ESC/POS 渲染器。
  ///
  /// [defaultStrategy] 默认 QR 渲染策略, 可被元素级别覆盖。
  const KoiEscPosRenderer({
    this.defaultStrategy = KoiQrRenderStrategy.normal,
    this.textCodePage = KoiCodePage.gbk,
    this.capabilities = const KoiEscPosCapabilities(),
    this.supportsNativeQr = true,
  });

  /// Controls text code page.
  final KoiCodePage textCodePage;

  /// 默认 QR 码渲染策略。
  final KoiQrRenderStrategy defaultStrategy;

  /// Limits and code tables verified for the selected printer.
  final KoiEscPosCapabilities capabilities;

  /// An unconfigured QR uses the image path when native QR is unavailable.
  final bool supportsNativeQr;

  @override
  KoiCommandProtocol get protocol => KoiCommandProtocol.escPos;

  @override
  KoiRenderResult render(
    KoiPrintDocument document, {
    KoiRenderContext? context,
    KoiQrRenderStrategy? qrStrategy,
    int? dotsPerLine,
  }) => koiCompile(
    document,
    protocol,
    () {
      final ticket = document as KoiTicketDocument;
      return KoiEscPosRenderer(
        defaultStrategy: defaultStrategy,
        capabilities: capabilities,
        supportsNativeQr: supportsNativeQr,
        textCodePage: ticket.codePage,
      )._render(
        ticket,
        qrStrategy: qrStrategy ?? context?.qrStrategy,
        dotsPerLine: dotsPerLine ?? context?.dotsPerLine,
        forceQrStrategy: qrStrategy != null,
      );
    },
    dotsPerLine: dotsPerLine ?? context?.dotsPerLine,
    qrStrategy: qrStrategy ?? context?.qrStrategy ?? defaultStrategy,
    forceQrStrategy: qrStrategy != null,
    supportsNativeQr: supportsNativeQr,
    escPosCapabilities: capabilities,
  );

  List<List<int>> _render(
    KoiTicketDocument document, {
    KoiQrRenderStrategy? qrStrategy,
    int? dotsPerLine,
    bool forceQrStrategy = false,
  }) {
    final ticketDoc = dotsPerLine == null
        ? document
        : document.copyWith(
            paperSize: KoiPaperSize(
              widthMm: document.paperSize.widthMm,
              widthDots: dotsPerLine,
              dpi: document.paperSize.dpi,
            ),
          );

    // qrStrategy 来自 KoiPrinterProfile.bestQrStrategy, 优先级最高
    final effectiveQrStrategy = qrStrategy ?? defaultStrategy;
    final chunks = <List<int>>[];
    final bytes = <int>[..._cmdInit, ..._selectCodePage()];

    final printWidth = ticketDoc.paperSize.widthDots;
    var leftMargin = 0;
    // koiCompile rejects unexpanded templates before dispatch.
    for (final Object element in ticketDoc.elements) {
      switch (element) {
        case KoiTextElement():
          bytes.addAll(_renderText(element, ticketDoc.paperSize));
        case KoiTextRowElement():
          bytes.addAll(_renderTextRow(element, printWidth - leftMargin));
        case KoiQrCodeElement():
          final qrChunks = _renderQrCode(
            element,
            effectiveQrStrategy,
            forceQrStrategy,
            printWidth: printWidth,
            leftMargin: leftMargin,
          );
          if (qrChunks.length == 1) {
            bytes.addAll(qrChunks.first);
          } else {
            if (bytes.isNotEmpty) {
              chunks.add(List<int>.from(bytes));
              bytes.clear();
            }
            chunks.addAll(qrChunks);
          }
        case KoiBarcodeElement():
          bytes.addAll(
            _renderBarcode(
              element,
              printWidth: printWidth,
              leftMargin: leftMargin,
            ),
          );
        case KoiTicketImageElement():
          bytes.addAll(_renderImage(element, printWidth - leftMargin));
        case KoiDividerElement():
          bytes.addAll(_renderDivider(element, printWidth - leftMargin));
        case KoiSpacerElement():
          bytes.addAll(_renderSpacer(element));
        case KoiCutElement():
          bytes.addAll(_renderCut(element));
        case KoiBeepElement():
          bytes.addAll(_renderBeep(element));
        case KoiCashDrawerElement():
          bytes.addAll(_renderCashDrawer(element));
        case KoiLeftMarginElement():
          leftMargin = element.dots.clamp(0, 65535);
          bytes.addAll(_renderLeftMargin(element));
        case KoiRawBytesElement():
          bytes.addAll(element.bytes);
      }
    }

    // 将剩余字节加入
    if (bytes.isNotEmpty) {
      chunks.add(bytes);
    }

    return chunks;
  }

  // ══════════════════════════════════════════════════════════
  // 文本渲染
  // ══════════════════════════════════════════════════════════

  List<int> _renderText(KoiTextElement element, KoiPaperSize paperSize) {
    return <int>[
      ..._alignCmd(element.align),
      ..._styleCmd(
        bold: element.bold,
        underline: element.underline,
        underlineStyle: element.underlineStyle,
        reverse: element.reverse,
        size: element.size,
        widthSize: element.widthSize,
        heightSize: element.heightSize,
        font: element.font,
      ),
      ..._encodeText(element.text),
      ..._newLine,
      ..._resetStyle(),
    ];
  }

  // ══════════════════════════════════════════════════════════
  // 多列文本
  // ══════════════════════════════════════════════════════════

  List<int> _renderTextRow(KoiTextRowElement element, int widthDots) {
    final segments = KoiLayoutPlanner.columns(
      element,
      widthDots,
      codePage: textCodePage,
    );
    return [
      ..._cmdAlignLeft,
      for (var i = 0; i < segments.length; i++) ...[
        ..._cmdBoldOn.take(element.columns[i].bold ? 3 : 0),
        ..._encodeText(segments[i]),
        ..._cmdBoldOff,
      ],
      ..._newLine,
    ];
  }

  // ══════════════════════════════════════════════════════════
  // QR 码渲染 (6 种策略)
  // ══════════════════════════════════════════════════════════

  List<List<int>> _renderQrCode(
    KoiQrCodeElement element,
    KoiQrRenderStrategy profileStrategy,
    bool forceQrStrategy, {
    required int printWidth,
    required int leftMargin,
  }) {
    final (:strategy, :payloadRaster, supported: _) = koiEscPosQrPlan(
      element,
      profileStrategy,
      forceQrStrategy,
      supportsNativeQr: supportsNativeQr,
    );

    return switch (strategy) {
      KoiQrRenderStrategy.normal => [
        _qrNormal(element, printWidth: printWidth, leftMargin: leftMargin),
      ],
      KoiQrRenderStrategy.legend => _qrLegend(
        element,
        printWidth: printWidth,
        leftMargin: leftMargin,
      ),
      KoiQrRenderStrategy.original => [_qrOriginal(element)],
      KoiQrRenderStrategy.zk => [_qrZk(element)],
      KoiQrRenderStrategy.img => [
        _qrAsImage(element, printWidth - leftMargin, payloadRaster),
      ],
      KoiQrRenderStrategy.barcode => [
        _renderBarcode(
          KoiBarcodeElement(data: element.data, align: element.align),
          printWidth: printWidth,
          leftMargin: leftMargin,
        ),
      ],
    };
  }

  List<int> _qrPayload(KoiQrCodeElement element) =>
      element.rawData ??
      (element.encoding == KoiQrEncoding.gbk
          ? koiGbk.encode(element.data)
          : utf8.encode(element.data));

  /// 标准 QR (GS ( k) — 大多数现代打印机。
  /// 来源: 旧 QRCode 类。
  List<int> _qrNormal(
    KoiQrCodeElement element, {
    required int printWidth,
    required int leftMargin,
  }) {
    final textBytes = _qrPayload(element);
    final dataLen = textBytes.length + 3;
    final quiet = KoiLayoutPlanner.qrQuietZoneModules * element.size.value;

    return <int>[
      ..._feedDots(quiet),
      ..._symbolArea(printWidth, leftMargin, quiet: quiet),
      ..._alignCmd(element.align),
      if (capabilities.selectQrModel2) ..._cmdQrModel2,
      ..._cmdQrHeader,
      0x03,
      0x00,
      0x31,
      0x43,
      element.size.value,
      ..._cmdQrHeader,
      0x03,
      0x00,
      0x31,
      0x45,
      element.correction.value,
      ..._cmdQrHeader,
      dataLen & 0xFF,
      (dataLen >> 8) & 0xFF,
      0x31,
      0x50,
      0x30,
      ...textBytes,
      // Function 182 sends a reply and belongs in a separate query, if used.
      ..._cmdQrHeader,
      0x03,
      0x00,
      0x31,
      0x51,
      0x30,
      ..._symbolArea(printWidth, leftMargin),
      ..._feedDots(quiet),
    ]
    // FN 167: 设置 QR 模块大小
    // FN 169: 设置纠错等级
    // FN 180: 存储数据
    // FN 181: 打印 QR 码
    ;
  }

  /// V1 老台式机 — 需分块发送 (partition)。
  /// 来源: 旧 QRCodeV1 类。
  List<List<int>> _qrLegend(
    KoiQrCodeElement element, {
    required int printWidth,
    required int leftMargin,
  }) {
    final chunks = <List<int>>[];
    final textBytes = _qrPayload(element);
    final quiet = KoiLayoutPlanner.qrQuietZoneModules * element.size.value;

    // 初始化
    chunks
      ..add([_esc, 0x40])
      ..add(_feedDots(quiet))
      ..add(_symbolArea(printWidth, leftMargin, quiet: quiet));
    if (capabilities.selectQrModel2) chunks.add(_cmdQrModel2);
    chunks
      // 设置 QR 大小
      ..add([_gs, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x43, element.size.value])
      // 设置纠错等级
      ..add([
        _gs,
        0x28,
        0x6B,
        0x03,
        0x00,
        0x31,
        0x45,
        element.correction.value,
      ]);

    // 存储数据 (头部)
    final dataLen = textBytes.length + 3;
    chunks.add([
      _gs,
      0x28,
      0x6B,
      dataLen & 0xFF,
      (dataLen >> 8) & 0xFF,
      0x31,
      0x50,
      0x30,
    ]);

    // 数据分块 (每 20 字节一块)
    const chunkSize = 20;
    for (var i = 0; i < textBytes.length; i += chunkSize) {
      final end = (i + chunkSize > textBytes.length)
          ? textBytes.length
          : i + chunkSize;
      chunks.add(textBytes.sublist(i, end).toList());
    }

    // Keep the legacy partitioned print stream write-only.
    chunks
      ..add(_alignCmd(element.align))
      ..add([_gs, 0x28, 0x6B, 0x03, 0x00, 0x31, 0x51, 0x30])
      // 重置
      ..add([_gs, 0x40])
      ..add(_selectCodePage())
      ..add(_symbolArea(printWidth, leftMargin))
      ..add(_feedDots(quiet));

    return chunks;
  }

  /// V2 老便携 (2019前) — 简化指令。
  /// 来源: 旧 QRCodeV2 类。
  List<int> _qrOriginal(KoiQrCodeElement element) {
    final textBytes = _qrPayload(element);

    return <int>[
      _esc,
      0x61,
      0x01,
      _gs,
      0x77,
      element.size.value,
      _gs,
      0x6B,
      0x61,
      0x06,
      0x02,
      textBytes.length,
      0x00,
      ...textBytes,
    ]
    // 居中
    // QR 大小
    ;
  }

  /// 芝科 XT-423 — GBK 编码。
  /// 来源: 旧 QRCodeXT423 类。
  List<int> _qrZk(KoiQrCodeElement element) {
    final textBytes = koiGbk.encode(element.data);
    final strLen = textBytes.length;

    return <int>[
      _esc,
      0x61,
      0x01,
      _gs,
      0x77,
      element.size.value,
      _gs,
      0x5A,
      0x02,
      _esc,
      0x5A,
      0x00,
      0x01,
      0x00,
      strLen & 0x00FF,
      strLen ~/ 256,
      ...textBytes,
    ]
    // 居中
    // 条码宽度
    ;
  }

  /// 降级为图片 — 使用 zxing2 生成 QR 矩阵, 转 image 库光栅化。
  /// 来源: 旧 addQRAllInOne() → img 分支。
  List<int> _qrAsImage(
    KoiQrCodeElement element,
    int availableDots,
    bool payloadRaster,
  ) {
    final raster = payloadRaster
        ? KoiLayoutPlanner.qrPayloadImage(
            _qrPayload(element),
            correction: element.correction,
            moduleDots: element.size.value,
          )
        : KoiLayoutPlanner.qrImage(
            element.data,
            correction: element.correction,
            moduleDots: element.size.value,
          );
    return _renderImage(
      KoiTicketImageElement(
        imageBytes: raster.bytes,
        width: raster.widthDots,
        align: element.align,
        renderMode: capabilities.qrImageMode!,
      ),
      availableDots,
    );
  }

  // ══════════════════════════════════════════════════════════
  // 条码渲染
  // ══════════════════════════════════════════════════════════

  List<int> _renderBarcode(
    KoiBarcodeElement element, {
    required int printWidth,
    required int leftMargin,
  }) {
    List<int> barcodeData = utf8.encode(element.data);
    final barcodeType = _barcodeTypeValue(element.type);

    if (element.type == KoiBarcodeType.code128) {
      // CODE128 needs a starting code set.
      // '{B' is usually a safe default for standard ASCII.
      if (barcodeData.isEmpty || barcodeData[0] != 0x7B) {
        barcodeData = [0x7B, 0x42, ...barcodeData];
      }
    }

    final bars = capabilities.barcodeWidths[element.width];
    final quiet = KoiLayoutPlanner.barcodeQuietZones(
      element.type,
      bars?.narrow ?? element.width,
    );
    // GS w can make wide bars materially larger than the validation lower
    // bound. Keep the full area when a common 3:1 ratio could consume the
    // proposed inset. Otherwise the printer could omit a barcode that fits.
    final pattern = KoiLayoutPlanner.barcodePatternDots(
      element,
      narrowBarDots: bars?.narrow,
      wideBarDots: bars?.wide ?? 3 * element.width,
    );
    final fitsInset =
        pattern + quiet.left + quiet.right <= printWidth - leftMargin;
    return <int>[
      ..._symbolArea(
        printWidth,
        leftMargin,
        quiet: fitsInset ? quiet.left : 0,
        quietRight: fitsInset ? quiet.right : 0,
      ),
      ..._alignCmd(element.align),
      _gs,
      0x48,
      _hriPositionValue(element.textPosition),
      _gs,
      0x66,
      if (element.font == KoiFontType.fontB) 1 else 0,
      _gs,
      0x68,
      element.height & 0xFF,
      _gs,
      0x77,
      element.width & 0xFF,
      _gs,
      0x6B,
      barcodeType,
      barcodeData.length,
      ...barcodeData,
      ..._symbolArea(printWidth, leftMargin),
    ]
    // HRI 文字位置
    // HRI 字体选择
    // 条码高度
    // 条码宽度
    ;
  }

  int _hriPositionValue(KoiBarcodeTextPosition pos) {
    return switch (pos) {
      KoiBarcodeTextPosition.none => 0,
      KoiBarcodeTextPosition.above => 1,
      KoiBarcodeTextPosition.below => 2,
      KoiBarcodeTextPosition.both => 3,
    };
  }

  int _barcodeTypeValue(KoiBarcodeType type) {
    return switch (type) {
      KoiBarcodeType.upcA => 65,
      KoiBarcodeType.upcE => 66,
      KoiBarcodeType.jan13 => 67,
      KoiBarcodeType.jan8 => 68,
      KoiBarcodeType.code39 => 69,
      KoiBarcodeType.itf => 70,
      KoiBarcodeType.codabar => 71,
      KoiBarcodeType.code93 => 72,
      KoiBarcodeType.code128 => 73,
    };
  }

  // ══════════════════════════════════════════════════════════
  // 图片渲染 (光栅化)
  // ══════════════════════════════════════════════════════════

  List<int> _renderImage(KoiTicketImageElement element, int availableDots) {
    final mode = element.renderMode;
    final image = koiNormalizeImage(
      element.imageBytes,
      width: capabilities.imageWidth(
        mode,
        availableDots,
        requestedDots: element.width,
      ),
      threshold: element.threshold,
      dither: element.ditherMode,
    );
    final bytes = <int>[..._alignCmd(element.align)];
    if (mode == KoiImageRenderMode.bitImage) {
      const lineHeight = 24;
      bytes.addAll([_esc, 0x33, lineHeight]);
      for (final strip in _toColumnFormat(image, lineHeight)) {
        bytes
          ..addAll([_esc, 0x2A, 33])
          ..addAll(koiUnsignedLittleEndian(image.width, 2))
          ..addAll(strip)
          ..addAll(_newLine);
      }
      return bytes..addAll([_esc, 0x32]);
    }

    final rasterData = _toRasterFormat(image);
    final widthBytes = (image.width + 7) ~/ 8;
    final graphics = mode == KoiImageRenderMode.graphics;
    final rowsPerBlock = math.min(
      graphics ? (65535 - 10) ~/ widthBytes : 65535,
      capabilities.maxRasterRows ?? 65535,
    );
    for (var y = 0; y < image.height; y += rowsPerBlock) {
      final rows = math.min(image.height - y, rowsPerBlock);
      final band = rasterData.sublist(y * widthBytes, (y + rows) * widthBytes);
      if (graphics) {
        bytes
          ..addAll([_gs, 0x28, 0x4C])
          ..addAll(koiUnsignedLittleEndian(band.length + 10, 2))
          ..addAll([48, 112, 48, 1, 1, 49])
          ..addAll(koiUnsignedLittleEndian(image.width, 2))
          ..addAll(koiUnsignedLittleEndian(rows, 2))
          ..addAll(band)
          ..addAll([_gs, 0x28, 0x4C, 2, 0, 48, 50]);
      } else {
        bytes
          ..addAll(_cmdRasterImg)
          ..add(0)
          ..addAll(koiUnsignedLittleEndian(widthBytes, 2))
          ..addAll(koiUnsignedLittleEndian(rows, 2))
          ..addAll(band);
      }
    }
    return bytes;
  }

  /// 图片光栅化 — 单次遍历 O(N) 高效实现 (阈值二值化)。
  /// 支持任意格式的 img.Image (含调色板、单色、透明背景等)。
  List<int> _toRasterFormat(img.Image imgSrc, [int threshold = 128]) {
    // 强制归一化为 8-bit RGBA 格式。
    // 如果不进行转换，对于 1-bit 单色位图，getPixel() 会返回未归一化的值（如 p.a 永远为 0，最大通道值为 1），
    // 导致后续 p.a >= 128 的判断永远为 false，最终打印出一张完全空白的图片。
    final image = imgSrc.convert(format: img.Format.uint8, numChannels: 4);

    final widthPx = image.width;
    final heightPx = image.height;

    // 目标宽度必须是 8 的倍数 (1 byte = 8 dots)
    final targetWidth = (widthPx + 7) ~/ 8 * 8;
    final rasterBytes = <int>[];

    for (var y = 0; y < heightPx; y++) {
      for (var x = 0; x < targetWidth; x += 8) {
        var byteVal = 0;
        for (var bit = 0; bit < 8; bit++) {
          final realX = x + bit;
          if (realX < widthPx) {
            final p = image.getPixel(realX, y);

            // 计算灰度值 (Luminance: 0.299*R + 0.587*G + 0.114*B)
            final lum = (p.r * 299 + p.g * 587 + p.b * 114) ~/ 1000;

            // 热敏打印逻辑:
            // 1. 忽略透明像素 (alpha < 128 当作白纸)
            // 2. 较暗的像素打印黑点 (luminance < threshold 打点)
            if (p.a >= 128 && lum < threshold) {
              byteVal |= 1 << (7 - bit);
            }
          }
        }
        rasterBytes.add(byteVal);
      }
    }

    return rasterBytes;
  }

  /// 图片光栅化 — Floyd-Steinberg 误差扩散二值化。

  /// 图片列格式化 (ESC * 专用)
  List<List<int>> _toColumnFormat(img.Image imgSrc, int lineHeight) {
    final image = imgSrc.convert(format: img.Format.uint8, numChannels: 4);
    final widthPx = image.width;
    final heightPx = image.height;
    final blobs = <List<int>>[];

    for (var y = 0; y < heightPx; y += lineHeight) {
      final blob = <int>[];
      for (var x = 0; x < widthPx; ++x) {
        for (var b = 0; b < lineHeight ~/ 8; ++b) {
          var byteVal = 0;
          for (var bit = 0; bit < 8; ++bit) {
            final realY = y + b * 8 + bit;
            if (realY < heightPx) {
              final p = image.getPixel(x, realY);
              final lum = (p.r * 299 + p.g * 587 + p.b * 114) ~/ 1000;
              if (p.a >= 128 && lum < 128) {
                byteVal |= 1 << (7 - bit);
              }
            }
          }
          blob.add(byteVal);
        }
      }
      blobs.add(blob);
    }
    return blobs;
  }

  // ══════════════════════════════════════════════════════════
  // 分隔线 / 空行 / 切纸
  // ══════════════════════════════════════════════════════════

  List<int> _renderDivider(KoiDividerElement element, int widthDots) {
    final line = KoiLayoutPlanner.divider(
      element,
      widthDots,
      codePage: textCodePage,
    );
    return [..._cmdAlignLeft, ..._encodeText(line), ..._newLine];
  }

  List<int> _renderSpacer(KoiSpacerElement element) {
    // 使用 ESC d (进纸 N 行) 替代多个 LF
    if (element.lines <= 0) return [];
    return [..._cmdFeedN, element.lines & 0xFF];
  }

  List<int> _renderCut(KoiCutElement element) {
    final bytes = <int>[];

    // 切纸前自动走纸: 打印头到切刀有物理距离, 需要先走纸确保内容越过切刀位置。
    // 与旧版 SDK (emptyLines before cut) 逻辑一致。
    if (element.feedLines > 0) {
      bytes.addAll([..._cmdFeedN, element.feedLines & 0xFF]);
    }

    bytes.addAll(switch (element.mode) {
      KoiCutMode.full => _cmdCutFull,
      KoiCutMode.partial => _cmdCutPartial,
    });

    return bytes;
  }

  // ══════════════════════════════════════════════════════════
  // 工具方法
  // ══════════════════════════════════════════════════════════

  List<int> _selectCodePage() => [
    ..._cmdCodePage,
    capabilities.codePageSlots[textCodePage] ?? textCodePage.value,
  ];

  /// 文本编码 (中英文混排自动处理)。
  /// 来源: 旧 _encode + _mixedKanji 逻辑合并。
  List<int> _encodeText(String text) {
    if (textCodePage != KoiCodePage.gbk) {
      return koiEncodeCodePage(text, textCodePage);
    }
    final bytes = <int>[];
    var isInKanjiMode = false;

    for (var i = 0; i < text.length; i++) {
      var ch = text[i];
      // 将半角 ¥ (U+00A5) 替换为全角 ￥ (U+FFE5) 以保证 GBK 安全编码，防止单字节 0xA5 导致打印机解析奔溃
      if (ch == '¥') {
        ch = '￥';
      }
      final isChinese = ch.codeUnitAt(0) > 127;

      if (isChinese && !isInKanjiMode) {
        bytes.addAll(_cmdKanjiOn);
        isInKanjiMode = true;
      } else if (!isChinese && isInKanjiMode) {
        bytes.addAll(_cmdKanjiOff);
        isInKanjiMode = false;
      }

      if (isChinese) {
        bytes.addAll(koiGbk.encode(ch));
      } else {
        bytes.add(ch.codeUnitAt(0));
      }
    }

    // 退出 Kanji 模式
    if (isInKanjiMode) {
      bytes.addAll(_cmdKanjiOff);
    }

    return bytes;
  }

  /// 对齐指令。
  List<int> _alignCmd(KoiTextAlign align) {
    return switch (align) {
      KoiTextAlign.left => _cmdAlignLeft,
      KoiTextAlign.center => _cmdAlignCenter,
      KoiTextAlign.right => _cmdAlignRight,
    };
  }

  /// 样式指令。
  List<int> _styleCmd({
    required bool bold,
    required bool underline,
    required KoiUnderlineStyle underlineStyle,
    required bool reverse,
    required KoiTextSize size,
    required KoiFontType font,
    KoiTextSize? widthSize,
    KoiTextSize? heightSize,
  }) {
    final bytes = <int>[];

    // 字体选择
    if (font == KoiFontType.fontB) {
      bytes.addAll(_cmdFontB);
    }

    if (bold) bytes.addAll(_cmdBoldOn);

    // 下划线: underlineStyle 优先于 underline bool
    if (underlineStyle != KoiUnderlineStyle.none) {
      bytes.addAll([
        _esc,
        0x2D,
        if (underlineStyle == KoiUnderlineStyle.thick) 2 else 1,
      ]);
    } else if (underline) {
      bytes.addAll(_cmdUnderlineOn);
    }

    if (reverse) bytes.addAll(_cmdReverseOn);

    // 字符大小: GS ! n  (n = (width-1) * 16 + (height-1))
    // 支持独立宽高设置
    final w = widthSize?.value ?? size.value;
    final h = heightSize?.value ?? size.value;
    if (w != 1 || h != 1) {
      final n = (w - 1) * 16 + (h - 1);
      bytes.addAll([..._cmdSizePrefix, n]);
    }

    return bytes;
  }

  /// 重置样式到默认。
  List<int> _resetStyle() {
    return [
      ..._cmdFontA,
      ..._cmdBoldOff,
      ..._cmdUnderlineOff,
      ..._cmdReverseOff,
      ..._cmdSizePrefix, 0x00, // size 1x1
    ];
  }

  // ════════════════════════════════════════════════════════
  // 蜂鸣器 / 钱箱
  // ════════════════════════════════════════════════════════

  /// ESC B 蜂鸣器。
  List<int> _renderBeep(KoiBeepElement element) {
    // ESC B n t  (n=次数, t=持续时间 50ms单位)
    final count = element.count.clamp(1, 9);
    final duration = (element.durationMs / 50).round().clamp(1, 9);
    return [..._cmdBeep, count, duration];
  }

  /// ESC p 钱箱开启。
  List<int> _renderCashDrawer(KoiCashDrawerElement element) {
    return switch (element.pin) {
      KoiCashDrawerPin.pin2 => _cmdDrawerPin2,
      KoiCashDrawerPin.pin5 => _cmdDrawerPin5,
    };
  }

  /// GS L nL nH 左边距。
  List<int> _renderLeftMargin(KoiLeftMarginElement element) {
    return [
      ..._cmdLeftMargin,
      ...koiUnsignedLittleEndian(element.dots.clamp(0, 65535), 2),
    ];
  }

  List<int> _symbolArea(
    int printWidth,
    int leftMargin, {
    int quiet = 0,
    int? quietRight,
  }) => [
    ..._cmdLeftMargin,
    ...koiUnsignedLittleEndian(leftMargin + quiet, 2),
    ..._cmdPrintWidth,
    ...koiUnsignedLittleEndian(
      printWidth - leftMargin - quiet - (quietRight ?? quiet),
      2,
    ),
  ];

  static List<int> _feedDots(int dots) => [_esc, 0x4A, dots]; // ESC J n
}
