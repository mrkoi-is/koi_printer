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
import 'package:koi_printer_command/src/renderer/koi_zpl_barcode_runs.dart';

part 'koi_pdf417.dart';
part 'koi_pdf417_patterns.dart';

const _maxFieldDots = 32000;
const _maxFieldBytes = 3072;
const _maxQuantity = 99999999;
const _dotsPerMm = {203: 8, 300: 12};

/// Returns Zebra's actual printhead density for the supported nominal DPI.
int koiZplDotsPerMillimeter(int dpi) =>
    _dotsPerMm[dpi] ?? (throw ArgumentError.value(dpi, 'dpi'));

/// ZPL linear barcode geometry and interpretation text before rotation.
typedef KoiZplLinearBarcodeLayout = ({
  String type,
  int widthDots,
  int heightDots,
  int quietZoneDots,
  double wideToNarrowRatio,
  String displayData,
  String? captionText,
  int captionHeightDots,
  int captionGapDots,
  int captionWidthDots,
  int captionOffsetDots,
});

/// Geometry of a ZPL PDF417 symbol before rotation, excluding its quiet zone.
typedef KoiZplPdf417Plan = ({
  int columns,
  int rows,
  int errorLevel,
  int moduleDots,
  int rowHeightModules,
  int quietZoneDots,
  int widthDots,
  int heightDots,
});

/// Compiles positioned label documents to independent Zebra ZPL II formats.
class KoiZplRenderer implements KoiCommandRenderer {
  /// Creates a renderer for 203 and 300 DPI Zebra ZPL II labels.
  const KoiZplRenderer({this.labelLengthAppliesToAllMedia = true});

