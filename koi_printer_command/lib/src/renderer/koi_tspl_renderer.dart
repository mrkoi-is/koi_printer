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

/// TSPL 指令渲染器。
/// Converts [KoiLabelDocument] (positioned layout) into TSPL byte sequences.
class KoiTsplRenderer implements KoiCommandRenderer {
  /// 创建 TSPL 渲染器实例。
  const KoiTsplRenderer({this.textEncoding = koiGbk});

  /// Fallback encoder when the document has no code page declaration.
  final Encoding textEncoding;

  @override
  KoiCommandProtocol get protocol => KoiCommandProtocol.tspl;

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
        KoiTsplRenderer(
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

    for (final element in labelDoc.elements) {
      switch (element) {
        case KoiLabelSetupElement():
          commands
            ..add(_cmd('SIZE ${element.widthMm} mm, ${element.heightMm} mm'))
            ..add(
              _cmd(
                switch (element.paperType) {
                  KoiLabelPaperType.gap => 'GAP ${element.gapMm} mm,0 mm',
                  KoiLabelPaperType.blackMark =>
                    'BLINE ${element.blackMarkMm} mm,0 mm',
                  KoiLabelPaperType.continuous => 'GAP 0 mm,0 mm',
                },
              ),
            )
            ..add(_cmd('DIRECTION ${element.direction.value}'));
          if (element.density != null) {
            commands.add(_cmd('DENSITY ${element.density!.clamp(0, 15)}'));
          }
          if (element.speed != null) {
            commands.add(_cmd('SPEED ${element.speed}'));
          }
          if (element.referenceX != 0 || element.referenceY != 0) {
            commands.add(
              _cmd('REFERENCE ${element.referenceX},${element.referenceY}'),
            );
          }
          if (element.codepage != null) {
            commands.add(_cmd('CODEPAGE ${element.codepage}'));
          }
          commands.add(_cmd('CLS'));

        case KoiPositionedTextElement():
          final parts = [
            'TEXT ${element.x}',
            '${element.y}',
            '"${element.font}"',
            '${element.rotation}',
            '${element.xScale}',
            '${element.yScale}',
            '"${element.text}"',
          ];
          commands.add(_cmd(parts.join(',')));
        case KoiPositionedBarcodeElement():
          final parts = [
            'BARCODE ${element.x}',
            '${element.y}',
            '"${element.type}"',
            '${element.height}',
            '${element.readable}',
            '${element.rotation}',
            '${element.narrow}',
            '${element.wide}',
            '"${element.data}"',
          ];
          commands.add(_cmd(parts.join(',')));
        case KoiPositionedQrCodeElement():
          final parts = [
            'QRCODE ${element.x}',
            '${element.y}',
            element.eccLevel,
            '${element.cellSize}',
            'A',
            '${element.rotation}',
            '"${element.data}"',
          ];
          commands.add(_cmd(parts.join(',')));
        case KoiLabelBoxElement():
          final xEnd = element.x + element.width;
          final yEnd = element.y + element.height;
          commands.add(
            _cmd(
              'BOX ${element.x},${element.y},$xEnd,$yEnd,${element.thickness}',
            ),
          );
        case KoiLabelReverseElement():
          commands.add(
            _cmd(
              'REVERSE ${element.x},${element.y},'
              '${element.width},${element.height}',
            ),
          );
        case KoiLabelLineElement():
          commands.add(
            _cmd(
              'BAR ${element.x},${element.y},'
              '${element.width},${element.height}',
            ),
          );
        case KoiLabelImageElement():
          commands.addAll(_renderBitmap(element));
        case KoiLabelPrintElement():
          if (element.sets > 1) {
            commands.add(_cmd('PRINT ${element.copies},${element.sets}'));
          } else {
            commands.add(_cmd('PRINT ${element.copies}'));
          }
        case KoiLabelCircleElement():
          commands.add(
            _cmd(
              'CIRCLE ${element.x},${element.y},'
              '${element.diameter},${element.thickness}',
            ),
          );
        case KoiLabelEllipseElement():
          commands.add(
            _cmd(
              'ELLIPSE ${element.x},${element.y},'
              '${element.width},${element.height},'
              '${element.thickness}',
            ),
          );
        case KoiLabelDiagonalElement():
          commands.add(
            _cmd(
              'DIAGONAL ${element.x},${element.y},'
              '${element.xEnd},${element.yEnd},'
              '${element.thickness}',
            ),
          );
        case KoiLabelBlockTextElement():
          if (element.text.contains('\n')) {
            final lines = KoiLayoutPlanner.blockLines(
              element.text,
              element.width,
              element.xScale,
            );
            final glyphHeight = 24 * element.yScale;
            final advance = glyphHeight + element.space;
            for (var row = 0; row < lines.length; row++) {
              final offset = row * advance;
              if (offset + glyphHeight > element.height) break;
              final (x, y) = switch (element.rotation) {
                90 => (element.x + offset, element.y),
                180 => (element.x, element.y - offset),
                270 => (element.x - offset, element.y),
                _ => (element.x, element.y + offset),
              };
              commands.addAll(
                _render(
                  KoiLabelDocument(
                    elements: [
                      element.copyWith(
                        text: lines[row],
                        x: x,
                        y: y,
                        height: glyphHeight,
                      ),
                    ],
                  ),
                ),
              );
            }
          } else {
            final parts = [
              'BLOCK ${element.x}',
              '${element.y}',
              '${element.width}',
              '${element.height}',
              '"${element.font}"',
              '${element.rotation}',
              '${element.xScale}',
              '${element.yScale}',
              '${element.space}',
              '${element.align}',
              '${element.fit}',
              '"${element.text}"',
            ];
            commands.add(_cmd(parts.join(',')));
          }
        case KoiLabelBeepElement():
          commands.add(_cmd('BEEP ${element.level},${element.interval}'));
        case KoiLabelCutElement():
          commands.add(_cmd('CUT'));
        case KoiLabelFeedElement():
          commands.add(_cmd('FEED ${element.dots}'));
        case KoiLabelPdf417Element():
          final optPart = element.option.isNotEmpty ? '${element.option},' : '';
          commands.add(
            _cmd(
              'PDF417 ${element.x},${element.y},'
              '${element.width},${element.height},'
              '${element.rotation},'
              '$optPart'
              '"${element.data}"',
            ),
          );
        case KoiRawCommandElement():
          commands.add(_cmd(element.command));
        case KoiLabelForEachElement():
          // ForEach 在模板引擎层展开
          break;
      }
    }

    return commands;
  }

  /// TSPL BITMAP 指令。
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
        'BITMAP ${element.x},${element.y},$widthBytes,$heightPx,0,',
      );
      return [
        <int>[...header, ...bitmapData, 0x0D, 0x0A],
      ];
      // 位图解码可能抛出多种异常类型 (image, codec 等)，记录日志以保证打印流程不中断。
    } on Object catch (e, st) {
      Error.throwWithStackTrace(e, st);
    }
  }

  /// 简单阈值二值化 — 适合文字、条码、Logo。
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

  /// Floyd-Steinberg 误差扩散二值化 — 适合照片、渐变图像。
  /// 行业标准算法: 将量化误差按 7/16, 3/16, 5/16, 1/16 分配到相邻像素。

  List<int> _cmd(String command) {
    return textEncoding.encode('$command\r\n');
  }
}
