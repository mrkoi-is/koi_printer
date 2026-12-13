import 'dart:convert';
import 'dart:math' as math;

import 'package:koi_printer_command/src/model/koi_print_document.dart';
import 'package:koi_printer_command/src/model/koi_print_element.dart';
import 'package:koi_printer_command/src/model/koi_types.dart';
import 'package:koi_printer_command/src/renderer/koi_layout.dart';
import 'package:koi_printer_command/src/renderer/koi_render_result.dart';

/// Checks native symbols against the media and their encoded payloads.
List<KoiDiagnostic> koiValidateCpclBarcodes(
  KoiLabelDocument document,
  Encoding encoding,
  int? widthLimit,
) {
  final setup = document.elements.firstOrNull;
  if (setup is! KoiLabelSetupElement) return const [];
  final mediaWidth = KoiLayoutPlanner.mediaDots(setup.widthMm, setup.dpi);
  final width = math.min(mediaWidth, widthLimit ?? mediaWidth);
  final height = KoiLayoutPlanner.mediaDots(setup.heightMm, setup.dpi);
  final diagnostics = <KoiDiagnostic>[];
  for (final (index, element) in document.elements.indexed) {
    final path = 'elements[$index]';
    switch (element) {
      case KoiPositionedQrCodeElement():
        final correction = switch (element.eccLevel) {
          'L' => KoiQrCorrection.low,
          'M' => KoiQrCorrection.medium,
          'Q' => KoiQrCorrection.quartile,
          'H' => KoiQrCorrection.high,
          _ => null,
        };
        if (correction == null ||
            element.data.isEmpty ||
            element.cellSize < 1 ||
            element.cellSize > 65535 ||
            ![0, 90].contains(element.rotation)) {
          continue; // The common preflight reports invalid parameters.
        }
        final int modules;
        try {
          modules = KoiLayoutPlanner.qrPayloadModules(
            encoding.encode(element.data),
            correction: correction,
          );
        } on Object {
          diagnostics.add(
            KoiDiagnostic(
              'qrCapacity',
              'Data does not fit CPCL Model 2 QR at this correction level',
              path: path,
              property: 'data',
            ),
          );
          continue;
        }
        final box = KoiLayoutPlanner.cpclQrBox(element, modules);
        if (box.left < 0 ||
            box.top < 0 ||
            box.left + box.side > width ||
            box.top + box.side > height) {
          diagnostics.add(
            KoiDiagnostic(
              'qrBounds',
              'CPCL QR symbol and its quiet zone must fit the label',
              path: path,
              property: 'x/y',
            ),
          );
        }
      case KoiLabelPdf417Element():
        if (element.columns < 1 ||
            element.columns > 30 ||
            element.rows < 0 ||
            element.rows > 90 ||
            element.errorLevel < 0 ||
            element.errorLevel > 8 ||
            element.data.isEmpty) {
          continue;
        }
        final ({int width, int height, bool? forceBinary}) options;
        try {
          options = koiCpclPdf417Options(element);
        } on FormatException catch (error) {
          diagnostics.add(
            KoiDiagnostic(
              'invalidParameter',
              error.message,
              path: path,
              property: 'option',
            ),
          );
          continue;
        }
        final List<int> payload;
        try {
          payload = encoding.encode(element.data);
        } on Object {
          diagnostics.add(
            KoiDiagnostic(
              'invalidBarcode',
              'PDF417 data cannot be encoded with the selected CPCL encoding',
              path: path,
              property: 'data',
            ),
          );
          continue;
        }
        if (payload.contains(0) ||
            '\r\n${latin1.decode(payload)}\r\n'.contains('\r\nENDPDF\r\n')) {
          diagnostics.add(
            KoiDiagnostic(
              'invalidText',
              'CPCL PDF417 data contains NUL or the ENDPDF terminator',
              path: path,
              property: 'data',
            ),
          );
          continue;
        }
        if (!koiCpclPdf417Fits(
          payload,
          columns: element.columns,
          rows: element.rows,
          errorLevel: element.errorLevel,
          forceBinary: options.forceBinary ?? false,
        )) {
          diagnostics.add(
            KoiDiagnostic(
              'pdf417Capacity',
              'CPCL PDF417 data and correction do not fit the matrix',
              path: path,
              property: element.rows == 0 ? 'data' : 'rows',
            ),
          );
        }
      default:
        break;
    }
  }
  return diagnostics;
}

final _cpclPdf417Option = RegExp(r'^(XD|YD|B) *([0-9]{1,5})$');

/// Returns the PDF417 module sizes and selected compression for a CPCL label.
({int width, int height, bool? forceBinary}) koiCpclPdf417Options(
  KoiLabelPdf417Element element,
) {
  final settings = <String, int>{};
  if (element.option.trim().isNotEmpty) {
    for (final token in element.option.split(',')) {
      final match = _cpclPdf417Option.firstMatch(token.trim());
      if (match == null) {
        throw const FormatException(
          'CPCL PDF417 options are XD, YD, B0 and B1',
        );
      }
      final key = match[1]!;
      final value = int.parse(match[2]!);
      if (settings.containsKey(key) || value > (key == 'B' ? 1 : 65535)) {
        throw const FormatException(
          'Duplicate or out-of-range CPCL PDF417 option',
        );
      }
      settings[key] = value;
    }
  }
  return (
    width: settings['XD'] ?? 2,
    height: settings['YD'] ?? 6,
    forceBinary: switch (settings['B']) {
      0 => false,
      1 => true,
      _ => null,
    },
  );
}

