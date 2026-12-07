import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:koi_printer_command/src/model/koi_print_document.dart';
import 'package:koi_printer_command/src/model/koi_print_element.dart';
import 'package:koi_printer_command/src/model/koi_types.dart';
import 'package:koi_printer_command/src/renderer/koi_command_renderer.dart';
import 'package:koi_printer_command/src/renderer/koi_label_pages.dart';
import 'package:koi_printer_command/src/renderer/koi_layout.dart';
import 'package:koi_printer_command/src/renderer/koi_render_result.dart';

const _maxFieldDots = 32000;
const _maxFieldBytes = 3072;
const _maxQuantity = 99999999;
const _dotsPerMm = {203: 8, 300: 12};

/// Returns Zebra's actual printhead density for the supported nominal DPI.
int koiZplDotsPerMillimeter(int dpi) =>
    _dotsPerMm[dpi] ?? (throw ArgumentError.value(dpi, 'dpi'));

/// Compiles positioned label documents to independent Zebra ZPL II formats.
class KoiZplRenderer implements KoiCommandRenderer {
  /// Creates a renderer for 203 and 300 DPI Zebra ZPL II labels.
  const KoiZplRenderer();

  @override
  KoiCommandProtocol get protocol => KoiCommandProtocol.zpl;

  /// Validates the original fields before a host converts text to images.
  ///
  /// Set [hostText] when the caller provides glyphs for bold and Unicode text.
  /// [dotsPerLine] is the maximum printable width of the device in dots.
  List<KoiDiagnostic> validate(
    KoiLabelDocument document, {
    bool hostText = false,
    int? dotsPerLine,
  }) {
    final elements = document.elements;
    final setup = elements.firstOrNull;
    if (setup is! KoiLabelSetupElement ||
        elements.whereType<KoiLabelSetupElement>().length != 1) {
      return const [
        KoiDiagnostic(
          'labelSetup',
          'Exactly one leading label setup is required',
        ),
      ];
    }

    final diagnostics = <KoiDiagnostic>[];
    final raw = elements.any((e) => e is KoiRawCommandElement);
    if (elements.length == 1) {
      diagnostics.add(
        const KoiDiagnostic(
          'emptyOutput',
          'Label has no drawing or print element',
        ),
      );
    }
    for (var i = raw ? 1 : 0; i < elements.length; i++) {
      final path = 'elements[$i]';
      final e = elements[i];
      void fail(String code, String message, [String? property]) =>
          diagnostics.add(
            KoiDiagnostic(code, message, path: path, property: property),
          );
      if (raw) {
        if (e is! KoiRawCommandElement || !koiIsCompleteRawZpl(e.command)) {
          fail(
            'zplRaw',
            'Use only complete ASCII ZPL formats or only structured elements',
          );
        }
        continue;
      }
      final origin = _originOf(e);
      if (origin != null &&
          (!_coordinate(origin.$1) || !_coordinate(origin.$2))) {
        fail('invalidPosition', 'ZPL field origin must be in 0..32000 dots');
      }
      switch (e) {
        case KoiLabelSetupElement():
          _validateSetup(e, dotsPerLine, fail);
        case KoiPositionedTextElement():
          if (!_size(e.fontSize) ||
              e.fontSize * math.max(e.xScale, e.yScale) > _maxFieldDots ||
              (!hostText &&
                  (e.fontSize * e.xScale ~/ 2 < 10 ||
                      e.fontSize * e.yScale < 10))) {
            fail('invalidTextSize', 'Invalid ZPL font dimensions', 'fontSize');
          }
          if (!hostText && e.bold) {
            fail(
              'unsupported',
              'Bold text requires the host glyph rasterizer',
              'bold',
            );
          }
          _validateText(
            e.text,
            e.font,
            e.rotation,
            e.xScale,
            e.yScale,
            fail,
            hostText: hostText,
          );
        case KoiLabelBlockTextElement():
          if (!_size(e.width) ||
              !_size(e.height) ||
              e.space < 0 ||
              e.space > 9999) {
            fail(
              'invalidTextSize',
              'Invalid ZPL text block dimensions or spacing',
            );
          }
          if (e.align < 0 || e.align > (hostText ? 3 : 2)) {
            fail(
              'unsupported',
              'This ZPL block alignment requires the host glyph rasterizer',
              'align',
            );
          }
          if (e.fit < 0 || e.fit > (hostText ? 1 : 0)) {
            fail(
              'unsupported',
              'ZPL text block fit mode is unsupported',
              'fit',
            );
          }
          _validateText(
            e.text,
            e.font,
            e.rotation,
            e.xScale,
            e.yScale,
            fail,
            hostText: hostText,
            multiline: true,
          );
        case KoiPositionedBarcodeElement():
          if (e.narrow < 1 ||
              e.narrow > 10 ||
              !_size(e.height) ||
              !_validRotation(e.rotation) ||
              ![0, 1].contains(e.readable)) {
            fail(
              'invalidBarcode',
              'Invalid ZPL linear barcode dimensions or rotation',
            );
            break;
          }
          try {
            _linearBarcode(e);
          } on FormatException catch (error) {
            fail('invalidBarcode', error.message);
          }
        case KoiPositionedQrCodeElement():
          if (e.data.isEmpty ||
              e.cellSize < 1 ||
              e.cellSize > 10 ||
              !_validRotation(e.rotation) ||
              !['L', 'M', 'Q', 'H'].contains(e.eccLevel) ||
              _hasControl(e.data)) {
            fail('invalidQr', 'Invalid ZPL QR field');
          }
        case KoiLabelBoxElement():
          if (!_size(e.width) ||
              !_size(e.height) ||
              !_size(e.thickness) ||
              e.thickness > math.min(e.width, e.height)) {
            fail('invalidSize', 'Invalid ZPL box size or thickness');
          }
        case KoiLabelLineElement(:final width, :final height) ||
            KoiLabelReverseElement(:final width, :final height):
          if (!_size(width) || !_size(height)) {
            fail('invalidSize', 'Invalid ZPL line or reverse area dimensions');
          }
        case KoiLabelImageElement():
          final width = e.width;
          if ((width != null && !_size(width)) ||
              e.threshold < 0 ||
              e.threshold > 255) {
            fail('invalidImage', 'Invalid ZPL image width or threshold');
          }
        case KoiLabelCircleElement():
          if (e.diameter < 3 ||
              e.diameter > 4095 ||
              e.thickness < 1 ||
              e.thickness > e.diameter) {
            fail('invalidSize', 'Invalid ZPL circle diameter or thickness');
          }
        case KoiLabelEllipseElement():
          if (e.width < 3 ||
              e.height < 3 ||
              e.width > 4095 ||
              e.height > 4095 ||
              e.thickness < 1 ||
              e.thickness > math.min(e.width, e.height)) {
            fail('invalidSize', 'Invalid ZPL ellipse size or thickness');
          }
        case KoiLabelDiagonalElement():
          if (!_coordinate(e.xEnd) ||
              !_coordinate(e.yEnd) ||
              !_size(e.thickness)) {
            fail('invalidSize', 'Invalid ZPL diagonal endpoint or thickness');
          }
        case KoiLabelPdf417Element():
          try {
            _pdf417Sizing(e);
          } on FormatException catch (error) {
            fail('invalidBarcode', error.message);
          }
        case KoiLabelPrintElement():
          if (e.copies < 1 || e.sets < 1 || e.copies > _maxQuantity ~/ e.sets) {
            fail('copies', 'ZPL permits 1..99999999 total labels');
          }
        case KoiLabelForEachElement():
          fail('unexpandedTemplate', 'Expand template before rendering');
        case KoiLabelBeepElement() ||
            KoiLabelCutElement() ||
            KoiLabelFeedElement():
          fail(
            'unsupported',
            'This device operation requires a verified ZPL device profile',
          );
        case KoiRawCommandElement():
          break; // Handled before any structured field validation.
      }
    }
    return diagnostics;
  }

