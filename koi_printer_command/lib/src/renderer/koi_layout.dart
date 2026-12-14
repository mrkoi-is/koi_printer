import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'package:koi_printer_command/src/model/koi_print_element.dart';
import 'package:koi_printer_command/src/model/koi_types.dart';
import 'package:koi_printer_command/src/renderer/koi_codepage.dart';
import 'package:koi_printer_command/src/renderer/koi_zpl_barcode_runs.dart';

import 'package:zxing2/qrcode.dart' as zxing;

part 'koi_esc_pos_code128.dart';

final _escPosCode39 = RegExp(r'^\*?([0-9A-Z $%+./-]+)\*?$');

/// Printer Font A uses 12-dot single-byte cells and 24-dot CJK cells.
abstract interface class KoiLayoutPlanner {
  /// Splits an optional Epson Code 128 start selector from template data.
  /// Unprefixed data retains the original Code B encoding.
  static ({String prefix, String data}) escPosCode128(String text) {
    final hasPrefix =
        text.startsWith('{A') || text.startsWith('{B') || text.startsWith('{C');
    return hasPrefix
        ? (prefix: text.substring(0, 2), data: text.substring(2))
        : (prefix: '', data: text);
  }

  /// Extracts valid ESC/POS Code 39 data between optional guard characters.
  static String? escPosCode39Data(String data) =>
      _escPosCode39.firstMatch(data)?.group(1);

  /// Converts millimeters to head dots without overflowing an integer product.
  static int mediaDots(int millimeters, int dpi) =>
      (millimeters.toDouble() * dpi / 25.4).round();

  /// TSC's dot densities for its nominal printhead resolutions.
  static double tsplDotsPerMillimeter(int dpi) => switch (dpi) {
    200 || 203 => 8,
    300 => 12,
    600 => 24,
    _ => dpi / 25.4,
  };

  /// Blank modules required on each side of a QR Code symbol.
  static const qrQuietZoneModules = 4;

  /// Computes the CPCL symbol bounds including its quiet zone.
  static ({int left, int top, int side}) cpclQrBox(
    KoiPositionedQrCodeElement symbol,
    int modules,
  ) {
    final quiet = qrQuietZoneModules * symbol.cellSize;
    final ink = modules * symbol.cellSize;
    return (
      left: symbol.x - quiet,
      top: symbol.y - quiet - (symbol.rotation == 90 ? ink : 0),
      side: ink + 2 * quiet,
    );
  }

  /// Wraps block text using 12-dot Latin and 24-dot CJK native cell metrics.
  static List<String> blockLines(String text, int widthDots, int xScale) {
    if (widthDots <= 0 || xScale <= 0) {
      throw const FormatException(
        'Block dimensions and scale must be positive',
      );
    }
    final result = <String>[];
    for (final paragraph in text.split('\n')) {
      var current = StringBuffer();
      var width = 0;
      for (final rune in paragraph.runes) {
        final advance = (rune > 255 ? 24 : 12) * xScale;
        if (current.isNotEmpty && width + advance > widthDots) {
          result.add(current.toString());
          current = StringBuffer();
          width = 0;
        }
        current.writeCharCode(rune);
        width += advance;
      }
      result.add(current.toString());
    }
    return result;
  }

  /// Lays out weighted columns using printer cell widths and stable remainders.
  static List<String> columns(
    KoiTextRowElement row,
    int widthDots, {
    KoiCodePage codePage = KoiCodePage.gbk,
  }) {
    if (row.columns.isEmpty || row.columns.any((c) => c.ratio <= 0)) {
      throw const FormatException('Column ratios must be positive');
    }
    final cells = widthDots <= 0 ? 0 : widthDots ~/ 12;
    final total = row.columns.fold<int>(0, (s, c) => s + c.ratio);
    final widths = row.columns.map((c) => cells * c.ratio ~/ total).toList();
    var remaining = cells - widths.fold<int>(0, (s, n) => s + n);
    for (var i = 0; remaining > 0; i = (i + 1) % widths.length) {
      widths[i]++;
      remaining--;
    }
    return [
      for (var i = 0; i < widths.length; i++)
        _pad(row.columns[i], widths[i], codePage),
    ];
  }

