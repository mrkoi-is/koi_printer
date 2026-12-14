import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show FlutterError;
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:koi_printer_command/koi_printer_command.dart';

/// Shared font family for the editor, print receiver, and SDK.
const koiPrintingFontFamily = 'packages/koi_printer/SarasaMono';

const _fontAsset = 'assets/fonts/sarasa-mono-sc-regular.ttf';
const _positionedGlyphScale = 0.6;
final Future<_PrintingFont> _printingFont = _PrintingFont.load();

/// A label field that could not be rendered using the host font.
class KoiZplPreparationException implements Exception {
  /// Builds a preparation error with its field location.
  const KoiZplPreparationException(this.diagnostic);

  /// Error shared by preview and the print queue.
  final KoiDiagnostic diagnostic;

  @override
  String toString() => diagnostic.toString();
}

/// Rasterizes text in an expanded ZPL label using the bundled host font.
///
/// Pass the result to the command renderer or label preview. Fields and label
/// boundaries retain their original ordering.
Future<KoiLabelDocument> koiPrepareZplLabel(KoiLabelDocument document) =>
    koiPrepareLabel(document, protocol: KoiCommandProtocol.zpl);

/// Whether a field needs the Flutter host text path for the selected protocol.
bool koiLabelNeedsHostText(
  KoiLabelElement element, {
  required KoiCommandProtocol protocol,
  bool rasterizeChinese = false,
}) {
  // Neither device expressions nor unsupported TSPL options can become
  // portable bitmaps. Keep the original element for protocol validation.
  if (element is KoiPositionedTextElement) {
    if (element.tsplDeviceExpression) return false;
    final alignment = element.tsplAlignment;
    if (alignment != null &&
        (protocol != KoiCommandProtocol.tspl ||
            alignment < 0 ||
            alignment > 3)) {
      return false;
    }
  }
  final field = switch (element) {
    KoiPositionedTextElement() => (element.text, element.font),
    KoiLabelBlockTextElement() => (element.text, element.font),
    _ => null,
  };
  if (field == null) return false;
  final (text, font) = field;
  if (protocol == KoiCommandProtocol.zpl) return true;
  if (protocol == KoiCommandProtocol.tspl &&
      element is KoiLabelBlockTextElement &&
      element.align == 3) {
    return true;
  }
  return (protocol == KoiCommandProtocol.tspl ||
          protocol == KoiCommandProtocol.cpcl) &&
      rasterizeChinese &&
      _hasHostFont(font) &&
      text.runes.any(_isChineseScript);
}

bool _hasHostFont(String font) => switch (font.toUpperCase()) {
  'TSS24.BF2' || 'SARASAMONO' => true,
  final name => name == koiPrintingFontFamily.toUpperCase(),
};

bool _isChineseScript(int rune) =>
    (rune >= 0x3000 && rune <= 0x303f) ||
    (rune >= 0x3400 && rune <= 0x9fff) ||
    (rune >= 0xf900 && rune <= 0xfaff) ||
    (rune >= 0x20000 && rune <= 0x323af);

/// Converts native label rotation to the host's clockwise convention.
int koiLabelClockwiseRotation(KoiCommandProtocol protocol, int rotation) =>
    protocol == KoiCommandProtocol.cpcl ? -rotation % 360 : rotation;

/// Prepares the text fields that use the host font in an expanded label.
///
/// For two-sided TSPL text, the bundled font replaces device-resident glyphs.
/// Numbered TSC fonts preserve their native line heights during substitution.
///
/// The returned document is an intermediate format for preview and printing.
/// Persist the original document to keep text and alignment editable.
Future<KoiLabelDocument> koiPrepareLabel(
  KoiLabelDocument document, {
  required KoiCommandProtocol protocol,
  bool rasterizeChinese = false,
  int? dotsPerLine,
}) async {
  final elements = <KoiLabelElement>[];
  var setup = const KoiLabelSetupElement(widthMm: 80, heightMm: 50);
  for (final (index, element) in document.elements.indexed) {
    if (element is KoiLabelSetupElement) setup = element;
    if (koiLabelNeedsHostText(
      element,
      protocol: protocol,
      rasterizeChinese: rasterizeChinese,
    )) {
      final field = _TextField.from(element, index, protocol);
      elements.add(await field.rasterize(setup, protocol, dotsPerLine));
    } else {
      elements.add(element);
    }
  }
  return document.copyWith(elements: List.unmodifiable(elements));
}