  /// Whether [element] uses a UTF-8 bitmap instead of Zebra's native QR field.
  static bool usesQrBitmap(KoiPositionedQrCodeElement element) =>
      element.rotation != 0 || !_isAscii(element.data);

  /// Generates a UTF-8 QR bitmap, including its quiet zone.
  ///
  /// The returned position is the rotated image's top-left corner. The input
  /// [element] locates the symbol's top-left ink corner before rotation.
  static KoiLabelImageElement qrBitmap(KoiPositionedQrCodeElement element) {
    final raster = KoiLayoutPlanner.qrImage(
      element.data,
      correction: _qrCorrection(element.eccLevel),
      moduleDots: element.cellSize,
    );
    final quiet = KoiLayoutPlanner.qrQuietZoneModules * element.cellSize;
    final far = raster.widthDots - quiet;
    final (dx, dy) = switch (element.rotation) {
      90 => (-far, -quiet),
      180 => (-far, -far),
      270 => (-quiet, -far),
      _ => (-quiet, -quiet),
    };
    var bytes = raster.bytes;
    if (element.rotation != 0) {
      final source = img.decodePng(bytes)!;
      bytes = Uint8List.fromList(
        img.encodePng(img.copyRotate(source, angle: element.rotation)),
      );
    }
    return KoiLabelImageElement(
      x: element.x + dx,
      y: element.y + dy,
      imageBytes: bytes,
    );
  }