  static String _pad(KoiTextColumn col, int width, KoiCodePage codePage) {
    final text = StringBuffer();
    var used = 0;
    final source = codePage == KoiCodePage.gbk
        ? col.text.replaceAll('¥', '￥')
        : col.text;
    for (final (rune, mark) in _textGlyphs(source, codePage)) {
      final size = textCells(rune, codePage);
      if (used + size > width) break;
      text.writeCharCode(rune);
      if (mark != null) text.writeCharCode(mark);
      used += size;
    }
    final padding = width - used;
    final left = switch (col.align) {
      KoiTextAlign.left => 0,
      KoiTextAlign.right => padding,
      KoiTextAlign.center => padding ~/ 2,
    };
    return '${' ' * left}$text${' ' * (padding - left)}';
  }

  /// Repeats one divider glyph within the printable width.
  static String divider(
    KoiDividerElement divider,
    int widthDots, {
    KoiCodePage codePage = KoiCodePage.gbk,
  }) {
    if (widthDots <= 0) return '';
    final rune = divider.char.isEmpty ? 0x2d : divider.char.runes.first;
    final glyphDots = 12 * textCells(rune, codePage);
    return String.fromCharCode(rune) * (widthDots ~/ glyphDots);
  }

  /// Native GBK extended characters use two-byte glyph cells.
  static int textCells(int rune, KoiCodePage codePage) =>
      codePage == KoiCodePage.gbk && rune > 127 ? 2 : 1;

  /// Returns the encoded cell count, accounting for combined Thai42 glyphs.
  static int textCellCount(String text, KoiCodePage codePage) =>
      _textGlyphs(text, codePage).fold(0, (count, glyph) {
        return count + textCells(glyph.$1, codePage);
      });

  static Iterable<(int, int?)> _textGlyphs(
    String text,
    KoiCodePage codePage,
  ) sync* {
    if (codePage != KoiCodePage.thai42) {
      for (final rune in text.runes) {
        yield (rune, null);
      }
      return;
    }
    final runes = text.runes.toList();
    for (var i = 0; i < runes.length; i++) {
      final rune = runes[i];
      if (i + 1 < runes.length &&
          koiThai42PairByte(rune, runes[i + 1]) != null) {
        yield (rune, runes[++i]);
      } else {
        yield (rune, null);
      }
    }
  }

  /// Returns the QR matrix width for the selected data and correction level.
  static int qrModules(
    String data, {
    KoiQrCorrection correction = KoiQrCorrection.medium,
  }) {
    return _qrCode(data, correction).matrix!.width;
  }

  static zxing.QRCode _qrCode(String data, KoiQrCorrection correction) =>
      zxing.Encoder.encode(
        data,
        _qrLevel(correction),
        hints: zxing.EncodeHints()
          ..put(zxing.EncodeHintType.characterSet, zxing.CharacterSetECI.UTF8),
      );

  /// Produces the exact UTF-8 QR raster used by printing and image preview.
  static ({Uint8List bytes, int widthDots}) qrImage(
    String data, {
    KoiQrCorrection correction = KoiQrCorrection.medium,
    int moduleDots = 6,
  }) => _qrBitmap(_qrCode(data, correction), moduleDots);

  /// Previews the same automatic byte, numeric or alphanumeric plan as a
  /// native QR field without inserting an ECI designator.
  static ({Uint8List bytes, int widthDots}) qrPayloadImage(
    List<int> payload, {
    required KoiQrCorrection correction,
    required int moduleDots,
  }) => _qrBitmap(_qrPayloadCode(payload, correction), moduleDots);

  static ({Uint8List bytes, int widthDots}) _qrBitmap(
    zxing.QRCode code,
    int moduleDots,
  ) {
    final matrix = code.matrix!;
    final quietZone = qrQuietZoneModules * moduleDots;
    final width = matrix.width * moduleDots + quietZone * 2;
    final image = img.Image(width: width, height: width);
    img.fill(image, color: img.ColorRgb8(255, 255, 255));
    for (var y = 0; y < matrix.height; y++) {
      for (var x = 0; x < matrix.width; x++) {
        if (matrix.get(x, y) == 1) {
          for (var dy = 0; dy < moduleDots; dy++) {
            for (var dx = 0; dx < moduleDots; dx++) {
              image.setPixelRgb(
                quietZone + x * moduleDots + dx,
                quietZone + y * moduleDots + dy,
                0,
                0,
                0,
              );
            }
          }
        }
      }
    }
    return (bytes: Uint8List.fromList(img.encodePng(image)), widthDots: width);
  }