class _TextField {
  const _TextField({
    required this.index,
    required this.x,
    required this.y,
    required this.rotation,
    required this.xScale,
    required this.yScale,
    required this.text,
    required this.font,
    this.fontSize = 24,
    this.tsplAlignment,
    this.bold = false,
    this.width,
    this.height,
    this.space = 0,
    this.align = 0,
    this.fit = 0,
  });

  factory _TextField.from(
    KoiLabelElement element,
    int index,
    KoiCommandProtocol protocol,
  ) => switch (element) {
    KoiPositionedTextElement() => _TextField(
      index: index,
      x: element.x,
      y: element.y,
      rotation: element.rotation,
      xScale: element.xScale,
      yScale: element.yScale,
      text: element.text,
      font: element.font,
      fontSize: element.fontSize,
      tsplAlignment: element.tsplAlignment,
      bold: element.bold,
    ),
    final KoiLabelBlockTextElement block => _TextField(
      index: index,
      x: block.x,
      y: block.y,
      rotation: block.rotation,
      xScale: block.xScale,
      yScale: block.yScale,
      text: block.text,
      font: block.font,
      fontSize: protocol == KoiCommandProtocol.tspl && block.align == 3
          ? koiTsplFontMetrics(block.font)?.height ?? 24
          : 24,
      width: block.width,
      height: block.height,
      space: block.space,
      align: block.align,
      fit: block.fit,
    ),
    _ => throw ArgumentError.value(element, 'element'),
  };

  final int index;
  final int x;
  final int y;
  final int rotation;
  final int xScale;
  final int yScale;
  final String text;
  final String font;
  final int fontSize;
  final int? tsplAlignment;
  final bool bold;
  final int? width;
  final int? height;
  final int space;
  final int align;
  final int fit;

  Never _fail(String code, String property, String message) =>
      throw KoiZplPreparationException(
        KoiDiagnostic(
          code,
          message,
          path: 'elements[$index]',
          property: property,
        ),
      );

  Future<KoiLabelImageElement> rasterize(
    KoiLabelSetupElement setup,
    KoiCommandProtocol protocol,
    int? dotsPerLine,
  ) async {
    if (x < 0 || y < 0) _fail('invalidPosition', 'x/y', 'Negative text origin');
    if (rotation != 0 && rotation != 90 && rotation != 180 && rotation != 270) {
      _fail('unsupported', 'rotation', 'Expected a right-angle rotation');
    }
    if (xScale < 1 || xScale > 10 || yScale < 1 || yScale > 10) {
      _fail('invalidSize', 'xScale/yScale', 'Text scale must be 1 through 10');
    }
    if (fontSize < 1 || fontSize > 999) {
      _fail('invalidSize', 'fontSize', 'Invalid text size in dots');
    }
    final tsplJustify = protocol == KoiCommandProtocol.tspl && align == 3;
    if (!_hasHostFont(font) && !tsplJustify) {
      _fail('unsupported', 'font', 'No host font mapping for $font');
    }
    if (width != null && (width! < 1 || height! < 1 || space < 0)) {
      _fail('invalidSize', 'width/height/space', 'Invalid text box metrics');
    }
    if (align < 0 || align > 3 || fit < 0 || fit > 1) {
      _fail('unsupported', 'align/fit', 'Unknown text box alignment or fit');
    }

    final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final printingFont = await _printingFont;
    for (final rune in normalized.runes) {
      if (rune != 0x0A && !printingFont.contains(rune)) {
        final code = rune.toRadixString(16).toUpperCase();
        _fail('missingGlyph', 'text', 'The host font lacks U+$code');
      }
    }

    final (painter, cellHeight) = _layout(normalized);
    try {
      final boxWidth = width ?? math.max(1, (painter.width * xScale).ceil());
      final rasterWidth = boxWidth + (bold ? 1 : 0);
      final advance = cellHeight + space;
      final textHeight = _textHeight(painter, cellHeight);
      final boxHeight = height ?? textHeight;
      final visibleLines = (boxHeight + space) ~/ advance;
      if (visibleLines == 0) {
        _fail('invalidSize', 'height', 'The text block cannot fit one line');
      }
      final rasterHeight = math.min(textHeight, visibleLines * advance - space);
      return await _paint(
        setup,
        protocol,
        dotsPerLine,
        painter,
        rasterWidth,
        rasterHeight,
        (textHeight + space) / math.max(1, painter.height),
      );
    } finally {
      painter.dispose();
    }
  }

