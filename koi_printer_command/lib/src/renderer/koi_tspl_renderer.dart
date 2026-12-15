import 'dart:convert';
import 'dart:math' as math;

import 'package:koi_printer_command/src/encoding/koi_gbk.dart';
import 'package:koi_printer_command/src/model/koi_print_document.dart';
import 'package:koi_printer_command/src/model/koi_print_element.dart';
import 'package:koi_printer_command/src/model/koi_types.dart';
import 'package:koi_printer_command/src/renderer/koi_codepage.dart';
import 'package:koi_printer_command/src/renderer/koi_command_renderer.dart';
import 'package:koi_printer_command/src/renderer/koi_label_pages.dart';
import 'package:koi_printer_command/src/renderer/koi_layout.dart';
import 'package:koi_printer_command/src/renderer/koi_render_result.dart';
import 'package:koi_printer_command/src/renderer/koi_tspl_pdf417.dart';
import 'package:koi_printer_command/src/renderer/koi_tspl_qr.dart';
import 'package:koi_printer_command/src/renderer/koi_tspl_wire.dart';

/// TSPL 指令渲染器。
/// Converts [KoiLabelDocument] (positioned layout) into TSPL byte sequences.
class KoiTsplRenderer implements KoiCommandRenderer {
  /// 创建 TSPL 渲染器实例。
  const KoiTsplRenderer({
    this.textEncoding = koiGbk,
    this.bitmapOneIsBlack = false,
    this.maxWidthDots,
  });

  /// Largest documented narrow bar width for the structured label type.
  static int? barcodeNarrowLimit(String type) =>
      koiTsplNarrowLimit(koiTsplLabelBarcodeType(type));

  /// Fallback encoder when the document has no code page declaration.
  final Encoding textEncoding;

  /// Enables the inverse of the standard TSC BITMAP polarity for compatible
  /// firmware that prints dots for a set bit.
  final bool bitmapOneIsBlack;

  /// Physical printing width from the selected device profile.
  final int? maxWidthDots;

  @override
  KoiCommandProtocol get protocol => KoiCommandProtocol.tspl;

  /// Wide bar width that a positioned barcode sends to the printer.
  static int barcodeWideDots(KoiPositionedBarcodeElement element) =>
      koiTsplLabelBarcodeWide(
        koiTsplLabelBarcodeType(element.type),
        element.narrow,
        element.wide,
      );

  @override
  KoiRenderResult render(
    KoiPrintDocument document, {
    KoiRenderContext? context,
    KoiQrRenderStrategy? qrStrategy,
    int? dotsPerLine,
  }) {
    final requestedWidth = dotsPerLine ?? context?.dotsPerLine;
    final setup = document is KoiLabelDocument
        ? document.elements.firstOrNull
        : null;
    final widths = [
      if (setup is KoiLabelSetupElement) _mediaDots(setup.widthMm, setup.dpi),
      ?maxWidthDots,
      ?requestedWidth,
    ];
    final widthLimit = widths.isEmpty ? null : widths.reduce(math.min);
    final codePage = koiDeclaredLabelCodePage(document);
    final encoding = koiTryLabelCodePage(codePage, fallback: textEncoding);
    final encoder = KoiTsplRenderer(
      textEncoding: encoding ?? textEncoding,
      bitmapOneIsBlack: bitmapOneIsBlack,
    );
    return koiCompile(
      document,
      protocol,
      () => [
        for (final page in koiPlanLabelPages(
          document as KoiLabelDocument,
          protocol,
        ))
          ...encoder._render(page),
      ],
      dotsPerLine: widthLimit,
      diagnostics: [
        if (encoding == null)
          KoiDiagnostic(
            'invalidCodePage',
            'No verified label encoder for $codePage',
            property: 'codepage',
          )
        else if (document is KoiLabelDocument) ...[
          ..._checkGeometry(document),
          ...encoder._checkBlockContent(document),
          if (setup is KoiLabelSetupElement)
            ...encoder._checkQr(document, setup, widthLimit!),
          ...encoder._checkPdf417(document),
        ],
      ],
    );
  }

