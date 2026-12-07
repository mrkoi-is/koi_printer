import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'package:koi_printer_command/src/model/koi_print_element.dart';
import 'package:koi_printer_command/src/model/koi_types.dart';

import 'package:zxing2/qrcode.dart' as zxing;

/// Printer Font A uses 12-dot single-byte cells and 24-dot CJK cells.
class KoiLayoutPlanner {
  const KoiLayoutPlanner._();

  /// Blank modules required on each side of a QR Code symbol.
  static const qrQuietZoneModules = 4;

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
    final cells = widthDots ~/ 12;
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
    for (final rune in col.text.replaceAll('¥', '￥').runes) {
      final size = textCells(rune, codePage);
      if (used + size > width) break;
      text.writeCharCode(rune);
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

  /// Native GBK extended characters use two-byte glyph cells.
  static int textCells(int rune, KoiCodePage codePage) =>
      codePage == KoiCodePage.gbk && rune > 127 ? 2 : 1;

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
  }) {
    final matrix = _qrCode(data, correction).matrix!;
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
  }) => zxing.Encoder.encode(
    latin1.decode(payload),
    _qrLevel(correction),
  ).matrix!.width;

  /// A lower bound for the requested ESC/POS bar pattern, in print dots.
  ///
  /// Code 128 uses Code Set B without shifts, matching the ESC/POS renderer.
  /// Binary symbologies assume the narrowest supported 2:1 ratio. Some
  /// firmware uses wider GS w units or a larger wide-to-narrow ratio.
  static int barcodePatternDots(KoiBarcodeElement element) {
    final text = element.data;
    final modules = switch (element.type) {
      KoiBarcodeType.upcA || KoiBarcodeType.jan13 => 95,
      KoiBarcodeType.upcE => 51,
      KoiBarcodeType.jan8 => 67,
      KoiBarcodeType.code128 =>
        (text.length - (text.startsWith('{B') ? 2 : 0) + 2) * 11 + 13,
      // Each character has three wide and six narrow elements. Include
      // start/stop and the inter-character gaps.
      KoiBarcodeType.code39 => (text.length + 2) * 12 + text.length + 1,
      KoiBarcodeType.code93 => (_code93SymbolCount(text) + 4) * 9 + 1,
      // Each digit has two wide and three narrow elements, plus start/stop.
      KoiBarcodeType.itf => text.length * 7 + 8,
      KoiBarcodeType.codabar => text.length * 10 - 1,
    };
    return modules * element.width;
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
  static int barcodeQuietZoneDots(KoiBarcodeElement element) {
    final modules = switch (element.type) {
      KoiBarcodeType.upcA || KoiBarcodeType.upcE => 9,
      KoiBarcodeType.jan13 => 11,
      KoiBarcodeType.jan8 => 7,
      _ => 10,
    };
    return modules * element.width;
  }

  static zxing.ErrorCorrectionLevel _qrLevel(KoiQrCorrection correction) =>
      switch (correction) {
        KoiQrCorrection.low => zxing.ErrorCorrectionLevel.l,
        KoiQrCorrection.medium => zxing.ErrorCorrectionLevel.m,
        KoiQrCorrection.quartile => zxing.ErrorCorrectionLevel.q,
        KoiQrCorrection.high => zxing.ErrorCorrectionLevel.h,
      };
}
