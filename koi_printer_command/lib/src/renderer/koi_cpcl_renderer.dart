import 'dart:convert';

import 'package:image/image.dart' as img;
import 'package:koi_printer_command/src/encoding/koi_gbk.dart';
import 'package:koi_printer_command/src/model/koi_print_document.dart';
import 'package:koi_printer_command/src/model/koi_print_element.dart';
import 'package:koi_printer_command/src/model/koi_types.dart';
import 'package:koi_printer_command/src/renderer/koi_codepage.dart';
import 'package:koi_printer_command/src/renderer/koi_command_renderer.dart';
import 'package:koi_printer_command/src/renderer/koi_label_pages.dart';
import 'package:koi_printer_command/src/renderer/koi_layout.dart';
import 'package:koi_printer_command/src/renderer/koi_render_result.dart';

/// CPCL 指令渲染器。
/// Converts [KoiLabelDocument] (positioned layout) into CPCL byte sequences.
class KoiCpclRenderer implements KoiCommandRenderer {
  /// 创建 CPCL 渲染器实例。
  const KoiCpclRenderer({
    this.textEncoding = koiGbk,
    this.allowLegacyCut = false,
  });

  /// Fallback encoder when the document has no code page declaration.
  ///
  /// A custom encoding without a known CPCL selector relies on the device's
  /// externally configured character set.
  final Encoding textEncoding;

  /// Enables the old CPCL CUT command for a device known to support it.
  ///
  /// Link-OS removed this command. Keep this disabled for Link-OS devices.
  final bool allowLegacyCut;