  List<List<int>> _render(KoiLabelDocument document) {
    final commands = <List<int>>[];

    // koiCompile rejects unexpanded templates before dispatch.
    for (final Object element in document.elements) {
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
          commands.add(
            _cmd('REFERENCE ${element.referenceX},${element.referenceY}'),
          );
          final codePage = koiTsplCodePage(textEncoding);
          if (codePage != null) {
            commands.add(_cmd('CODEPAGE $codePage'));
          }
          commands.add(_cmd('CLS'));

        case KoiPositionedTextElement():
          final fields = [
            '${element.x}',
            '${element.y}',
            '"${element.font}"',
            '${element.rotation}',
            '${element.xScale}',
            '${element.yScale}',
            if (element.tsplAlignment != null) '${element.tsplAlignment}',
          ];
          commands.add(
            element.tsplDeviceExpression
                ? koiTsplExpressionLine(fields, element.text)
                : koiTsplLabelLine(
                    'TEXT',
                    fields,
                    textEncoding.encode(element.text),
                  ),
          );
        case KoiPositionedBarcodeElement():
          final type = koiTsplLabelBarcodeType(element.type);
          final wide = barcodeWideDots(element);
          final data = _barcodeData(type, element.data);
          commands.add(
            koiTsplLabelLine('BARCODE', [
              '${element.x}',
              '${element.y}',
              '"$type"',
              '${element.height}',
              '${element.readable}',
              '${element.rotation}',
              '${element.narrow}',
              '$wide',
            ], textEncoding.encode(data)),
          );
        case KoiPositionedQrCodeElement():
          commands.add(
            koiTsplLabelLine('QRCODE', [
              '${element.x}',
              '${element.y}',
              element.eccLevel,
              '${element.cellSize}',
              'A',
              '${element.rotation}',
            ], textEncoding.encode(element.data)),
          );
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
          commands.addAll(_nativeBlocks(element).map(_blockCommand));
        case KoiLabelBeepElement():
          commands.add(_cmd('SOUND ${element.level},${element.interval}'));
        case KoiLabelCutElement():
          commands.add(_cmd('CUT'));
        case KoiLabelFeedElement():
          commands.add(_cmd('FEED ${element.dots}'));
        case KoiLabelPdf417Element():
          final (:wire, :byteCount) = koiTsplPdf417Options(element);
          commands.add(
            koiTsplLabelLine(
              'PDF417',
              [
                '${element.x}',
                '${element.y}',
                '${element.width}',
                '${element.height}',
                '${element.rotation}',
                if (wire.isNotEmpty) wire,
              ],
              textEncoding.encode(element.data),
              counted: byteCount != null,
            ),
          );
        case KoiRawCommandElement():
          commands.add(_cmd(element.command));
      }
    }