  @override
  KoiRenderResult render(
    KoiPrintDocument document, {
    KoiRenderContext? context,
    KoiQrRenderStrategy? qrStrategy,
    int? dotsPerLine,
  }) {
    if (document is! KoiLabelDocument) {
      return koiCompile(document, protocol, () => const []);
    }
    final setup = document.elements
        .whereType<KoiLabelSetupElement>()
        .firstOrNull;
    final dpi = setup?.dpi ?? 203;
    final dpmm = _dotsPerMm[dpi] ?? 8;
    return koiCompile(
      document,
      protocol,
      () => [
        for (final page in koiPlanLabelPages(
          document,
          protocol,
          requirePrint: true,
        ))
          if (koiHasRawLabelPrint(page, protocol))
            ...page.elements.whereType<KoiRawCommandElement>().map(
              (field) => ascii.encode(field.command),
            )
          else
            _renderPage(page, dpmm),
      ],
      layout: KoiLayout(widthDots: (setup?.widthMm ?? 80) * dpmm, dpi: dpi),
      diagnostics: validate(
        document,
        dotsPerLine: dotsPerLine ?? context?.dotsPerLine,
      ),
    );
  }
}

typedef _ReportProblem = void Function(String, String, [String?]);

bool _coordinate(int value) => value >= 0 && value <= _maxFieldDots;
bool _size(int value) => value >= 1 && value <= _maxFieldDots;
bool _validRotation(int rotation) => [0, 90, 180, 270].contains(rotation);
bool _hasControl(String value) =>
    value.codeUnits.any((unit) => unit < 32 || unit == 127);
bool _isAscii(String value) => value.codeUnits.every((unit) => unit <= 126);

(int, int)? _originOf(KoiLabelElement field) => switch (field) {
  KoiPositionedTextElement(:final x, :final y) ||
  KoiLabelBlockTextElement(:final x, :final y) ||
  KoiPositionedBarcodeElement(:final x, :final y) ||
  KoiPositionedQrCodeElement(:final x, :final y) ||
  KoiLabelBoxElement(:final x, :final y) ||
  KoiLabelReverseElement(:final x, :final y) ||
  KoiLabelLineElement(:final x, :final y) ||
  KoiLabelImageElement(:final x, :final y) ||
  KoiLabelCircleElement(:final x, :final y) ||
  KoiLabelEllipseElement(:final x, :final y) ||
  KoiLabelDiagonalElement(:final x, :final y) ||
  KoiLabelPdf417Element(:final x, :final y) => (x, y),
  _ => null,
};

void _validateSetup(
  KoiLabelSetupElement e,
  int? maxWidth,
  _ReportProblem fail,
) {
  final dpmm = _dotsPerMm[e.dpi];
  if (dpmm == null) {
    fail('unsupported', 'ZPL supports 203 or 300 DPI', 'dpi');
  } else {
    final width = e.widthMm * dpmm;
    if (!_size(width) || !_size(e.heightMm * dpmm)) {
      fail('invalidSize', 'ZPL label dimensions must be in 1..32000 dots');
    } else if (maxWidth != null && width > maxWidth) {
      fail(
        'invalidSize',
        'Label exceeds the device printable width',
        'widthMm',
      );
    }
  }
  if (!_coordinate(e.referenceX) || !_coordinate(e.referenceY)) {
    fail('invalidPosition', 'ZPL label home must be in 0..32000 dots');
  }
  if (e.codepage != null) {
    fail('unsupported', 'ZPL selects the field encoding', 'codepage');
  }
  if (e.density != null || e.speed != null) {
    fail('unsupported', 'Set density and speed on the target ZPL device');
  }
  if (e.blackMarkMm != 0 ||
      (e.paperType == KoiLabelPaperType.gap && e.gapMm != 2)) {
    fail(
      'unsupported',
      'Calibrate label gap or black mark on the target device',
    );
  }
}

