import 'dart:math' as math;

import 'package:koi_printer_command/src/model/koi_print_element.dart';
import 'package:koi_printer_command/src/renderer/koi_cpcl_barcode_validation.dart';

const _limits = <String, (int, int)>{
  'P': (0, 1),
  'E': (0, 8),
  'M': (0, 1),
  'W': (2, 9),
  'H': (4, 99),
  'R': (1, 90),
  'C': (1, 30),
  'T': (0, 1),
  'L': (1, 2048),
};
final _digits = RegExp(r'^[0-9]+$');

/// Normalizes PDF417 options used by the TSPL label renderer.
({String wire, int? byteCount}) koiTsplPdf417Options(
  KoiLabelPdf417Element element,
) {
  final parsed = _parseLabelOptions(element);
  return (wire: parsed.wire, byteCount: parsed.values['L']);
}

({String wire, Map<String, int> values}) _parseLabelOptions(
  KoiLabelPdf417Element element,
) {
  final tokens = element.option.isEmpty
      ? <String>[]
      : element.option.split(',');
  final values = <String, int>{};
  for (var index = 0; index < tokens.length; index++) {
    final token = tokens[index];
    if (token.length < 2) {
      throw const FormatException('Invalid TSPL PDF417 option');
    }
    final name = token[0];
    if (values.containsKey(name)) {
      throw FormatException('Duplicate TSPL PDF417 option $name');
    }
    if (name == 'U') {
      if (index + 2 >= tokens.length) {
        throw const FormatException('TSPL PDF417 U needs X, Y and text length');
      }
      values[name] = _optionNumber(token.substring(1), name, (0, 65535));
      _optionNumber(tokens[index + 1], name, (0, 65535));
      _optionNumber(tokens[index + 2], name, (1, 2048));
      index += 2;
    } else {
      final limits = _limits[name];
      if (limits == null) {
        throw FormatException('Unsupported TSPL PDF417 option $name');
      }
      values[name] = _optionNumber(token.substring(1), name, limits);
    }
  }
  for (final (name, value, defaultValue) in [
    ('E', element.errorLevel, 1),
    ('C', element.columns, 3),
    ('R', element.rows, 0),
  ]) {
    if (value == defaultValue) continue;
    final (minimum, maximum) = _limits[name]!;
    if (value < minimum || value > maximum) {
      throw FormatException('TSPL PDF417 $name is outside $minimum–$maximum');
    }
    final current = values[name];
    if (current == null) {
      tokens.add('$name$value');
      values[name] = value;
    } else if (current != value) {
      throw FormatException(
        'TSPL PDF417 option $name conflicts with the field',
      );
    }
  }
  return (wire: tokens.join(','), values: values);
}

/// Checks whether the symbol can fit the label element with its options.
///
/// For omitted options, use generous limits and the smallest documented
/// dimensions so the check does not assume a particular firmware default.
bool koiTsplPdf417LabelFits(KoiLabelPdf417Element element, List<int> data) {
  final options = _parseLabelOptions(element).values;
  return koiTsplPdf417Fits(
    data,
    width: element.width,
    height: element.height,
    rotation: element.rotation,
    moduleWidth: options['W'] ?? 2,
    moduleHeight: options['H'] ?? 4,
    rowLimit: options['R'] ?? 90,
    columnLimit: options['C'] ?? 30,
    truncate: options['T'] == 1,
    errorLevel: options['E'] ?? 0,
    forceBinary: options['P'] == 1,
  );
}

/// Checks the PDF417 codeword capacity for the region and symbol settings.
bool koiTsplPdf417Fits(
  List<int> data, {
  required int width,
  required int height,
  required int rotation,
  required int moduleWidth,
  required int moduleHeight,
  required int rowLimit,
  required int columnLimit,
  required bool truncate,
  required int errorLevel,
  required bool forceBinary,
}) {
  final (across, along) = rotation % 180 == 0
      ? (width, height)
      : (height, width);
  final overhead = truncate ? 2 : 4;
  final columns = math.min(
    columnLimit,
    (across ~/ moduleWidth - 1) ~/ 17 - overhead,
  );
  final physicalRows = math.min(rowLimit, along ~/ moduleHeight);
  final requiredWords = koiPdf417RequiredCodewords(
    data,
    errorLevel,
    forceBinary: forceBinary,
  );
  for (var column = 1; column <= columns; column++) {
    final rows = math.min(physicalRows, 928 ~/ column);
    if (rows >= 3 && rows * column >= requiredWords) return true;
  }
  return false;
}

int _optionNumber(String text, String name, (int, int) range) {
  final value = _digits.hasMatch(text) ? int.tryParse(text) : null;
  final (minimum, maximum) = range;
  if (value == null || value < minimum || value > maximum) {
    throw FormatException('TSPL PDF417 $name is outside $minimum–$maximum');
  }
  return value;
}