    return commands;
  }

  static String _barcodeData(String type, String data) => switch (type) {
    'EAN13' when data.length == 13 => data.substring(0, 12),
    'EAN8' when data.length == 8 => data.substring(0, 7),
    'UPCA' when data.length == 12 => data.substring(0, 11),
    'UPCE' when data.length > 6 => data.substring(1, 7),
    _ => data,
  };

  // The native forms use unsigned 16-bit dot fields. This checks encodability,
  // independent of whether a particular device clips a drawing at the edge.
  static Iterable<KoiDiagnostic> _checkGeometry(
    KoiLabelDocument document,
  ) sync* {
    for (final (index, field) in document.elements.indexed) {
      final origin = switch (field) {
        KoiLabelLineElement(:final x, :final y) ||
        KoiLabelBoxElement(:final x, :final y) ||
        KoiLabelCircleElement(:final x, :final y) ||
        KoiLabelEllipseElement(:final x, :final y) ||
        KoiLabelDiagonalElement(:final x, :final y) ||
        KoiLabelReverseElement(:final x, :final y) ||
        KoiLabelImageElement(:final x, :final y) ||
        KoiPositionedTextElement(:final x, :final y) ||
        KoiPositionedBarcodeElement(:final x, :final y) ||
        KoiLabelPdf417Element(:final x, :final y) => (x, y),
        // QR has its own bounds check. BLOCK can generate new origins.
        _ => null,
      };
      if (origin == null) continue;
      final problem = _originError(origin.$1, origin.$2, index);
      if (problem != null) {
        yield problem;
        continue;
      }
      String? size;
      void check(String property, int value, {int min = 1, int max = 65535}) {
        if (value < min || value > max) size ??= property;
      }

      switch (field) {
        case KoiLabelLineElement(:final width, :final height) ||
            KoiLabelReverseElement(:final width, :final height):
          check('width', width);
          check('height', height);
        case KoiLabelBoxElement():
          // BOX has absolute end coordinates. Check before adding to avoid
          // integer overflow and preserve the native zero-span case.
          check('width', field.width, min: 0, max: 65535 - field.x);
          check('height', field.height, min: 0, max: 65535 - field.y);
          check('thickness', field.thickness);
        case KoiLabelCircleElement():
          check('diameter', field.diameter);
          check('thickness', field.thickness);
        case KoiLabelEllipseElement():
          check('width', field.width);
          check('height', field.height);
          check('thickness', field.thickness);
        case KoiLabelDiagonalElement():
          check('xEnd', field.xEnd, min: 0);
          check('yEnd', field.yEnd, min: 0);
          check('thickness', field.thickness);
        case KoiPositionedBarcodeElement() when field.height > 65535:
          size = 'height';
        case KoiLabelPdf417Element()
            when field.width > 65535 || field.height > 65535:
          size = field.width > 65535 ? 'width' : 'height';
        default:
          break;
      }
      if (size != null) {
        yield KoiDiagnostic(
          'invalidSize',
          'TSPL drawing exceeds the native field range for $size',
          path: 'elements[$index]',
          property: size,
        );
      }
    }
  }

  static KoiDiagnostic? _originError(int x, int y, int index) {
    final badX = x < 0 || x > 65535;
    if (!badX && y >= 0 && y <= 65535) return null;
    return KoiDiagnostic(
      'invalidPosition',
      'TSPL field coordinates must be in 0..65535 dots',
      path: 'elements[$index]',
      property: badX ? 'x' : 'y',
    );
  }

  Iterable<KoiDiagnostic> _checkPdf417(KoiLabelDocument document) sync* {
    for (final (index, element) in document.elements.indexed) {
      if (element is! KoiLabelPdf417Element ||
          element.width <= 0 ||
          element.height <= 0 ||
          element.data.isEmpty) {
        continue;
      }
      final path = 'elements[$index]';
      final List<int> data;
      try {
        data = textEncoding.encode(element.data);
      } on Object {
        yield KoiDiagnostic(
          'encoding',
          'TSPL PDF417 data cannot be encoded as ${textEncoding.name}',
          path: path,
          property: 'data',
        );
        continue;
      }
      final bool fits;
      try {
        final expected = koiTsplPdf417Options(element).byteCount;
        if (expected != null && data.length != expected) {
          yield KoiDiagnostic(
            'invalidParameter',
            'TSPL PDF417 L$expected does not match '
                '${data.length} encoded bytes',
            path: path,
            property: 'option',
          );
          continue;
        }
        fits = koiTsplPdf417LabelFits(element, data);
      } on FormatException {
        // The common compiler reports invalid options.
        continue;
      }
      if (!fits) {
        yield KoiDiagnostic(
          'pdf417Capacity',
          'TSPL PDF417 data and correction codewords exceed the symbol region',
          path: path,
          property: 'width',
        );
      }
    }
  }

  static int _mediaDots(int millimeters, int dpi) =>
      (millimeters * KoiLayoutPlanner.tsplDotsPerMillimeter(dpi)).round();

  Iterable<KoiDiagnostic> _checkQr(
    KoiLabelDocument document,
    KoiLabelSetupElement setup,
    int width,
  ) sync* {
    final height = _mediaDots(setup.heightMm, setup.dpi);
    for (final (index, element) in document.elements.indexed) {
      if (element is! KoiPositionedQrCodeElement ||
          element.data.isEmpty ||
          element.cellSize < 1 ||
          element.cellSize > 10 ||
          ![0, 90, 180, 270].contains(element.rotation) ||
          !['L', 'M', 'Q', 'H'].contains(element.eccLevel)) {
        continue;
      }
      final path = 'elements[$index]';
      final problem = _originError(element.x, element.y, index);
      if (problem != null) {
        yield problem;
        continue;
      }
      final int? modules;
      try {
        modules = koiTsplQrModules(
          textEncoding.encode(element.data),
          element.eccLevel,
        );
      } on Object catch (error) {
        yield KoiDiagnostic(
          'encoding',
          error.toString(),
          path: path,
          property: 'data',
        );
        continue;
      }
      if (modules == null) {
        yield KoiDiagnostic(
          'qrCapacity',
          'Data does not fit TSPL Model 1 QR at this correction level',
          path: path,
          property: 'data',
        );
        continue;
      }
      final quiet = KoiLayoutPlanner.qrQuietZoneModules * element.cellSize;
      final side = modules * element.cellSize;
      final x = element.x + setup.referenceX;
      final y = element.y + setup.referenceY;
      // Rotate the symbol about its command position as in the label preview.
      final (left, top) = switch (element.rotation) {
        90 => (x - side, y),
        180 => (x - side, y - side),
        270 => (x, y - side),
        _ => (x, y),
      };
      if (left < quiet ||
          top < quiet ||
          left + side + quiet > width ||
          top + side + quiet > height) {
        yield KoiDiagnostic(
          'qrBounds',
          'TSPL QR symbol and its quiet zone must fit the label',
          path: path,
          property: 'x/y',
        );
      }
    }
  }

  List<KoiDiagnostic> _checkBlockContent(KoiLabelDocument document) {
    final diagnostics = <KoiDiagnostic>[];
    for (final (index, element) in document.elements.indexed) {
      // The common validator reports invalid dimensions or alignment values.
      if (element is! KoiLabelBlockTextElement ||
          element.align == 3 ||
          element.width < 1 ||
          element.xScale < 1) {
        continue;
      }
      if (element.width > 65535 ||
          element.height > 65535 ||
          element.space < -65535 ||
          element.space > 65535) {
        diagnostics.add(
          KoiDiagnostic(
            'invalidSize',
            'TSPL BLOCK dimensions or spacing exceed the native field range',
            path: 'elements[$index]',
            property: element.width > 65535
                ? 'width'
                : element.height > 65535
                ? 'height'
                : 'space',
          ),
        );
        continue;
      }
      try {
        for (final block in _nativeBlocks(element)) {
          final problem = _originError(block.x, block.y, index);
          if (problem != null) {
            diagnostics.add(problem);
            break;
          }
          if (koiTsplQuotedDataLength(textEncoding.encode(block.text)) <=
              4092) {
            continue;
          }
          diagnostics.add(
            KoiDiagnostic(
              'textLength',
              'TSPL BLOCK content exceeds 4092 encoded bytes',
              path: 'elements[$index]',
              property: 'text',
            ),
          );
          break;
        }
      } on Object catch (error) {
        diagnostics.add(
          KoiDiagnostic(
            'encoding',
            error.toString(),
            path: 'elements[$index]',
            property: 'text',
          ),
        );
      }
    }
    return diagnostics;
  }

  static Iterable<KoiLabelBlockTextElement> _nativeBlocks(
    KoiLabelBlockTextElement element,
  ) sync* {
    if (element.font.toUpperCase() != 'TSS24.BF2' ||
        element.fit != 0 ||
        !element.text.contains('\n')) {
      yield element;
      return;
    }
    final lines = KoiLayoutPlanner.blockLines(
      element.text.replaceAll('\r\n', '\n'),
      element.width,
      element.xScale,
    );
    final glyphHeight = 24 * element.yScale;
    final advance = glyphHeight + element.space;
    for (final (row, line) in lines.indexed) {
      final offset = row * advance;
      if (offset + glyphHeight > element.height) break;
      final (x, y) = switch (element.rotation) {
        90 => (element.x - offset, element.y),
        180 => (element.x, element.y - offset),
        270 => (element.x + offset, element.y),
        _ => (element.x, element.y + offset),
      };
      yield element.copyWith(text: line, x: x, y: y, height: glyphHeight);
    }
  }

  List<int> _blockCommand(KoiLabelBlockTextElement block) {
    final alignment = switch (block.align) {
      1 => 2,
      2 => 3,
      _ => 0,
    };
    return koiTsplLabelLine(
      'BLOCK',
      [
        '${block.x}',
        '${block.y}',
        '${block.width}',
        '${block.height}',
        '"${block.font}"',
        '${block.rotation}',
        '${block.xScale}',
        '${block.yScale}',
        '${block.space}',
        '$alignment',
        '${block.fit}',
      ],
      textEncoding.encode(block.text),
    );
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
    // Host text has a transparent background. Logical OR preserves earlier
    // ink under white pixels and byte padding. Regular images still overwrite.
    final mode = element is KoiPreparedLabelTextImageElement ? 1 : 0;
    final header = ascii.encode(
      'BITMAP ${element.x},${element.y},$widthBytes,$heightPx,$mode,',
    );
    return [
      <int>[...header, ...bitmapData, 0x0D, 0x0A],
    ];
  }

  List<int> _cmd(String command) {
    return textEncoding.encode('$command\r\n');
  }
}