void _validateText(
  String text,
  String font,
  int rotation,
  int xScale,
  int yScale,
  _ReportProblem fail, {
  required bool hostText,
  bool multiline = false,
}) {
  if (!_validRotation(rotation) ||
      xScale < 1 ||
      yScale < 1 ||
      xScale > 10 ||
      yScale > 10) {
    fail('invalidTextSize', 'Invalid ZPL text rotation or scale');
  }
  final alias = font.toUpperCase();
  if (alias != 'TSS24.BF2' &&
      (!hostText ||
          !['SARASAMONO', 'PACKAGES/KOI_PRINTER/SARASAMONO'].contains(alias))) {
    fail('unsupported', 'Use the portable label font in ZPL', 'font');
  }
  final content = multiline ? text.replaceAll(RegExp(r'[\r\n]'), '') : text;
  if (_hasControl(content)) {
    fail('invalidText', 'Control character in ZPL text', 'text');
  } else if (!hostText && !_isAscii(content)) {
    fail(
      'unsupported',
      'Unicode text requires the host glyph rasterizer',
      'text',
    );
  } else if (!hostText && content.length > _maxFieldBytes) {
    fail('invalidText', 'ZPL text exceeds the field capacity', 'text');
  }
}

const _maxGraphicBytes = 99999;

List<int> _renderPage(KoiLabelDocument page, int dpmm) {
  final setup = page.elements.first as KoiLabelSetupElement;
  final width = setup.widthMm * dpmm;
  final height = setup.heightMm * dpmm;
  final media = switch (setup.paperType) {
    KoiLabelPaperType.gap => 'W',
    KoiLabelPaperType.blackMark => 'M,0',
    KoiLabelPaperType.continuous => 'N',
  };
  final out = StringBuffer('^XA\n')
    ..writeln('^MN$media^PW$width^LL$height,Y')
    ..writeln('^LH${setup.referenceX},${setup.referenceY}')
    ..writeln('^PO${setup.direction == KoiLabelDirection.forward ? 'N' : 'I'}')
    ..writeln('^CI13^FWN^LRN^PMN');
  for (final e in page.elements.skip(1)) {
    switch (e) {
      case KoiPositionedTextElement():
        if (e.text.isNotEmpty) {
          _writeText(
            out,
            e.text,
            e.x,
            e.y,
            e.rotation,
            e.fontSize * e.yScale,
            math.max(1, e.fontSize * e.xScale ~/ 2),
          );
        }
      case KoiLabelBlockTextElement():
        _writeBlockText(out, e);
      case KoiLabelBoxElement():
        _writeBox(out, e.x, e.y, e.width, e.height, e.thickness);
      case KoiLabelLineElement():
        _writeBox(
          out,
          e.x,
          e.y,
          e.width,
          e.height,
          math.min(e.width, e.height),
        );
      case KoiLabelReverseElement():
        _writeBox(
          out,
          e.x,
          e.y,
          e.width,
          e.height,
          math.min(e.width, e.height),
          reverse: true,
        );
      case KoiLabelImageElement():
        _writeImageField(out, e, width, height);
      case KoiLabelCircleElement():
        out.writeln('^FO${e.x},${e.y}^GC${e.diameter},${e.thickness},B^FS');
      case KoiLabelEllipseElement():
        out.writeln(
          '^FO${e.x},${e.y}^GE${e.width},${e.height},${e.thickness},B^FS',
        );
      case KoiLabelDiagonalElement():
        _writeDiagonal(out, e);
      case KoiPositionedBarcodeElement():
        _writeBarcode(out, e, width, height);
      case KoiPositionedQrCodeElement():
        _writeQr(out, e, width, height);
      case KoiLabelPdf417Element():
        _writePdf417(out, e, width, height);
      case KoiLabelPrintElement():
        out.writeln('^PQ${e.copies * e.sets},0,0,N');
      case KoiLabelSetupElement() ||
          KoiLabelForEachElement() ||
          KoiLabelBeepElement() ||
          KoiLabelCutElement() ||
          KoiLabelFeedElement() ||
          KoiRawCommandElement():
        throw StateError('Unexpected ZPL field after validation: $e');
    }
  }
  out.writeln('^XZ');
  return ascii.encode(out.toString());
}