  static int _lineCount(TextPainter painter) =>
      math.max(1, painter.computeLineMetrics().length);

  int _textHeight(TextPainter painter, int cellHeight) =>
      _lineCount(painter) * (cellHeight + space) - space;

  (TextPainter, int) _layout(String value) {
    TextPainter layout(double size) {
      final painter = TextPainter(
        text: TextSpan(
          text: value,
          style: TextStyle(
            color: const ui.Color(0xFF000000),
            fontFamily: koiPrintingFontFamily,
            fontSize: size,
            height: 1,
          ),
        ),
        textDirection: ui.TextDirection.ltr,
        strutStyle: StrutStyle(
          fontFamily: koiPrintingFontFamily,
          fontSize: size,
          height: 1,
          leading: space == 0 ? null : space / (size * yScale),
          forceStrutHeight: true,
        ),
        textAlign: switch (align) {
          1 => ui.TextAlign.center,
          2 => ui.TextAlign.right,
          3 => ui.TextAlign.justify,
          _ => ui.TextAlign.left,
        },
      );
      final logicalWidth = width == null ? null : width! / xScale;
      painter.layout(
        minWidth: logicalWidth ?? 0,
        maxWidth: logicalWidth ?? double.infinity,
      );
      return painter;
    }

    // The positioned templates were authored with compact preview glyphs.
    // Bounded paragraphs retain full-size line cells for wrapping.
    final initialSize = width == null
        ? math.max(1, (fontSize * _positionedGlyphScale).round())
        : fontSize;
    var painter = layout(initialSize.toDouble());
    if (fit == 0 ||
        height == null ||
        _textHeight(painter, initialSize * yScale) <= height!) {
      return (painter, initialSize * yScale);
    }
    // Keep the largest integral point size that fits the label block.
    painter.dispose();
    var low = 1;
    var high = initialSize;
    while (low < high) {
      final size = (low + high + 1) ~/ 2;
      painter = layout(size.toDouble());
      final fits = _textHeight(painter, size * yScale) <= height!;
      painter.dispose();
      if (fits) {
        low = size;
      } else {
        high = size - 1;
      }
    }
    return (layout(low.toDouble()), low * yScale);
  }

  Future<KoiLabelImageElement> _paint(
    KoiLabelSetupElement setup,
    KoiCommandProtocol protocol,
    int? dotsPerLine,
    TextPainter painter,
    int width,
    int height,
    double scaleY,
  ) async {
    final zpl = protocol == KoiCommandProtocol.zpl;
    final dotsPerMm = switch (protocol) {
      KoiCommandProtocol.zpl => koiZplDotsPerMillimeter(setup.dpi),
      KoiCommandProtocol.tspl => KoiLayoutPlanner.tsplDotsPerMillimeter(
        setup.dpi,
      ),
      _ => setup.dpi / 25.4,
    };
    final labelWidth = (setup.widthMm * dotsPerMm).round();
    final pageWidth =
        math.min(labelWidth, dotsPerLine ?? labelWidth) - setup.referenceX;
    final page = ui.Rect.fromLTWH(
      0,
      0,
      pageWidth.toDouble(),
      ((setup.heightMm * dotsPerMm).round() - setup.referenceY).toDouble(),
    );
    final clockwise = koiLabelClockwiseRotation(protocol, rotation);
    final shift = switch (tsplAlignment) {
      2 => width ~/ 2,
      3 => width,
      _ => 0,
    };
    final originX =
        x +
        switch (clockwise) {
          0 => -shift,
          180 => shift,
          _ => 0,
        };
    final originY =
        y +
        switch (clockwise) {
          90 => -shift,
          270 => shift,
          _ => 0,
        };
    final (left, top, rotatedWidth, rotatedHeight) = switch (clockwise) {
      90 => (originX - height, originY, height, width),
      180 => (originX - width, originY - height, width, height),
      270 => (originX, originY - width, height, width),
      _ => (originX, originY, width, height),
    };
    var printArea = ui.Rect.fromLTWH(
      left.toDouble(),
      top.toDouble(),
      rotatedWidth.toDouble(),
      rotatedHeight.toDouble(),
    ).intersect(page);
    if (printArea.isEmpty) {
      _fail('invalidPosition', 'x/y', 'Text is outside the printable label');
    }
    if (!zpl) {
      final paddedWidth = ((printArea.width.toInt() + 7) ~/ 8) * 8;
      if (paddedWidth > pageWidth) {
        _fail('imageSize', 'width', 'Text bitmap row exceeds label capacity');
      }
      // Move any extra white padding to the left at the right edge. The
      // canvas translation keeps the actual glyphs at their original origin.
      if (printArea.left + paddedWidth > page.right) {
        printArea = ui.Rect.fromLTRB(
          page.right - paddedWidth,
          printArea.top,
          printArea.right,
          printArea.bottom,
        );
      }
    }
    final imageWidth = printArea.width.toInt();
    final imageHeight = printArea.height.toInt();
    if (imageWidth > 32000 ||
        imageHeight > 32000 ||
        imageWidth * imageHeight > 8000000) {
      _fail('imageSize', 'width/height', 'Text bitmap exceeds label capacity');
    }
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder)
      ..translate(originX - printArea.left, originY - printArea.top)
      ..rotate(clockwise * math.pi / 180)
      ..scale(xScale.toDouble(), scaleY);
    // Leading is shared by adjacent lines. Remove half at the block origin
    // so spacing never adds a margin above the first printed row.
    final origin = ui.Offset(0, -space / (2 * scaleY));
    painter.paint(canvas, origin);
    if (bold) painter.paint(canvas, origin.translate(1 / xScale, 0));
    final picture = recorder.endRecording();
    try {
      final image = await picture.toImage(imageWidth, imageHeight);
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) {
          _fail('invalidImage', 'text', 'Could not encode the text bitmap');
        }
        final x = printArea.left.toInt();
        final y = printArea.top.toInt();
        final imageBytes = Uint8List.sublistView(data);
        return zpl
            ? KoiLabelImageElement(x: x, y: y, imageBytes: imageBytes)
            : KoiPreparedLabelTextImageElement(
                x: x,
                y: y,
                imageBytes: imageBytes,
              );
      } finally {
        image.dispose();
      }
    } finally {
      picture.dispose();
    }
  }
}

