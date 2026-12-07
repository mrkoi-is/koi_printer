import 'dart:convert';

import 'package:koi_printer_command/src/encoding/koi_gbk.dart';
import 'package:koi_printer_command/src/model/koi_print_document.dart';
import 'package:koi_printer_command/src/model/koi_print_element.dart';
import 'package:koi_printer_command/src/model/koi_types.dart';
import 'package:koi_printer_command/src/renderer/koi_codepage.dart';
import 'package:koi_printer_command/src/renderer/koi_command_renderer.dart';
import 'package:koi_printer_command/src/renderer/koi_label_pages.dart';
import 'package:koi_printer_command/src/renderer/koi_layout.dart';
import 'package:koi_printer_command/src/renderer/koi_render_result.dart';

/// TSPL 指令渲染器。
/// Converts [KoiLabelDocument] (positioned layout) into TSPL byte sequences.
class KoiTsplRenderer implements KoiCommandRenderer {
  /// 创建 TSPL 渲染器实例。
  const KoiTsplRenderer({
    this.textEncoding = koiGbk,
    this.bitmapOneIsBlack = false,
  });

  /// Fallback encoder when the document has no code page declaration.
  final Encoding textEncoding;

  /// Enables the inverse of the standard TSC BITMAP polarity for compatible
  /// firmware that prints dots for a set bit.
  final bool bitmapOneIsBlack;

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
    () {
      final encoder = KoiTsplRenderer(
        textEncoding: koiLabelEncoding(document, fallback: textEncoding),
        bitmapOneIsBlack: bitmapOneIsBlack,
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
            commands.add(_cmd('DENSITY ${element.density}'));
          }
          if (element.speed != null) {
            commands.add(_cmd('SPEED ${element.speed}'));
          }
          if (element.referenceX != 0 || element.referenceY != 0) {
            commands.add(
              _cmd('REFERENCE ${element.referenceX},${element.referenceY}'),
            );
          }
          final codePage = koiTsplCodePage(textEncoding);
          if (codePage != null) {
            commands.add(_cmd('CODEPAGE $codePage'));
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
          final type = switch (element.type.toUpperCase()) {
            'CODABAR' => 'CODA',
            'I2OF5' || 'ITF' => '25',
            final value => value,
          };
          final parts = [
            'BARCODE ${element.x}',
            '${element.y}',
            '"$type"',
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
          final copies = element.copies == 1 ? '' : ',${element.copies}';
          commands.add(_cmd('PRINT ${element.sets}$copies'));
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
          final defaultFont = element.font.toUpperCase() == 'TSS24.BF2';
          if (defaultFont && element.fit == 0 && element.text.contains('\n')) {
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
              '"${element.text.replaceAll('\n', r'\[L]')}"',
            ];
            commands.add(_cmd(parts.join(',')));
          }
        case KoiLabelBeepElement():
          commands.add(_cmd('SOUND ${element.level},${element.interval}'));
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
    final image = koiNormalizeImage(
      element.imageBytes,
      width: element.width,
      threshold: element.threshold,
      dither: element.ditherMode,
    );
    final widthBytes = (image.width + 7) ~/ 8;
    final heightPx = image.height;
    final whiteByte = bitmapOneIsBlack ? 0x00 : 0xff;
    final bitmapData = List<int>.filled(widthBytes * heightPx, whiteByte);
    for (var y = 0; y < heightPx; y++) {
      for (var x = 0; x < image.width; x++) {
        // The shared preprocessor produces black (0) or white (255).
        if (image.getPixel(x, y).luminance == 0) {
          bitmapData[y * widthBytes + (x ~/ 8)] ^= 0x80 >> (x % 8);
        }
      }
    }
    final header = ascii.encode(
      'BITMAP ${element.x},${element.y},$widthBytes,$heightPx,0,',
    );
    return [
      <int>[...header, ...bitmapData, 0x0D, 0x0A],
    ];
  }

  List<int> _cmd(String command) {
    return textEncoding.encode('$command\r\n');
  }
}