String _orientation(int degrees) => switch (degrees) {
  90 => 'R',
  180 => 'I',
  270 => 'B',
  _ => 'N',
};

String _hexByte(int byte) =>
    byte.toRadixString(16).padLeft(2, '0').toUpperCase();

String _field(String data) {
  final escaped = StringBuffer('^FH_^FD');
  for (final unit in data.codeUnits) {
    if (unit == 94 || unit == 126 || unit == 95 || unit == 92) {
      escaped.write('_${_hexByte(unit)}');
    } else {
      escaped.writeCharCode(unit);
    }
  }
  return '$escaped^FS';
}

void _writeText(
  StringBuffer out,
  String text,
  int x,
  int y,
  int rotation,
  int h,
  int w,
) {
  out.writeln('^FO$x,$y^A0${_orientation(rotation)},$h,$w${_field(text)}');
}

void _writeBlockText(StringBuffer out, KoiLabelBlockTextElement e) {
  final width = 12 * e.xScale;
  final height = 24 * e.yScale;
  if (width > e.width || height > e.height) {
    throw const FormatException('Text glyph exceeds the ZPL block');
  }
  final advance = height + e.space;
  final lines = KoiLayoutPlanner.blockLines(
    e.text.replaceAll('\r\n', '\n').replaceAll('\r', '\n'),
    e.width,
    e.xScale,
  );
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final offset = i * advance;
    if (offset + height > e.height) break;
    if (line.isEmpty) continue;
    final remaining = e.width - line.length * width;
    final align = switch (e.align) {
      1 => remaining ~/ 2,
      2 => remaining,
      _ => 0,
    };
    final (dx, dy) = switch (e.rotation) {
      90 => (-offset, align),
      180 => (-align, -offset),
      270 => (offset, -align),
      _ => (align, offset),
    };
    final x = e.x + dx;
    final y = e.y + dy;
    if (!_coordinate(x) || !_coordinate(y)) {
      throw const FormatException('ZPL text block origin is outside the label');
    }
    _writeText(out, line, x, y, e.rotation, height, width);
  }
}

void _writeBox(
  StringBuffer out,
  int x,
  int y,
  int w,
  int h,
  int t, {
  bool reverse = false,
}) {
  out.writeln('^FO$x,$y${reverse ? '^FR' : ''}^GB$w,$h,$t,B,0^FS');
}

void _writeDiagonal(StringBuffer out, KoiLabelDiagonalElement e) {
  final x = math.min(e.x, e.xEnd);
  final y = math.min(e.y, e.yEnd);
  final dx = e.xEnd - e.x;
  final dy = e.yEnd - e.y;
  final w = math.max(dx.abs() + 1, e.thickness);
  final h = math.max(dy.abs() + 1, e.thickness);
  if (dx == 0 || dy == 0) {
    _writeBox(out, x, y, w, h, math.min(w, h));
  } else if (w < 3 || h < 3 || w > _maxFieldDots || h > _maxFieldDots) {
    throw const FormatException(
      'ZPL diagonals require width and height in 3..32000 dots',
    );
  } else {
    // ZPL R slopes up, visually "/", and L slopes down, visually "\".
    final lean = dx.sign == dy.sign ? 'L' : 'R';
    out.writeln('^FO$x,$y^GD$w,$h,${e.thickness},B,$lean^FS');
  }
}