  /// Whether each format's length also overrides gap and mark calibration.
  final bool labelLengthAppliesToAllMedia;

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
    if (raw && setup.hasZplPrintRate) {
      diagnostics.add(
        const KoiDiagnostic(
          'zplRaw',
          'Specify ^PR inside the raw format or use a structured label',
          path: 'elements[0]',
        ),
      );
    }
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
      if (raw && e is! KoiRawCommandElement) {
        fail(
          'zplRaw',
          'Use only complete ASCII ZPL formats or only structured elements',
        );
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
          try {
            _linearBarcode(_resolveBarHeight(e, setup));
          } on FormatException catch (error) {
            fail(
              'invalidBarcode',
              error.message,
              e.inheritZplHeight && setup.zplBarcodeHeight == null
                  ? 'inheritZplHeight'
                  : null,
            );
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
          if (!koiIsCompleteRawZpl(e.command)) {
            fail(
              'zplRaw',
              'Use only complete ASCII ZPL formats or only structured elements',
            );
          }
      }
    }
    return diagnostics;
  }

  /// Describes a linear barcode before rotation, using the emitted ZPL model.
  ///
  /// [element] uses its authored data. The result supplies a normalized
  /// symbology, the printed pattern width, the larger of the two quiet zones,
  /// the selected bar ratio, and the separately positioned interpretation text
  /// when enabled. Pass [setup] for bars inheriting the label height.
  /// Invalid inputs throw [FormatException].
  static KoiZplLinearBarcodeLayout linearBarcodeLayout(
    KoiPositionedBarcodeElement element, {
    KoiLabelSetupElement? setup,
  }) => linearBarcodePattern(element, setup: setup).layout;

  /// Returns the layout and alternating ink/gap widths for a linear barcode.
  ///
  /// Code39, Code93, ITF and Codabar use the same runs for width validation.
  /// The pattern excludes quiet zones.
  static ({KoiZplLinearBarcodeLayout layout, List<int> runs})
  linearBarcodePattern(
    KoiPositionedBarcodeElement element, {
    KoiLabelSetupElement? setup,
  }) {
    final resolved = _resolveBarHeight(element, setup);
    final field = _linearBarcode(resolved);
    final caption = field.caption;
    return (
      layout: (
        type: field.type,
        widthDots: field.width,
        heightDots:
            resolved.height + (caption?.gap ?? 0) + (caption?.height ?? 0),
        quietZoneDots: field.quiet,
        wideToNarrowRatio: field.ratio,
        displayData: field.displayData,
        captionText: caption?.text,
        captionHeightDots: caption?.height ?? 0,
        captionGapDots: caption?.gap ?? 0,
        captionWidthDots: caption?.width ?? 0,
        captionOffsetDots: caption?.offset ?? 0,
      ),
      runs: field.runs,
    );
  }

  /// Returns the printed PDF417 symbol extent before rotation, in dots.
  ///
  /// The layout omits the quiet zone around the symbol.
  static ({int widthDots, int heightDots}) pdf417Layout(
    KoiLabelPdf417Element element,
  ) {
    final plan = pdf417Plan(element);
    return (widthDots: plan.widthDots, heightDots: plan.heightDots);
  }

  /// Returns the geometry used by both the ZPL field and its preview.
  static KoiZplPdf417Plan pdf417Plan(KoiLabelPdf417Element element) =>
      _pdf417Sizing(element);

  /// Encodes the symbol with the exact row and column count of the ZPL field.
  ///
  /// The returned rows contain one value per horizontal module (1 for dark).
  /// The caller applies the plan's module scale and row height to draw them.
  static ({KoiZplPdf417Plan plan, List<Uint8List> rows}) pdf417Pattern(
    KoiLabelPdf417Element element,
  ) {
    final plan = pdf417Plan(element);
    return (
      plan: plan,
      rows: _pdf417Rows(
        ascii.encode(element.data),
        columns: plan.columns,
        rows: plan.rows,
        errorLevel: plan.errorLevel,
      ),
    );
  }

  /// Whether [element] uses a UTF-8 bitmap instead of Zebra's native QR field.
  static bool usesQrBitmap(KoiPositionedQrCodeElement element) =>
      element.rotation != 0 || !_isAscii(element.data);

  /// Generates a QR bitmap, including its quiet zone.
  ///
  /// The returned position is the rotated image's top-left corner. The input
  /// [element] locates the symbol's top-left ink corner before rotation.
  static KoiLabelImageElement qrBitmap(KoiPositionedQrCodeElement element) {
    final correction = _qrCorrection(element.eccLevel);
    final raster = usesQrBitmap(element)
        ? KoiLayoutPlanner.qrImage(
            element.data,
            correction: correction,
            moduleDots: element.cellSize,
          )
        : KoiLayoutPlanner.qrPayloadImage(
            ascii.encode(element.data),
            correction: correction,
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
    final label = document is KoiLabelDocument ? document : null;
    final setup = label?.elements.whereType<KoiLabelSetupElement>().firstOrNull;
    final dpi = setup?.dpi ?? 203;
    final dpmm = _dotsPerMm[dpi] ?? 8;
    final widthMm = setup?.widthMm ?? 80;
    return koiCompile(
      document,
      protocol,
      () {
        final chunks = <List<int>>[];
        var fieldOffset = 0;
        for (final page in koiPlanLabelPages(
          label!,
          protocol,
          requirePrint: true,
        )) {
          if (koiHasRawLabelPrint(page, protocol)) {
            chunks.addAll(
              page.elements.whereType<KoiRawCommandElement>().map(
                (field) => ascii.encode(field.command),
              ),
            );
          } else {
            chunks.add(
              _renderPage(
                page,
                dpmm,
                labelLengthAppliesToAllMedia,
                fieldOffset,
              ),
            );
          }
          fieldOffset += page.elements.length - 1;
        }
        return chunks;
      },
      layout: label == null
          ? null
          : KoiLayout(
              widthDots: _validMediaLength(widthMm, dpmm) ? widthMm * dpmm : 0,
              dpi: dpi,
            ),
      diagnostics: label == null
          ? const []
          : validate(label, dotsPerLine: dotsPerLine ?? context?.dotsPerLine),
    );
  }
}

typedef _ReportProblem = void Function(String, String, [String?]);

