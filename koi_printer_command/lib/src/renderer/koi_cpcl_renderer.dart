import 'dart:convert';

import 'package:image/image.dart' as img;
import 'package:koi_printer_command/src/encoding/koi_gbk.dart';
import 'package:koi_printer_command/src/model/koi_print_document.dart';
import 'package:koi_printer_command/src/model/koi_print_element.dart';
import 'package:koi_printer_command/src/model/koi_types.dart';
import 'package:koi_printer_command/src/renderer/koi_codepage.dart';
import 'package:koi_printer_command/src/renderer/koi_command_renderer.dart';
import 'package:koi_printer_command/src/renderer/koi_layout.dart';
import 'package:koi_printer_command/src/renderer/koi_render_result.dart';

/// CPCL 指令渲染器。
/// Converts [KoiLabelDocument] (positioned layout) into CPCL byte sequences.
class KoiCpclRenderer implements KoiCommandRenderer {
  /// 创建 CPCL 渲染器实例。
  const KoiCpclRenderer({this.textEncoding = koiGbk});

  /// Fallback encoder when the document has no code page declaration.
  final Encoding textEncoding;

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
    () =>
        KoiCpclRenderer(
          textEncoding: koiLabelEncoding(document, fallback: textEncoding),
        )._render(
          document,
          qrStrategy: qrStrategy ?? context?.qrStrategy,
          dotsPerLine: dotsPerLine ?? context?.dotsPerLine,
        ),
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
          commands
            ..add(_cmd('! 0 ${element.dpi} ${element.dpi} $heightDots $copies'))
            ..add(
              _cmd(
                'PAGE-WIDTH ${(element.widthMm * element.dpi / 25.4).round()}',
              ),
            );
          // 字符编码: 优先使用用户指定的 codepage，否则默认 GB18030
          final encoding = element.codepage ?? 'GB18030';
          commands.add(_cmd('ENCODING $encoding'));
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
          commands.add(
            _cmd(
              '$textCmd ${element.font} ${element.fontSize} '
              '${element.x} ${element.y} ${element.text}',
            ),
          );
          if (element.bold) {
            commands.add(_cmd('SETBOLD 0'));
          }
          if (element.xScale != 1 || element.yScale != 1) {
            commands.add(_cmd('SETMAG 1 1'));
          }
        case KoiPositionedBarcodeElement():
          final direction = element.rotation == 90 ? 'VBARCODE' : 'BARCODE';
          if (element.readable != 0) commands.add(_cmd('BARCODE-TEXT 0 0 0'));
          commands.add(
            _cmd(
              '$direction ${element.type} ${element.narrow} ${element.wide} '
              '${element.height} '
              '${element.x} ${element.y} ${element.data}',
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
              '${element.x + element.width} ${element.y} ${element.height}',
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
                '$textCmd ${element.font} 0 '
                '$xOffset $yOffset ${lines[i]}',
              ),
            );
          }
          if (element.xScale != 1 || element.yScale != 1) {
            commands.add(_cmd('SETMAG 1 1'));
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
          commands.add(_cmd('CUT'));
        case KoiLabelPdf417Element():
          // CPCL PDF417 多行格式:
          // PDF417 direction xPos yPos [xDot yDot cols rows ecc binary]
          // data
          // ENDPDF417
          final dir = element.rotation == 90 ? 'V' : 'H';
          commands
            ..add(
              _cmd(
                'PDF417 $dir ${element.x} ${element.y} '
                '2 6 ${element.columns} ${element.rows} '
                '${element.errorLevel} 0',
              ),
            )
            ..add(_cmd(element.data))
            ..add(_cmd('ENDPDF417'));
        case KoiLabelCircleElement():
        case KoiLabelEllipseElement():
        case KoiLabelForEachElement():
          break;
      }
    }

    return commands;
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