void _writeImageField(
  StringBuffer out,
  KoiLabelImageElement e,
  int width,
  int height,
) {
  final image = koiNormalizeImage(
    e.imageBytes,
    width: e.width,
    threshold: e.threshold,
    dither: e.ditherMode,
  );
  if (e.x < 0 ||
      e.y < 0 ||
      e.x + image.width > width ||
      e.y + image.height > height) {
    throw const FormatException('ZPL image does not fit the label');
  }
  final rowBytes = (image.width + 7) ~/ 8;
  final maxRows = _maxGraphicBytes ~/ rowBytes;
  for (var first = 0; first < image.height; first += maxRows) {
    final rows = math.min(maxRows, image.height - first);
    final byteCount = rowBytes * rows;
    out.write('^FO${e.x},${e.y + first}^GFA,$byteCount,$byteCount,$rowBytes,');
    for (var y = first; y < first + rows; y++) {
      for (var x = 0; x < image.width; x += 8) {
        var bits = 0;
        for (var bit = 0; bit < 8 && x + bit < image.width; bit++) {
          if (image.getPixel(x + bit, y).luminance == 0) bits |= 128 >> bit;
        }
        out.write(_hexByte(bits));
      }
    }
    out.writeln('^FS');
  }
}

KoiQrCorrection _qrCorrection(String level) => switch (level) {
  'L' => KoiQrCorrection.low,
  'M' => KoiQrCorrection.medium,
  'Q' => KoiQrCorrection.quartile,
  _ => KoiQrCorrection.high,
};

void _writeQr(
  StringBuffer out,
  KoiPositionedQrCodeElement e,
  int width,
  int height,
) {
  if (KoiZplRenderer.usesQrBitmap(e)) {
    _writeImageField(out, KoiZplRenderer.qrBitmap(e), width, height);
    return;
  }
  final level = _qrCorrection(e.eccLevel);
  final modules = KoiLayoutPlanner.qrPayloadModules(
    ascii.encode(e.data),
    correction: level,
  );
  final quiet = KoiLayoutPlanner.qrQuietZoneModules * e.cellSize;
  final span = modules * e.cellSize + quiet;
  if (e.x < quiet || e.y < quiet || e.x + span > width || e.y + span > height) {
    throw const FormatException(
      'ZPL QR symbol and its quiet zone must fit the label',
    );
  }
  out.writeln(
    '^FO${e.x},${e.y}^BQN,2,${e.cellSize}${_field('${e.eccLevel}A,${e.data}')}',
  );
}

typedef _BarcodeField = ({
  String command,
  String data,
  int width,
  int quiet,
  String ratio,
});

const _linearAlphabet = r'0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ .$/+%-';
final _digits = RegExp(r'^\d+$');
final _codabar = RegExp(r'^[A-D][0-9$+\-./:]+[A-D]$');

_BarcodeField _linearBarcode(KoiPositionedBarcodeElement e) {
  final data = e.data;
  if (data.isEmpty ||
      data.length > _maxFieldBytes ||
      _hasControl(data) ||
      !_isAscii(data)) {
    throw const FormatException('Use printable ASCII ZPL barcode data');
  }
  final orientation = _orientation(e.rotation);
  final readable = e.readable == 0 ? 'N' : 'Y';
  final style = '$orientation,${e.height},$readable,N';
  final n = e.narrow;
  final w = e.wide;
  final type = e.type.toUpperCase();
  // Legacy fixed-ratio elements use the same default value in both fields.
  final isVariable = [
    '39',
    'CODE39',
    'ITF',
    'I2OF5',
    '25',
    'CODABAR',
    'CODA',
  ].contains(type);
  final wide = isVariable && w == n ? 2 * n : w;
  final ratioTimesTen = isVariable ? 10 * wide ~/ n : 20;
  if (w <= 0 ||
      (isVariable &&
          (wide * 10 % n != 0 || ratioTimesTen < 20 || ratioTimesTen > 30))) {
    throw const FormatException(
      'Wide and narrow bars do not match a ZPL barcode ratio',
    );
  }
  final ratio = '${ratioTimesTen ~/ 10}.${ratioTimesTen % 10}';
  final (command, payload, dots, quietModules) = switch (type) {
    '128' || 'CODE128' => (
      '^BC$style,N,N',
      _code128Field(data),
      ((data.length + 2) * 11 + 13) * n,
      10,
    ),
    '39' || 'CODE39' => (
      '^B3$orientation,N,${e.height},$readable,N',
      _requireAlphabet(data, _linearAlphabet),
      (data.length + 2) * (6 * n + 3 * wide) + (data.length + 1) * n,
      10,
    ),
    '93' || 'CODE93' => (
      '^BA$style,N',
      _requireAlphabet(data, _linearAlphabet),
      ((data.length + 4) * 9 + 1) * n,
      10,
    ),
    'EAN13' || 'JAN13' => ('^BE$style', _retailBody(data, 12), 95 * n, 11),
    'EAN8' || 'JAN8' => ('^B8$style', _retailBody(data, 7), 67 * n, 7),
    'UPCA' => ('^BU$style,Y', _retailBody(data, 11), 95 * n, 9),
    'UPCE' => ('^B9$style,Y', _expandUpcE(data), 51 * n, 9),
    'ITF' || 'I2OF5' || '25' => (
      '^B2$style,N',
      _itfPayload(data),
      data.length ~/ 2 * (6 * n + 4 * wide) + 6 * n + wide,
      10,
    ),
    'CODABAR' ||
    'CODA' => _codabarField(data, orientation, e.height, readable, n, wide),
    _ => throw const FormatException('Unsupported ZPL linear symbology'),
  };
  if (payload.length > _maxFieldBytes) {
    throw const FormatException('ZPL barcode exceeds the field capacity');
  }
  if (type == 'UPCA' && e.height > 9999) {
    throw const FormatException('ZPL UPC-A height must be in 1..9999 dots');
  }
  return (
    command: command,
    data: payload,
    width: dots,
    quiet: quietModules * n,
    ratio: ratio,
  );
}