class _PrintingFont {
  const _PrintingFont(this._ranges);

  final List<(int start, int end)> _ranges;

  static Future<_PrintingFont> load() async {
    final ByteData data;
    try {
      data = await rootBundle.load('packages/koi_printer/$_fontAsset');
      // AssetBundle reports a missing key as a FlutterError.
      // ignore: avoid_catching_errors
    } on FlutterError {
      // Flutter uses an unprefixed key when the SDK itself is the root package.
      return _register(await rootBundle.load(_fontAsset));
    }
    return _register(data);
  }

  static Future<_PrintingFont> _register(ByteData data) async {
    final ranges = _readUnicodeCmap(data);
    final loader = FontLoader(koiPrintingFontFamily)
      ..addFont(Future.value(data));
    await loader.load();
    return _PrintingFont(ranges);
  }

  // The bundled font contains a complete OpenType Unicode format 12 cmap.
  // Read its groups to detect missing glyphs instead of sending fallback boxes.
  static List<(int, int)> _readUnicodeCmap(ByteData data) {
    for (var table = 12; table < 12 + data.getUint16(4) * 16; table += 16) {
      if (data.getUint32(table) != 0x636D6170) continue; // cmap
      final cmap = data.getUint32(table + 8);
      final records = data.getUint16(cmap + 2);
      for (var i = 0; i < records; i++) {
        final record = cmap + 4 + i * 8;
        final subtable = cmap + data.getUint32(record + 4);
        if (data.getUint16(subtable) != 12) continue;
        final length = data.getUint32(subtable + 12);
        return List.generate(length, (i) {
          final group = subtable + 16 + i * 12;
          final startsWithMissingGlyph = data.getUint32(group + 8) == 0;
          final first = data.getUint32(group);
          return (
            startsWithMissingGlyph ? first + 1 : first,
            data.getUint32(group + 4),
          );
        });
      }
    }
    throw const FormatException('Bundled printing font has no Unicode cmap');
  }

  bool contains(int rune) {
    var low = 0;
    var high = _ranges.length - 1;
    while (low <= high) {
      final middle = (low + high) ~/ 2;
      final (first, last) = _ranges[middle];
      if (rune < first) {
        high = middle - 1;
      } else if (rune > last) {
        low = middle + 1;
      } else {
        return true;
      }
    }
    return false;
  }
}