  /// Plans native QR bytes without transcoding them or introducing ECI data.
  static int qrPayloadModules(
    List<int> payload, {
    KoiQrCorrection correction = KoiQrCorrection.medium,
  }) => _qrPayloadCode(payload, correction).matrix!.width;

  static zxing.QRCode _qrPayloadCode(
    List<int> payload,
    KoiQrCorrection correction,
  ) => zxing.Encoder.encode(latin1.decode(payload), _qrLevel(correction));

  /// Estimates the requested ESC/POS bar pattern in print dots.
  ///
  /// Code 128 includes set changes, SHIFT, FNC, checksum and stop.
  /// Without [wideBarDots], binary symbologies use a 2:1 lower bound. Actual
  /// wide bar sizes depend on the printer's GS w table.
  static int barcodePatternDots(
    KoiBarcodeElement element, {
    int? narrowBarDots,
    int? wideBarDots,
  }) {
    final text = element.type == KoiBarcodeType.code39
        ? escPosCode39Data(element.data) ?? element.data
        : element.data;
    final narrow = narrowBarDots ?? element.width;
    final wide = wideBarDots ?? 2 * narrow;
    if (narrowBarDots != null && wideBarDots != null) {
      final runs = koiBinaryBarcodeRuns(
        element.type,
        text,
        narrow: narrow,
        wide: wide,
      );
      if (runs.isNotEmpty) return runs.fold(0, (sum, run) => sum + run);
    }
    return switch (element.type) {
      KoiBarcodeType.upcA || KoiBarcodeType.jan13 => 95 * narrow,
      KoiBarcodeType.upcE => 51 * narrow,
      KoiBarcodeType.jan8 => 67 * narrow,
      KoiBarcodeType.code128 =>
        (KoiEscPosCode128.tryParse(text)?.modules ?? 0) * narrow,
      // Each character has three wide and six narrow elements. Include
      // start/stop and the inter-character gaps.
      KoiBarcodeType.code39 =>
        (text.length + 2) * (3 * wide + 6 * narrow) +
            (text.length + 1) * narrow,
      KoiBarcodeType.code93 =>
        ((_code93SymbolCount(text) + 4) * 9 + 1) * narrow,
      // Each digit has two wide and three narrow elements. The start and stop
      // patterns together add six narrow elements and one wide element.
      KoiBarcodeType.itf =>
        (text.length * 3 + 6) * narrow + (text.length * 2 + 1) * wide,
      KoiBarcodeType.codabar => _codabarPatternDots(text, narrow, wide),
    };
  }

  static int _codabarPatternDots(String text, int narrow, int wide) {
    const threeWide = ':/.+ABCDabcd';
    final wideElements = text.codeUnits.fold(
      0,
      (count, c) =>
          count + (threeWide.contains(String.fromCharCode(c)) ? 3 : 2),
    );
    // Seven elements per character and a narrow gap between each pair.
    return wideElements * wide + (8 * text.length - 1 - wideElements) * narrow;
  }

  static int _code93SymbolCount(String text) {
    const direct = r'0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ-. $/+%';
    return text.codeUnits.fold(
      0,
      (count, c) => count + (direct.contains(String.fromCharCode(c)) ? 1 : 2),
    );
  }

  /// Symmetric horizontal inset for a native barcode, based on the larger
  /// quiet-zone requirement for its two ends.
  static int barcodeQuietZoneDots(
    KoiBarcodeElement element, {
    int? narrowBarDots,
  }) => barcodeQuietZones(element.type, narrowBarDots ?? element.width).left;

  /// Quiet zones at the start and end of an unrotated native barcode.
  static ({int left, int right}) barcodeQuietZones(
    KoiBarcodeType type,
    int moduleDots,
  ) {
    final (left, right) = switch (type) {
      KoiBarcodeType.jan13 => (11, 7),
      KoiBarcodeType.upcE => (9, 7),
      KoiBarcodeType.upcA => (9, 9),
      KoiBarcodeType.jan8 => (7, 7),
      _ => (10, 10),
    };
    return (left: left * moduleDots, right: right * moduleDots);
  }

  static zxing.ErrorCorrectionLevel _qrLevel(KoiQrCorrection correction) =>
      switch (correction) {
        KoiQrCorrection.low => zxing.ErrorCorrectionLevel.l,
        KoiQrCorrection.medium => zxing.ErrorCorrectionLevel.m,
        KoiQrCorrection.quartile => zxing.ErrorCorrectionLevel.q,
        KoiQrCorrection.high => zxing.ErrorCorrectionLevel.h,
      };
}