String _code128Field(String data) {
  final encoded = data
      .replaceAll('>', '>0')
      .replaceAll('^', '><')
      .replaceAll('~', '>=');
  return '>:$encoded';
}

String _requireAlphabet(String value, String alphabet) {
  if (value.codeUnits.any(
    (unit) => !alphabet.contains(String.fromCharCode(unit)),
  )) {
    throw const FormatException(
      'Character outside the supported barcode alphabet',
    );
  }
  return value;
}

String _itfPayload(String value) {
  if (!_digits.hasMatch(value) || value.length.isOdd) {
    throw const FormatException(
      'Interleaved 2 of 5 requires an even number of digits',
    );
  }
  return value;
}

(String, String, int, int) _codabarField(
  String value,
  String orientation,
  int height,
  String readable,
  int narrow,
  int wide,
) {
  final data = value.toUpperCase();
  if (!_codabar.hasMatch(data)) {
    throw const FormatException(
      'Codabar requires start and stop characters A..D',
    );
  }
  final wideElements = data.codeUnits.fold<int>(
    0,
    (count, unit) =>
        count + (r'0123456789-$'.contains(String.fromCharCode(unit)) ? 2 : 3),
  );
  final width =
      (data.length * 8 - wideElements - 1) * narrow + wideElements * wide;
  return (
    '^BK$orientation,N,$height,$readable,N,${data[0]},${data[data.length - 1]}',
    data.substring(1, data.length - 1),
    width,
    10,
  );
}

int _retailCheckDigit(String body) {
  var sum = 0;
  var multiple = 3;
  for (var i = body.length - 1; i >= 0; i--) {
    sum += (body.codeUnitAt(i) - 48) * multiple;
    multiple = 4 - multiple;
  }
  return (10 - sum % 10) % 10;
}

String _retailBody(String value, int length) {
  if (!_digits.hasMatch(value) ||
      (value.length != length && value.length != length + 1)) {
    throw FormatException(
      'Retail barcode requires $length data digits and an optional check digit',
    );
  }
  final body = value.substring(0, length);
  if (value.length > length &&
      value.codeUnitAt(length) - 48 != _retailCheckDigit(body)) {
    throw const FormatException('Invalid retail barcode check digit');
  }
  return body;
}