/// Checks payload and error correction capacity for a CPCL PDF417 symbol.
bool koiCpclPdf417Fits(
  List<int> payload, {
  required int columns,
  required int rows,
  required int errorLevel,
  bool forceBinary = false,
}) {
  if (columns < 1 ||
      columns > 30 ||
      rows < 0 ||
      rows > 90 ||
      (rows != 0 && rows < 3) ||
      errorLevel < 0 ||
      errorLevel > 8 ||
      payload.isEmpty) {
    return false;
  }
  final maximum = rows == 0
      ? math.min(90, 928 ~/ columns) * columns
      : rows * columns;
  if (maximum > 928) return false;
  return koiPdf417RequiredCodewords(
        payload,
        errorLevel,
        forceBinary: forceBinary,
      ) <=
      maximum;
}

/// Codewords needed by a supported compaction mode, including framing and ECC.
int koiPdf417RequiredCodewords(
  List<int> payload,
  int errorLevel, {
  required bool forceBinary,
}) =>
    1 +
    (1 << (errorLevel + 1)) +
    (forceBinary
        ? _pdf417BinaryWords(payload.length)
        : _pdf417PayloadWords(payload));

int _pdf417BinaryWords(int length) => 1 + length ~/ 6 * 5 + length % 6;

final _pdf417AllDigits = RegExp(r'^[0-9]+$');
final _pdf417NumericRuns = RegExp('[0-9]{13,}');
final _pdf417AllText = RegExp(r'^[\t\n\r\x20-\x7e]+$');
final _pdf417TextRuns = RegExp(r'[\t\n\r\x20-\x7e]{5,}');

// Count a valid sequence of mode latches and compacted runs. The firmware
// chooses the actual compaction, so also retain the smaller whole-mode result.
int _pdf417PayloadWords(List<int> bytes) {
  if (bytes.length > 2710) return 929; // Even numeric compaction cannot fit.
  final data = latin1.decode(bytes);
  var words = _pdf417TextAndBinaryWords(data, startsInText: true);
  if (_pdf417AllDigits.firstMatch(data)?.end == data.length) {
    return math.min(words, _pdf417NumericWords(data));
  }

  var position = 0;
  var mixedWords = 0;
  for (final run in _pdf417NumericRuns.allMatches(data)) {
    mixedWords += _pdf417TextAndBinaryWords(
      data.substring(position, run.start),
      startsInText: position == 0,
    );
    mixedWords += _pdf417NumericWords(run[0]!);
    position = run.end;
  }
  if (position != 0) {
    mixedWords += _pdf417TextAndBinaryWords(
      data.substring(position),
      startsInText: false,
    );
    words = math.min(words, mixedWords);
  }
  return words;
}

int _pdf417NumericWords(String digits) {
  final radix = BigInt.from(900);
  var words = 1; // Numeric latch.
  for (var first = 0; first < digits.length; first += 44) {
    final last = math.min(first + 44, digits.length);
    var group = BigInt.parse('1${digits.substring(first, last)}');
    while (group > BigInt.zero) {
      words++;
      group ~/= radix;
    }
  }
  return words;
}

int _pdf417TextAndBinaryWords(String data, {required bool startsInText}) {
  if (data.isEmpty) return 0;
  final binary = _pdf417BinaryWords(data.length);
  if (_pdf417AllText.firstMatch(data)?.end == data.length) {
    return math.min(binary, _pdf417TextWords(data) + (startsInText ? 0 : 1));
  }

  var position = 0;
  var words = 0;
  for (final run in _pdf417TextRuns.allMatches(data)) {
    if (run.start > position) words += _pdf417BinaryWords(run.start - position);
    if (run.start != 0 || !startsInText) words++; // Text latch into Alpha.
    words += _pdf417TextWords(run[0]!);
    position = run.end;
  }
  if (position < data.length) {
    words += _pdf417BinaryWords(data.length - position);
  }
  return math.min(binary, words);
}

int _pdf417TextWords(String text) {
  const mixed = '0123456789&\r\t,:#-.\$/+%*=^';
  const punctuation = ';<>@[\\]_`~!\r\t,:\n-.\$/"|*()?{}';
  // Digit costs to latch from Alpha, Lower, Mixed and Punctuation.
  const latch = [
    [0, 1, 1, 2],
    [2, 0, 1, 2],
    [1, 1, 0, 1],
    [1, 2, 2, 0],
  ];
  const unreachable = 10000;
  var costs = [0, unreachable, unreachable, unreachable];
  for (final byte in text.codeUnits) {
    final character = String.fromCharCode(byte);
    final inMode = [
      byte == 32 || (byte >= 65 && byte <= 90),
      byte == 32 || (byte >= 97 && byte <= 122),
      byte == 32 || mixed.contains(character),
      punctuation.contains(character),
    ];
    final next = List.filled(4, unreachable);
    for (var from = 0; from < 4; from++) {
      for (var to = 0; to < 4; to++) {
        if (inMode[to]) {
          next[to] = math.min(next[to], costs[from] + latch[from][to] + 1);
        }
      }
      if ((from == 1 && inMode[0]) || (from != 3 && inMode[3])) {
        next[from] = math.min(next[from], costs[from] + 2);
      }
    }
    costs = next;
  }
  return (costs.reduce(math.min) + 1) ~/ 2;
}
