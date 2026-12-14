import 'dart:convert';
import 'dart:math' as math;

import 'package:koi_printer_command/src/encoding/koi_gbk.dart';
import 'package:koi_printer_command/src/model/koi_print_document.dart';
import 'package:koi_printer_command/src/model/koi_print_element.dart';
import 'package:koi_printer_command/src/model/koi_types.dart';
import 'package:koi_printer_command/src/renderer/koi_codepage.dart';
import 'package:koi_printer_command/src/renderer/koi_command_renderer.dart';
import 'package:koi_printer_command/src/renderer/koi_cpcl_barcode_validation.dart';
import 'package:koi_printer_command/src/renderer/koi_label_pages.dart';
import 'package:koi_printer_command/src/renderer/koi_layout.dart';
import 'package:koi_printer_command/src/renderer/koi_render_result.dart';

typedef _CpclTextLine = ({int x, int y, String text});

/// CPCL 指令渲染器。
/// Converts [KoiLabelDocument] (positioned layout) into CPCL byte sequences.
class KoiCpclRenderer implements KoiCommandRenderer {
  /// 创建 CPCL 渲染器实例。
  const KoiCpclRenderer({
    this.textEncoding = koiGbk,
    this.allowLegacyCut = false,
    this.useBinaryGraphics = false,
    this.maxWidthDots,
    this.maxImageWidthDots,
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

  /// Uses CG raw binary payloads instead of EG ASCII hex payloads.
  final bool useBinaryGraphics;

  /// Caps the effective page width at the physical printhead width.
  final int? maxWidthDots;

  /// Optional physical image-width limit. This does not override PAGE-WIDTH.
  final int? maxImageWidthDots;

  @override
  KoiCommandProtocol get protocol => KoiCommandProtocol.cpcl;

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
    final mediaWidth = setup is KoiLabelSetupElement
        ? KoiLayoutPlanner.mediaDots(setup.widthMm, setup.dpi)
        : null;
    final configuredWidth = _narrowerWidth(
      mediaWidth,
      _narrowerWidth(requestedWidth, maxWidthDots),
    );
    // PAGE-WIDTH is rounded to the nearest eight dots by CPCL. Do not let
    // preflight accept fields beyond a width that the printer rounds down.
    final remainder = (configuredWidth ?? 0) % 8;
    final widthLimit = configuredWidth == null || remainder >= 4
        ? configuredWidth
        : configuredWidth - remainder;
    final codePage = koiDeclaredLabelCodePage(document);
    final encoding = koiTryLabelCodePage(codePage, fallback: textEncoding);
    final invalidPage =
        encoding == null ||
        codePage != null && _encodingCommand(encoding, codePage) == null;
    final encoder = KoiCpclRenderer(
      textEncoding: encoding ?? textEncoding,
      allowLegacyCut: allowLegacyCut,
      useBinaryGraphics: useBinaryGraphics,
    );
    return koiCompile(
      document,
      protocol,
      () => [
        for (final page in koiPlanLabelPages(
          document as KoiLabelDocument,
          protocol,
        ))
          ...encoder._render(page, dotsPerLine: widthLimit!),
      ],
      dotsPerLine: widthLimit,
      cpclMaxImageWidthDots: invalidPage ? null : maxImageWidthDots,
      diagnostics: [
        if (invalidPage)
          KoiDiagnostic(
            'invalidCodePage',
            'No verified label encoder for $codePage',
            property: 'codepage',
          )
        else if (document is KoiLabelDocument) ...[
          ...koiValidateCpclBarcodes(
            document,
            encoder.textEncoding,
            widthLimit,
          ),
          ...encoder._checkText(document),
        ],
      ],
    );
  }

  static int? _narrowerWidth(int? first, int? second) {
    if (first == null) return second;
    if (second == null) return first;
    return math.min(first, second);
  }

  List<List<int>> _render(
    KoiLabelDocument document, {
    required int dotsPerLine,
  }) {
    final commands = <List<int>>[];

    // 提前扫描 copies 以注入到 CPCL 会话头的 quantity 参数
    var copies = 1;
    for (final e in document.elements) {
      if (e is KoiLabelPrintElement) {
        copies = e.copies;
        break;
      }
    }

    // koiCompile rejects templates and unsupported shapes before dispatch.
    for (final Object element in document.elements) {
      switch (element) {
        case KoiLabelSetupElement():
          final heightDots = KoiLayoutPlanner.mediaDots(
            element.heightMm,
            element.dpi,
          );
          commands
            // The protocol resolution is independent of the physical head.
            ..add(_cmd('! 0 200 200 $heightDots $copies'))
            ..add(_cmd('PAGE-WIDTH $dotsPerLine'));
          if (element.cpclSensor case final sensor?) {
            final threshold = element.cpclSensorThreshold;
            final id = sensor == KoiCpclSensor.bar ? 'BAR-SENSE' : 'GAP-SENSE';
            commands.add(_cmd(threshold == null ? id : '$id $threshold'));
          }
          final encodingCommand = _encodingCommand(
            textEncoding,
            element.codepage,
          );
          if (encodingCommand != null) commands.add(_cmd(encodingCommand));
          commands.add(_cmd('SETMAG 0 0'));
          if (element.speed != null) {
            commands.add(_cmd('SPEED ${element.speed!.toInt()}'));
          }
          if (element.density != null) {
            commands.add(_cmd('TONE ${element.density}'));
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
          final direction = element.rotation == 90 ? 'VBARCODE' : 'BARCODE';
          final size = element.cellSize;
          final payload = textEncoding.encode(element.data);
          // Automatic mode can interpret high bytes as Shift-JIS. Declare the
          // exact byte count so the printer preserves the selected code page.
          final byteCount = payload.length.toString().padLeft(4, '0');
          final dataHeader = payload.any((byte) => byte >= 0x80)
              ? '${element.eccLevel}M,B$byteCount'
              : '${element.eccLevel}A,';
          commands
            ..add(_cmd('$direction QR ${element.x} ${element.y} M 2 U $size'))
            ..add([...ascii.encode(dataHeader), ...payload, 0x0D, 0x0A])
            ..add(_cmd('ENDQR'));
        case KoiLabelBoxElement():
          commands.add(
            _cmd(
              'BOX ${element.x} ${element.y} '
              '${element.x + element.width - 1} ${element.y + element.height} '
              '${element.thickness - 1}',
            ),
          );
        case KoiLabelReverseElement():
          commands.add(
            _cmd(
              _areaLine(
                'INVERSE-LINE',
                element.x,
                element.y,
                element.width,
                element.height,
              ),
            ),
          );
        case KoiLabelLineElement():
          commands.add(
            _cmd(
              _areaLine(
                'LINE',
                element.x,
                element.y,
                element.width,
                element.height,
              ),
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
          for (final (:x, :y, :text) in _positionedBlockLines(element)) {
            commands.add(_cmd('$textCmd $font $size $x $y $text'));
          }
          if (element.xScale != 1 || element.yScale != 1) {
            commands.add(_cmd('SETMAG 0 0'));
          }
        case KoiLabelDiagonalElement():
          commands.add(
            _cmd(
              'LINE ${element.x} ${element.y} '
              '${element.xEnd} ${element.yEnd} ${element.thickness - 1}',
            ),
          );
        case KoiLabelBeepElement():
          commands.add(_cmd('BEEP ${element.cpclDurationUnits}'));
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
          final (:width, :height, :forceBinary) = koiCpclPdf417Options(element);
          final compaction = switch (forceBinary) {
            true => ' B1',
            false => ' B0',
            null => '',
          };
          commands
            ..add(
              _cmd(
                '$command PDF-417 ${element.x} ${element.y} '
                'XD $width YD $height '
                'C ${element.columns} R ${element.rows} '
                'S ${element.errorLevel}$compaction',
              ),
            )
            ..add(_cmd(element.data))
            ..add(_cmd('ENDPDF'));
      }
    }

    return commands;
  }

  Iterable<KoiDiagnostic> _checkText(KoiLabelDocument document) sync* {
    bool validCoordinate(int coordinate) =>
        coordinate >= 0 && coordinate <= 65535;
    for (final (index, element) in document.elements.indexed) {
      final fields = switch (element) {
        KoiPositionedTextElement(:final x, :final y, :final text) =>
          <_CpclTextLine>[(x: x, y: y, text: text)],
        KoiLabelBlockTextElement()
            when element.width > 0 &&
                element.height >= 0 &&
                element.xScale >= 1 &&
                element.xScale <= 10 &&
                element.yScale >= 1 &&
                element.yScale <= 10 &&
                element.space > -24 * element.yScale &&
                element.space <= 65535 =>
          _positionedBlockLines(element),
        _ => const <_CpclTextLine>[],
      };
      for (final (:x, :y, :text) in fields) {
        if (!validCoordinate(x) || !validCoordinate(y)) {
          yield KoiDiagnostic(
            'invalidPosition',
            'CPCL text origin must be in 0..65535 dots',
            path: 'elements[$index]',
            property: 'x/y',
          );
          break;
        }
        try {
          if (textEncoding.encode(text).length > 8191) {
            yield KoiDiagnostic(
              'invalidText',
              'CPCL TEXT data may contain up to 8191 encoded bytes',
              path: 'elements[$index]',
              property: 'text',
            );
            break;
          }
        } on Object {
          yield KoiDiagnostic(
            'encoding',
            'CPCL TEXT data cannot be encoded as ${textEncoding.name}',
            path: 'elements[$index]',
            property: 'text',
          );
          break;
        }
      }
    }
  }

  static Iterable<_CpclTextLine> _positionedBlockLines(
    KoiLabelBlockTextElement element,
  ) sync* {
    final lines = KoiLayoutPlanner.blockLines(
      element.text.replaceAll('\r\n', '\n'),
      element.width,
      element.xScale,
    );
    final glyphHeight = 24 * element.yScale;
    final advance = glyphHeight + element.space;
    for (final (i, text) in lines.indexed) {
      final offset = i * advance;
      if (element.height > 0 && offset + glyphHeight > element.height) break;
      // CPCL rotates text counterclockwise about its origin.
      final (x, y) = switch (element.rotation) {
        90 => (element.x + offset, element.y),
        180 => (element.x, element.y - offset),
        270 => (element.x - offset, element.y),
        _ => (element.x, element.y + offset),
      };
      yield (x: x, y: y, text: text);
    }
  }

  static String _areaLine(String command, int x, int y, int width, int height) {
    // CPCL grows a horizontal LINE down and a vertical LINE to the right.
    // Its thickness argument of zero covers one dot.
    if (width == 1) return '$command $x $y $x ${y + height - 1} 0';
    return '$command $x $y ${x + width - 1} $y ${height - 1}';
  }

  static String? _encodingCommand(Encoding encoding, String? declaredPage) =>
      switch (encoding) {
        KoiGbkEncoding() => 'ENCODING GB18030',
        Utf8Codec() => 'ENCODING UTF-8',
        AsciiCodec() => declaredPage == null ? 'COUNTRY USA' : 'ENCODING ASCII',
        _ when encoding.name == 'pc850' => 'COUNTRY CP850',
        _ => null,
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
    final image = koiNormalizeImage(
      element.imageBytes,
      width: element.width,
      threshold: element.threshold,
      dither: element.ditherMode,
    );
    final widthBytes = (image.width + 7) ~/ 8;
    final bitmapData = List<int>.filled(widthBytes * image.height, 0);
    for (var y = 0; y < image.height; y++) {
      for (var x = 0; x < image.width; x++) {
        if (image.getPixel(x, y).luminance == 0) {
          bitmapData[y * widthBytes + (x ~/ 8)] |= 0x80 >> (x % 8);
        }
      }
    }
    final header = ascii.encode(
      '${useBinaryGraphics ? 'CG' : 'EG'} '
      '$widthBytes ${image.height} ${element.x} ${element.y} ',
    );
    return [
      <int>[
        ...header,
        if (useBinaryGraphics)
          ...bitmapData
        else
          ...bitmapData.expand(
            (byte) =>
                byte.toRadixString(16).padLeft(2, '0').toUpperCase().codeUnits,
          ),
        0x0D,
        0x0A,
      ],
    ];
  }

  List<int> _cmd(String command) {
    return textEncoding.encode('$command\r\n');
  }
}