bool _coordinate(int value) => value >= 0 && value <= _maxFieldDots;
bool _size(int value) => value >= 1 && value <= _maxFieldDots;
bool _validMediaLength(int millimeters, int dpmm) =>
    millimeters >= 1 && millimeters <= _maxFieldDots ~/ dpmm;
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
    if (!_validMediaLength(e.widthMm, dpmm) ||
        !_validMediaLength(e.heightMm, dpmm)) {
      fail('invalidSize', 'ZPL label dimensions must be in 1..32000 dots');
    } else if (maxWidth != null && e.widthMm * dpmm > maxWidth) {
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
  for (final (property, code, choices) in [
    ('zplPrintSpeed', e.zplPrintSpeed, koiZplPrintSpeeds),
    ('zplSlewSpeed', e.zplSlewSpeed, koiZplFeedSpeeds),
    ('zplBackfeedSpeed', e.zplBackfeedSpeed, koiZplFeedSpeeds),
  ]) {
    if (code != null && code.isNotEmpty && !choices.contains(code)) {
      fail('invalidParameter', 'Invalid ZPL ^PR speed code', property);
    }
  }
  if (e.zplBarcodeHeight case final height? when !_size(height)) {
    fail(
      'invalidSize',
      'ZPL ^BY height must be in 1..32000 dots',
      'zplBarcodeHeight',
    );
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

typedef _LabelArea = ({int width, int height, int homeX, int homeY});

bool _fitsArea(
  _LabelArea area,
  int x,
  int y,
  int width,
  int height, {
  int quietX = 0,
  int quietY = 0,
  int? quietRight,
  int? quietBottom,
}) {
  // ^FO coordinates are relative to ^LH. Only the latter moves the field's
  // physical extent, including any required empty space around it.
  final physicalX = x + area.homeX;
  final physicalY = y + area.homeY;
  return _coordinate(x) &&
      _coordinate(y) &&
      physicalX >= quietX &&
      physicalY >= quietY &&
      physicalX + width + (quietRight ?? quietX) <= area.width &&
      physicalY + height + (quietBottom ?? quietY) <= area.height;
}

bool _intersectsArea(_LabelArea area, int x, int y, int width, int height) {
  final left = x + area.homeX;
  final top = y + area.homeY;
  return left < area.width &&
      top < area.height &&
      left + width > 0 &&
      top + height > 0;
}

void _checkNativeBounds(_LabelArea area, KoiLabelElement element) {
  final bounds = switch (element) {
    KoiPositionedTextElement(:final x, :final y, :final text)
        when text.isNotEmpty =>
      (x, y, 1, 1), // ^FO is the upper-left field corner in all orientations.
    KoiLabelBoxElement(:final x, :final y, :final width, :final height) ||
    KoiLabelLineElement(:final x, :final y, :final width, :final height) ||
    KoiLabelReverseElement(:final x, :final y, :final width, :final height) ||
    KoiLabelEllipseElement(
      :final x,
      :final y,
      :final width,
      :final height,
    ) => (x, y, width, height),
    KoiLabelCircleElement(:final x, :final y, :final diameter) => (
      x,
      y,
      diameter,
      diameter,
    ),
    KoiLabelDiagonalElement() => _diagonalBounds(element),
    _ => null,
  };
  if (bounds case (final x, final y, final width, final height)) {
    if (!_intersectsArea(area, x, y, width, height)) {
      throw const FormatException('ZPL field is completely outside the label');
    }
  }
}

List<int> _renderPage(
  KoiLabelDocument page,
  int dpmm,
  bool applyLengthToAll,
  int fieldOffset,
) {
  final setup = page.elements.first as KoiLabelSetupElement;
  final width = setup.widthMm * dpmm;
  final height = setup.heightMm * dpmm;
  final area = (
    width: width,
    height: height,
    homeX: setup.referenceX,
    homeY: setup.referenceY,
  );
  // ^MN changes the media tracking state across formats. The document has no
  // printer calibration data with which to restore that state.
  final out = StringBuffer('^XA\n')
    ..writeln('^PW$width^LL$height,${applyLengthToAll ? 'Y' : 'N'}')
    ..writeln('^LH${setup.referenceX},${setup.referenceY}')
    ..writeln('^PO${setup.direction == KoiLabelDirection.forward ? 'N' : 'I'}')
    ..writeln('^CI13^FWN^LRN^PMN');
  if (setup.hasZplPrintRate) {
    final rates = [
      setup.zplPrintSpeed ?? '',
      setup.zplSlewSpeed ?? '',
      setup.zplBackfeedSpeed ?? '',
    ];
    while (rates.last.isEmpty) {
      rates.removeLast();
    }
    out.writeln('^PR${rates.join(',')}');
  }
  for (var i = 1; i < page.elements.length; i++) {
    final field = page.elements[i];
    try {
      _checkNativeBounds(area, field);
      // The page planner handles setup and raw jobs. Preflight rejects
      // unexpanded templates and unsupported device operations.
      final Object e = field;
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
          _writeBlockText(out, e, area);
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
          _writeImageField(out, e, area);
        case KoiLabelCircleElement():
          out.writeln('^FO${e.x},${e.y}^GC${e.diameter},${e.thickness},B^FS');
        case KoiLabelEllipseElement():
          out.writeln(
            '^FO${e.x},${e.y}^GE${e.width},${e.height},${e.thickness},B^FS',
          );
        case KoiLabelDiagonalElement():
          _writeDiagonal(out, e);
        case KoiPositionedBarcodeElement():
          _writeBarcode(out, _resolveBarHeight(e, setup), area);
        case KoiPositionedQrCodeElement():
          _writeQr(out, e, area);
        case KoiLabelPdf417Element():
          _writePdf417(out, e, area);
        case KoiLabelPrintElement():
          out.writeln('^PQ${e.copies * e.sets},0,0,N');
      }
    } on FormatException catch (error) {
      throw KoiFieldEncodingException(
        KoiDiagnostic(
          'encoding',
          error.message,
          path: 'elements[${fieldOffset + i}]',
        ),
      );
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
  int w, {
  String font = '0',
}) {
  out.writeln('^FO$x,$y^A$font${_orientation(rotation)},$h,$w${_field(text)}');
}

void _writeBlockText(
  StringBuffer out,
  KoiLabelBlockTextElement e,
  _LabelArea area,
) {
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
  var wroteText = false;
  var intersects = false;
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
    final vertical = e.rotation == 90 || e.rotation == 270;
    final lineWidth = line.length * width;
    wroteText = true;
    intersects |= _intersectsArea(
      area,
      x,
      y,
      vertical ? height : lineWidth,
      vertical ? lineWidth : height,
    );
    _writeText(out, line, x, y, e.rotation, height, width);
  }
  if (wroteText && !intersects) {
    throw const FormatException(
      'ZPL text block is completely outside the label',
    );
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

(int, int, int, int) _diagonalBounds(KoiLabelDiagonalElement e) => (
  math.min(e.x, e.xEnd),
  math.min(e.y, e.yEnd),
  math.max((e.xEnd - e.x).abs() + 1, e.thickness),
  math.max((e.yEnd - e.y).abs() + 1, e.thickness),
);

void _writeDiagonal(StringBuffer out, KoiLabelDiagonalElement e) {
  final (x, y, w, h) = _diagonalBounds(e);
  final dx = e.xEnd - e.x;
  final dy = e.yEnd - e.y;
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
  _LabelArea area,
) {
  final image = koiNormalizeImage(
    e.imageBytes,
    width: e.width,
    threshold: e.threshold,
    dither: e.ditherMode,
  );
  if (!_fitsArea(area, e.x, e.y, image.width, image.height)) {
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
  _LabelArea area,
) {
  if (KoiZplRenderer.usesQrBitmap(e)) {
    _writeImageField(out, KoiZplRenderer.qrBitmap(e), area);
    return;
  }
  final level = _qrCorrection(e.eccLevel);
  final modules = KoiLayoutPlanner.qrPayloadModules(
    ascii.encode(e.data),
    correction: level,
  );
  final quiet = KoiLayoutPlanner.qrQuietZoneModules * e.cellSize;
  final span = modules * e.cellSize;
  if (!_fitsArea(
    area,
    e.x,
    e.y,
    span,
    span,
    quietX: quiet,
    quietY: quiet,
  )) {
    throw const FormatException(
      'ZPL QR symbol and its quiet zone must fit the label',
    );
  }
  out.writeln(
    '^FO${e.x},${e.y}^BQN,2,${e.cellSize}${_field('${e.eccLevel}A,${e.data}')}',
  );
}

typedef _BarcodeField = ({
  String type,
  String command,
  String data,
  String displayData,
  int width,
  int quiet,
  double ratio,
  List<int> runs,
  _BarcodeCaption? caption,
});

typedef _BarcodeCaption = ({
  String text,
  String font,
  int height,
  int width,
  int offset,
  int gap,
  int glyphWidth,
});

const _linearAlphabet = r'0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ .$/+%-';
final _digits = RegExp(r'^\d+$');
final _codabar = RegExp(r'^[A-D][0-9$+\-./:]+[A-D]$');

KoiPositionedBarcodeElement _resolveBarHeight(
  KoiPositionedBarcodeElement element,
  KoiLabelSetupElement? setup,
) {
  if (!element.inheritZplHeight) return element;
  final height = setup?.zplBarcodeHeight;
  if (height == null) {
    throw const FormatException(
      'Set the ZPL ^BY default barcode height on the label',
    );
  }
  return element.copyWith(height: height);
}

_BarcodeField _linearBarcode(KoiPositionedBarcodeElement e) {
  if (e.narrow < 1 ||
      e.narrow > 10 ||
      !_size(e.height) ||
      !_validRotation(e.rotation) ||
      ![0, 1].contains(e.readable)) {
    throw const FormatException(
      'Invalid ZPL linear barcode dimensions or rotation',
    );
  }
  final type = switch (e.type.toUpperCase()) {
    'CODE128' => '128',
    'CODE39' => '39',
    'CODE93' => '93',
    'JAN13' => 'EAN13',
    'JAN8' => 'EAN8',
    'I2OF5' || '25' => 'ITF',
    'CODA' => 'CODABAR',
    final canonical => canonical,
  };
  final data = e.data;
  if (data.isEmpty ||
      data.length > _maxFieldBytes ||
      (type != '93' && (_hasControl(data) || !_isAscii(data)))) {
    throw const FormatException('Use printable ASCII ZPL barcode data');
  }
  final orientation = _orientation(e.rotation);
  final height = e.inheritZplHeight ? '' : e.height.toString();
  final style = '$orientation,$height,N,N';
  final n = e.narrow;
  final w = e.wide;
  // Legacy fixed-ratio elements use the same default value in both fields.
  final variableType = switch (type) {
    '39' => KoiBarcodeType.code39,
    'ITF' => KoiBarcodeType.itf,
    'CODABAR' => KoiBarcodeType.codabar,
    _ => null,
  };
  final isVariable = variableType != null;
  final wide = isVariable && w == n ? 2 * n : w;
  final ratioTimesTen = isVariable ? 10 * wide ~/ n : 20;
  if (w <= 0 ||
      (isVariable &&
          (wide * 10 % n != 0 || ratioTimesTen < 20 || ratioTimesTen > 30))) {
    throw const FormatException(
      'Wide and narrow bars do not match a ZPL barcode ratio',
    );
  }
  final upcE = type == 'UPCE' ? _upcEField(data) : null;
  final (command, payload, dots, quietModules) = switch (type) {
    '128' => (
      '^BC$style,N,N',
      _code128Field(data),
      ((data.length + 2) * 11 + 13) * n,
      10,
    ),
    '39' => (
      '^B3$orientation,N,$height,N,N',
      _requireAlphabet(data, _linearAlphabet),
      null,
      10,
    ),
    '93' => (
      '^BA$style,N',
      koiZplCode93Data(data),
      null,
      10,
    ),
    'EAN13' => ('^BE$style', _retailBody(data, 12), 95 * n, 11),
    'EAN8' => ('^B8$style', _retailBody(data, 7), 67 * n, 7),
    'UPCA' => ('^BU$style,Y', _retailBody(data, 11), 95 * n, 9),
    'UPCE' => ('^B9$style,Y', upcE!.payload, 51 * n, 9),
    'ITF' => (
      '^B2$style,N',
      _itfPayload(data),
      null,
      10,
    ),
    'CODABAR' => _codabarField(data, orientation, height),
    _ => throw const FormatException('Unsupported ZPL linear symbology'),
  };
  if (payload.length > _maxFieldBytes) {
    throw const FormatException('ZPL barcode exceeds the field capacity');
  }
  if (type == 'UPCA' && e.height > 9999) {
    throw const FormatException('ZPL UPC-A height must be in 1..9999 dots');
  }
  final displayData =
      upcE?.displayData ?? (type == 'CODABAR' ? data.toUpperCase() : data);
  final patternType = type == '93' ? KoiBarcodeType.code93 : variableType;
  final runs = patternType == null
      ? const <int>[]
      : koiBinaryBarcodeRuns(patternType, displayData, narrow: n, wide: wide);
  final width = dots ?? runs.fold<int>(0, (sum, run) => sum + run);
  return (
    type: type,
    command: command,
    data: payload,
    displayData: displayData,
    width: width,
    quiet: quietModules * n,
    ratio: ratioTimesTen / 10,
    runs: runs,
    caption: e.readable == 1
        ? _barcodeCaption(type, displayData, payload, width, n)
        : null,
  );
}

_BarcodeCaption _barcodeCaption(
  String type,
  String data,
  String payload,
  int patternWidth,
  int narrow,
) {
  final text = switch (type) {
    '39' => '*$data*',
    '93' => String.fromCharCodes(
      data.codeUnits.map((byte) => byte < 32 || byte == 127 ? 32 : byte),
    ),
    'EAN13' || 'EAN8' || 'UPCA' => '$payload${_retailCheckDigit(payload)}',
    'UPCE' =>
      '0${data.length == 6 ? data : data.substring(1, 7)}'
          '${_retailCheckDigit('0$payload')}',
    _ => data,
  };
  // Native font A is 5x9 plus a one-dot gap. Font D is 10x18 plus two dots.
  final scale = narrow == 1 ? 1 : 2;
  final width = (text.length * 6 - 1) * scale;
  return (
    text: text,
    font: narrow == 1 ? 'A' : 'D',
    height: 9 * scale,
    width: width,
    offset: (patternWidth - width) ~/ 2,
    gap: 2 * scale,
    glyphWidth: 5 * scale,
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

(String, String, int?, int) _codabarField(
  String value,
  String orientation,
  String height,
) {
  final data = value.toUpperCase();
  if (!_codabar.hasMatch(data)) {
    throw const FormatException(
      'Codabar requires start and stop characters A..D',
    );
  }
  return (
    '^BK$orientation,N,$height,N,N,${data[0]},${data[data.length - 1]}',
    data.substring(1, data.length - 1),
    null,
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

({String payload, String displayData}) _upcEField(String input) {
  if (!_digits.hasMatch(input)) {
    throw const FormatException('ZPL UPC-E requires digits');
  }
  if (input.length == 10) {
    return (payload: input, displayData: _compressUpcE(input));
  }
  if (input.length < 6 ||
      input.length > 8 ||
      (input.length > 6 && input[0] != '0')) {
    throw const FormatException(
      'ZPL UPC-E needs a ten-digit body or six compressed digits in system 0',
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
  return (payload: expanded, displayData: input);
}

String _compressUpcE(String body) {
  final manufacturer = body.substring(0, 5);
  final product = body.substring(5);
  final value = int.parse(product);
  if (manufacturer.endsWith('00')) {
    final selector = manufacturer[2];
    if (selector.compareTo('2') <= 0 && value <= 999) {
      return '${manufacturer.substring(0, 2)}${product.substring(2)}$selector';
    }
    if (selector.compareTo('3') >= 0 && value <= 99) {
      return '${manufacturer.substring(0, 3)}${product.substring(3)}3';
    }
  } else if (manufacturer.endsWith('0')) {
    if (value <= 9) {
      return '${manufacturer.substring(0, 4)}${product[4]}4';
    }
  } else if (value >= 5 && value <= 9) {
    return '$manufacturer${product[4]}';
  }
  throw const FormatException(
    'ZPL UPC-E manufacturer and product code cannot be shortened',
  );
}

void _writeBarcode(
  StringBuffer out,
  KoiPositionedBarcodeElement e,
  _LabelArea area,
) {
  final field = _linearBarcode(e);
  final (x, y) = _rotatedOrigin(e.x, e.y, field.width, e.height, e.rotation);
  final vertical = e.rotation == 90 || e.rotation == 270;
  final (width, height) = vertical
      ? (e.height, field.width)
      : (field.width, e.height);
  final trailing = switch (field.type) {
    'EAN13' => KoiLayoutPlanner.barcodeQuietZones(
      KoiBarcodeType.jan13,
      e.narrow,
    ).right,
    'UPCE' => KoiLayoutPlanner.barcodeQuietZones(
      KoiBarcodeType.upcE,
      e.narrow,
    ).right,
    _ => field.quiet,
  };
  // When the bars run toward decreasing coordinates, the trailing quiet
  // zone is on the physical left or top of the ink pattern.
  final (near, far) = switch (e.rotation) {
    180 || 270 => (trailing, field.quiet),
    _ => (field.quiet, trailing),
  };
  if (!_fitsArea(
    area,
    x,
    y,
    width,
    height,
    quietX: vertical ? 0 : near,
    quietY: vertical ? near : 0,
    quietRight: vertical ? 0 : far,
    quietBottom: vertical ? far : 0,
  )) {
    throw const FormatException(
      'ZPL barcode pattern and its quiet zone must fit the label',
    );
  }
  // Repeat the inherited value alongside the module width and ratio so
  // intervening symbols and page boundaries cannot alter the selected height.
  final byHeight = e.inheritZplHeight ? ',${e.height}' : '';
  out.writeln(
    '^FO$x,$y^BY${e.narrow},${field.ratio.toStringAsFixed(1)}$byHeight'
    '${field.command}${_field(field.data)}',
  );
  final caption = field.caption;
  if (caption == null) return;
  final below = e.height + caption.gap;
  final (dx, dy) = switch (e.rotation) {
    90 => (-below, caption.offset),
    180 => (-caption.offset, -below),
    270 => (below, -caption.offset),
    _ => (caption.offset, below),
  };
  final (captionX, captionY) = _rotatedOrigin(
    e.x + dx,
    e.y + dy,
    caption.width,
    caption.height,
    e.rotation,
  );
  if (!_fitsArea(
    area,
    captionX,
    captionY,
    vertical ? caption.height : caption.width,
    vertical ? caption.width : caption.height,
  )) {
    throw const FormatException(
      'ZPL barcode interpretation text does not fit the label',
    );
  }
  // A separate font field gives the caption stable dimensions across printers.
  _writeText(
    out,
    caption.text,
    captionX,
    captionY,
    e.rotation,
    caption.height,
    caption.glyphWidth,
    font: caption.font,
  );
}

(int, int) _rotatedOrigin(int x, int y, int w, int h, int rotation) =>
    switch (rotation) {
      90 => (x - h, y),
      180 => (x - w, y - h),
      270 => (x, y - w),
      _ => (x, y),
    };

KoiZplPdf417Plan _pdf417Sizing(KoiLabelPdf417Element e) {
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
  final symbolModules = 17 * (e.columns + 4) + 1;
  // Each byte can use up to one codeword, plus mode and length codewords.
  // Use a conservative row budget without relying on printer auto-compaction.
  final words = e.data.length + 3 + (1 << (e.errorLevel + 1));
  final rows = math.max(3, (words + e.columns - 1) ~/ e.columns);
  final budget = e.rows == 0 ? rows : e.rows;
  const rowHeight = 3;
  final module = math.min(
    10,
    math.min(e.width ~/ symbolModules, e.height ~/ (budget * rowHeight)),
  );
  final symbolHeight = budget * rowHeight * module;
  // ^B7 limits the module width to 2–10 dots and the matrix to 928 codewords.
  if (module < 2 ||
      rows > budget ||
      budget > 90 ||
      budget * e.columns > 928 ||
      symbolHeight > e.height) {
    throw const FormatException(
      'ZPL PDF417 data, dimensions or matrix exceed the native format limits',
    );
  }
  return (
    columns: e.columns,
    rows: budget,
    errorLevel: e.errorLevel,
    moduleDots: module,
    rowHeightModules: rowHeight,
    quietZoneDots: 2 * module,
    widthDots: symbolModules * module,
    heightDots: symbolHeight,
  );
}

void _writePdf417(
  StringBuffer out,
  KoiLabelPdf417Element e,
  _LabelArea area,
) {
  final size = _pdf417Sizing(e);
  final (x, y) = _rotatedOrigin(
    e.x,
    e.y,
    size.widthDots,
    size.heightDots,
    e.rotation,
  );
  final (w, h) = e.rotation == 90 || e.rotation == 270
      ? (size.heightDots, size.widthDots)
      : (size.widthDots, size.heightDots);
  final quiet = size.quietZoneDots;
  if (!_fitsArea(area, x, y, w, h, quietX: quiet, quietY: quiet)) {
    throw const FormatException(
      'ZPL PDF417 and its quiet zone must fit the label',
    );
  }
  out.writeln(
    '^FO$x,$y^BY${size.moduleDots}^B7${_orientation(e.rotation)},'
    '${size.rowHeightModules},${size.errorLevel},${size.columns},${size.rows},N'
    '${_field(e.data)}',
  );
}