  @override
  KoiCommandProtocol get protocol => KoiCommandProtocol.cpcl;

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
      final encoder = KoiCpclRenderer(
        textEncoding: koiLabelEncoding(document, fallback: textEncoding),
        allowLegacyCut: allowLegacyCut,
      );
      return [
        for (final page in koiPlanLabelPages(
          document as KoiLabelDocument,
          protocol,
        ))
          ...encoder._render(
            page,
            qrStrategy: qrStrategy ?? context?.qrStrategy,
            dotsPerLine: dotsPerLine ?? context?.dotsPerLine,
          ),
      ];
    },
    dotsPerLine: dotsPerLine ?? context?.dotsPerLine,
  );

  List<List<int>> _render(
    KoiPrintDocument document, {
    KoiQrRenderStrategy? qrStrategy,
    int? dotsPerLine,
  }) {
    if (document is! KoiLabelDocument) return [];
    final labelDoc = document;
    final commands = <List<int>>[];

    // 提前扫描 copies 以注入到 CPCL 会话头的 quantity 参数
    var copies = 1;
    for (final e in labelDoc.elements) {
      if (e is KoiLabelPrintElement) {
        copies = e.copies;
        break;
      }
    }

    for (final element in labelDoc.elements) {
      switch (element) {
        case KoiLabelSetupElement():
          final heightDots = (element.heightMm * element.dpi / 25.4).round();
          final widthDots =
              dotsPerLine ?? (element.widthMm * element.dpi / 25.4).round();
          commands
            // The protocol resolution is independent of the physical head.
            ..add(_cmd('! 0 200 200 $heightDots $copies'))
            ..add(_cmd('PAGE-WIDTH $widthDots'));
          final encodingCommand = _encodingCommand(element.codepage);
          if (encodingCommand != null) commands.add(_cmd(encodingCommand));
          commands.add(_cmd('SETMAG 0 0'));
          if (element.speed != null) {
            commands.add(_cmd('SPEED ${element.speed!.round()}'));
          }
          if (element.density != null) {
            commands.add(_cmd('TONE ${element.density!.clamp(0, 200)}'));
          }
        case KoiPositionedTextElement():
          if (element.xScale != 1 || element.yScale != 1) {
            commands.add(_cmd('SETMAG ${element.xScale} ${element.yScale}'));
          }
          if (element.bold) {
            commands.add(_cmd('SETBOLD 1'));
          }
          final textCmd = _rotatedTextCommand(element.rotation);
          final (font, size) = _textFont(
            element.font,
            element.fontSize,
            element.text,
          );
          commands.add(
            _cmd(
              '$textCmd $font $size '
              '${element.x} ${element.y} ${element.text}',
            ),
          );
          if (element.bold) {
            commands.add(_cmd('SETBOLD 0'));
          }
          if (element.xScale != 1 || element.yScale != 1) {
            commands.add(_cmd('SETMAG 0 0'));
          }
        case KoiPositionedBarcodeElement():
          final direction = element.rotation == 90 ? 'VBARCODE' : 'BARCODE';
          final (type, width, ratio, data) = _barcodeParameters(element);
          commands
            ..add(
              _cmd(
                element.readable == 0
                    ? 'BARCODE-TEXT OFF'
                    : 'BARCODE-TEXT 0 0 0',
              ),
            )
            ..add(
              _cmd(
                '$direction $type $width $ratio '
                '${element.height} '
                '${element.x} ${element.y} $data',
              ),
            );
          if (element.readable != 0) commands.add(_cmd('BARCODE-TEXT OFF'));
        case KoiPositionedQrCodeElement():
          final size = element.cellSize;
          commands
            ..add(_cmd('BARCODE QR ${element.x} ${element.y} M 2 U $size'))
            ..add(_cmd('${element.eccLevel}A,${element.data}'))
            ..add(_cmd('ENDQR'));
        case KoiLabelBoxElement():
          commands.add(
            _cmd(
              'BOX ${element.x} ${element.y} '
              '${element.x + element.width} ${element.y + element.height} '
              '${element.thickness}',
            ),
          );
        case KoiLabelReverseElement():
          commands.add(
            _cmd(
              'INVERSE-LINE ${element.x} ${element.y} '
              '${element.x + element.width - 1} ${element.y} '
              '${element.height - 1}',
            ),
          );
        case KoiLabelLineElement():
          commands.add(
            _cmd(
              'LINE ${element.x} ${element.y} '
              '${element.x + element.width - 1} ${element.y} ${element.height}',
            ),
          );
        case KoiLabelImageElement():
          commands.addAll(_renderBitmap(element));
        case KoiLabelPrintElement():
          commands
            ..add(_cmd('FORM'))
            ..add(_cmd('PRINT'));
        // copies 已在会话头 ! 指令的 quantity 参数中注入
        case KoiRawCommandElement():
          commands.add(_cmd(element.command));
        case KoiLabelBlockTextElement():
          final textCmd = _rotatedTextCommand(element.rotation);
          final (font, size) = _textFont(element.font, 0, element.text);
          if (element.xScale != 1 || element.yScale != 1) {
            commands.add(_cmd('SETMAG ${element.xScale} ${element.yScale}'));
          }
          final lines = KoiLayoutPlanner.blockLines(
            element.text,
            element.width,
            element.xScale,
          );
          final glyphHeight = 24 * element.yScale;
          final lineAdvance = glyphHeight + element.space;
          for (var i = 0; i < lines.length; i++) {
            if (element.height > 0 &&
                i * lineAdvance + glyphHeight > element.height) {
              break;
            }
            // TEXT90/TEXT180/TEXT270 按逆时针旋转，换行也必须沿旋转后的
            // 垂直方向推进，避免多行文字落在同一坐标。
            final (xOffset, yOffset) = switch (element.rotation) {
              90 => (element.x + i * lineAdvance, element.y),
              180 => (element.x, element.y - i * lineAdvance),
              270 => (element.x - i * lineAdvance, element.y),
              _ => (element.x, element.y + i * lineAdvance),
            };
            commands.add(
              _cmd(
                '$textCmd $font $size '
                '$xOffset $yOffset ${lines[i]}',
              ),
            );
          }
          if (element.xScale != 1 || element.yScale != 1) {
            commands.add(_cmd('SETMAG 0 0'));
          }
        case KoiLabelDiagonalElement():
          commands.add(
            _cmd(
              'LINE ${element.x} ${element.y} '
              '${element.xEnd} ${element.yEnd} ${element.thickness}',
            ),
          );
        case KoiLabelBeepElement():
          final beepLen = (element.interval / 125.0).round().clamp(1, 20);
          commands.add(_cmd('BEEP $beepLen'));
        case KoiLabelFeedElement():
          commands.add(_cmd('POSTFEED ${element.dots}'));
        case KoiLabelCutElement():
          if (!allowLegacyCut) {
            throw const FormatException(
              'CPCL CUT requires a printer with explicit legacy CUT support',
            );
          }
          commands.add(_cmd('CUT'));
        case KoiLabelPdf417Element():
          final command = element.rotation == 90 ? 'VBARCODE' : 'BARCODE';
          commands
            ..add(
              _cmd(
                '$command PDF-417 ${element.x} ${element.y} XD 2 YD 6 '
                'C ${element.columns} R ${element.rows} '
                'S ${element.errorLevel}',
              ),
            )
            ..add(_cmd(element.data))
            ..add(_cmd('ENDPDF'));
        case KoiLabelCircleElement():
        case KoiLabelEllipseElement():
        case KoiLabelForEachElement():
          break;
      }
    }

    return commands;
  }

  String? _encodingCommand(String? declaredPage) => switch (textEncoding) {
    KoiGbkEncoding() => 'ENCODING GB18030',
    Utf8Codec() => 'ENCODING UTF-8',
    AsciiCodec() => 'COUNTRY USA',
    _ when textEncoding.name == 'pc850' => 'COUNTRY CP850',
    _ when declaredPage == null => null,
    _ => throw UnsupportedError('No verified CPCL selector for $declaredPage'),
  };

  // The label model's default is the name and dot height of a TSPL font.
  // Map it to documented CPCL fonts. Explicit CPCL font names are preserved.
  (String, int) _textFont(String font, int size, String text) {
    if (font.toUpperCase() != 'TSS24.BF2') return (font, size);
    final usesChineseFont = text.runes.any(
      (rune) =>
          (rune >= 0x3000 && rune <= 0x303f) ||
          (rune >= 0x3400 && rune <= 0x9fff) ||
          (rune >= 0xf900 && rune <= 0xfaff) ||
          (rune >= 0xff00 && rune <= 0xffef),
    );
    return (usesChineseFont ? 'GBUNSG24.CPF' : '7', size == 24 ? 0 : size);
  }

  (String, int, int, String) _barcodeParameters(
    KoiPositionedBarcodeElement element,
  ) {
    final type = switch (element.type.toUpperCase()) {
      'ITF' => 'I2OF5',
      final type => type,
    };
    final usesRatio = const {'39', 'I2OF5', 'CODABAR'}.contains(type);
    if (!usesRatio &&
        !const {'128', '93', 'EAN13', 'EAN8', 'UPCA', 'UPCE'}.contains(type)) {
      throw FormatException('Unsupported CPCL barcode type: $type');
    }
    // CPCL adds one dot to the narrow-bar width specified in the command.
    final width = element.narrow - 1;
    var ratio = 2;
    // The model defaults to narrow=wide=2. Preserve the historic CPCL
    // default of 2.5:1 for that specific pair.
    if (usesRatio && (element.narrow != 2 || element.wide != 2)) {
      final scaled = element.wide * 10;
      final tenths = scaled ~/ element.narrow;
      ratio = switch (tenths) {
        15 => 0,
        20 => 1,
        25 => 2,
        30 => 3,
        35 => 4,
        >= 21 && <= 29 => tenths,
        _ => -1,
      };
      if (scaled % element.narrow != 0 || ratio < 0) {
        throw const FormatException(
          'Wide and narrow bars do not match a CPCL barcode ratio',
        );
      }
    }
    final data = type == 'UPCA' && element.data.length == 11
        ? _appendUpcCheckDigit(element.data)
        : element.data;
    return (type, width, ratio, data);
  }

  String _appendUpcCheckDigit(String data) {
    var sum = 0;
    for (var i = 0; i < data.length; i++) {
      sum += (data.codeUnitAt(i) - 0x30) * (i.isEven ? 3 : 1);
    }
    return '$data${(10 - sum % 10) % 10}';
  }

  String _rotatedTextCommand(int rotation) {
    return switch (rotation) {
      90 => 'TEXT90',
      180 => 'TEXT180',
      270 => 'TEXT270',
      _ => 'TEXT',
    };
  }

  List<List<int>> _renderBitmap(KoiLabelImageElement element) {
    try {
      var image = koiNormalizeImage(
        element.imageBytes,
        width: element.width,
        threshold: element.threshold,
        dither: element.ditherMode,
      );

      if (element.width != null && image.width > element.width!) {
        image = img.copyResize(image, width: element.width);
      }

      img.grayscale(image);

      // 根据 ditherMode 选择二值化算法
      final binaryPixels = _thresholdDither(image, element.threshold);

      final widthBytes = (image.width + 7) ~/ 8;
      final heightPx = image.height;

      final bitmapData = <int>[];
      for (var y = 0; y < heightPx; y++) {
        for (var bx = 0; bx < widthBytes; bx++) {
          var byte = 0;
          for (var bit = 0; bit < 8; bit++) {
            final px = bx * 8 + bit;
            if (px < image.width && binaryPixels[y * image.width + px]) {
              byte |= 0x80 >> bit;
            }
          }
          bitmapData.add(byte);
        }
      }

      final header = koiGbk.encode(
        'EG $widthBytes $heightPx ${element.x} ${element.y} ',
      );
      return [
        <int>[
          ...header,
          ...bitmapData.expand(
            (b) => b.toRadixString(16).padLeft(2, '0').toUpperCase().codeUnits,
          ),
          0x0D,
          0x0A,
        ],
      ];
      // 位图解码可能抛出多种异常类型 (image, codec 等)，记录日志以保证打印流程不中断。
    } on Object catch (e, st) {
      Error.throwWithStackTrace(e, st);
    }
  }

  /// 简单阈值二值化。
  List<bool> _thresholdDither(img.Image image, [int threshold = 128]) {
    final result = List<bool>.filled(image.width * image.height, false);
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        final pixel = image.getPixel(x, y);
        result[y * image.width + x] = pixel.luminance < threshold;
      }
    }
    return result;
  }

  /// Floyd-Steinberg 误差扩散二值化。

  List<int> _cmd(String command) {
    return textEncoding.encode('$command\r\n');
  }
}