String _expandUpcE(String input) {
  if (!_digits.hasMatch(input) ||
      input.length < 6 ||
      input.length > 8 ||
      (input.length > 6 && input[0] != '0')) {
    throw const FormatException(
      'ZPL UPC-E requires system 0 and six compressed digits',
    );
  }
  final digits = input.length == 6 ? input : input.substring(1, 7);
  final last = digits[5];
  final expanded = switch (last) {
    '0' ||
    '1' ||
    '2' => '${digits.substring(0, 2)}${last}0000${digits.substring(2, 5)}',
    '3' when int.parse(digits[2]) >= 3 =>
      '${digits.substring(0, 3)}00000${digits.substring(3, 5)}',
    '4' when digits[3] != '0' => '${digits.substring(0, 4)}00000${digits[4]}',
    '5' ||
    '6' ||
    '7' ||
    '8' ||
    '9' when digits[4] != '0' => '${digits.substring(0, 5)}0000$last',
    _ => throw const FormatException(
      'UPC-E digits are not in their canonical zero-suppressed form',
    ),
  };
  if (input.length == 8 &&
      input.codeUnitAt(7) - 48 != _retailCheckDigit('0$expanded')) {
    throw const FormatException('Invalid UPC-E check digit');
  }
  return expanded;
}

void _writeBarcode(
  StringBuffer out,
  KoiPositionedBarcodeElement e,
  int width,
  int height,
) {
  final field = _linearBarcode(e);
  final (x, y) = _rotatedOrigin(e.x, e.y, field.width, e.height, e.rotation);
  final vertical = e.rotation == 90 || e.rotation == 270;
  final (axis, limit) = vertical ? (y, height) : (x, width);
  final (across, acrossLimit) = vertical ? (x, width) : (y, height);
  if (axis < field.quiet || axis + field.width + field.quiet > limit) {
    throw const FormatException(
      'ZPL barcode pattern and its quiet zone must fit the label',
    );
  }
  if (across < 0 || across + e.height > acrossLimit) {
    throw const FormatException('ZPL barcode height does not fit the label');
  }
  out.writeln(
    '^FO$x,$y^BY${e.narrow},${field.ratio}'
    '${field.command}${_field(field.data)}',
  );
}

(int, int) _rotatedOrigin(int x, int y, int w, int h, int rotation) =>
    switch (rotation) {
      90 => (x - h, y),
      180 => (x - w, y - h),
      270 => (x, y - w),
      _ => (x, y),
    };

({int module, int rows, int rowHeight}) _pdf417Sizing(KoiLabelPdf417Element e) {
  if (!_size(e.width) ||
      !_size(e.height) ||
      !_validRotation(e.rotation) ||
      e.errorLevel < 0 ||
      e.errorLevel > 8 ||
      e.columns < 1 ||
      e.columns > 30 ||
      e.rows < 0 ||
      e.rows > 90 ||
      (e.rows > 0 && e.rows < 3) ||
      e.option.isNotEmpty ||
      e.data.isEmpty ||
      !_isAscii(e.data) ||
      _hasControl(e.data) ||
      e.data.contains(r'\') ||
      e.data.length > _maxFieldBytes) {
    throw const FormatException('Invalid ZPL PDF417 size, data or options');
  }
  // The bounded symbol contains start, two row indicators and stop patterns.
  final module = math.min(10, e.width ~/ (17 * (e.columns + 4) + 1));
  // Each byte can use up to one codeword, plus mode and length codewords.
  // Use a conservative row budget without relying on printer auto-compaction.
  final words = e.data.length + 3 + (1 << (e.errorLevel + 1));
  final rows = math.max(3, (words + e.columns - 1) ~/ e.columns);
  final budget = e.rows == 0 ? rows : e.rows;
  if (module == 0 ||
      rows > budget ||
      budget > 90 ||
      budget * 3 * module > e.height) {
    throw const FormatException(
      'ZPL PDF417 data and quiet zones exceed the requested size',
    );
  }
  return (module: module, rows: budget, rowHeight: 3);
}

void _writePdf417(
  StringBuffer out,
  KoiLabelPdf417Element e,
  int width,
  int height,
) {
  final size = _pdf417Sizing(e);
  final (x, y) = _rotatedOrigin(e.x, e.y, e.width, e.height, e.rotation);
  final (w, h) = e.rotation == 90 || e.rotation == 270
      ? (e.height, e.width)
      : (e.width, e.height);
  if (x < 0 || y < 0 || x + w > width || y + h > height) {
    throw const FormatException('ZPL PDF417 does not fit the label');
  }
  out.writeln(
    '^FO$x,$y^BY${size.module}^B7${_orientation(e.rotation)},'
    '${size.rowHeight},${e.errorLevel},${e.columns},${size.rows},N'
    '${_field(e.data)}',
  );
}
