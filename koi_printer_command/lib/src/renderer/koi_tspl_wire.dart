import 'dart:convert';
import 'dart:typed_data';

/// Maximum metric GAP or BLINE height in the TSC programming guide.
const koiTsplMaxMediaMarkMm = 127;

/// Model-dependent speed selections listed by the TSPL programming guide.
const koiTsplSpeedChoices = [
  '1',
  '1.5',
  '2',
  '2.5',
  '3',
  '3.5',
  '4',
  '5',
  '6',
  '7',
  '8',
  '9',
  '10',
  '11',
  '12',
  '13',
  '14',
  '15',
  '16',
  '17',
  '18',
];

const _tsplSingleRatio = {
  '128',
  '128M',
  'EAN128',
  'EAN128M',
  'EAN13',
  'EAN13+2',
  'EAN13+5',
  'EAN8',
  'EAN8+2',
  'EAN8+5',
  'POST',
  'UPCA',
  'UPCA+2',
  'UPCA+5',
  'UPA+5',
  'UPCE',
  'UPCE+2',
  'UPCE+5',
  'UPE+5',
  'EAN14',
  'PLANET',
  'CODE49',
};
const _tsplTripleRatio = {'93', 'MSI', 'MSIC', 'PLESSEY'};

/// Normalizes positioned-label aliases to TSPL BARCODE identifiers.
String koiTsplLabelBarcodeType(String type) => switch (type.toUpperCase()) {
  'CODABAR' => 'CODA',
  'I2OF5' || 'ITF' => '25',
  final canonical => canonical,
};

/// Returns the default wide bar used by the SDK for a native barcode.
int koiTsplDefaultBarWidth(String type, int narrow) => switch (type) {
  'CPOST' => narrow * 7 ~/ 3,
  _ when _tsplSingleRatio.contains(type) => narrow,
  _ when _tsplTripleRatio.contains(type) => narrow * 3,
  _ => narrow * 2,
};

/// Treats the label model's legacy 2/2 default as a protocol-specific ratio.
int koiTsplLabelBarcodeWide(String type, int narrow, int wide) =>
    narrow == 2 && wide == 2 ? koiTsplDefaultBarWidth(type, narrow) : wide;

/// TSPL/TSPL2 3.0 pp. 58–59. Limits apply to BARCODE, not composite
/// symbols. Unlisted symbologies retain their existing ratio constraints.
int? koiTsplNarrowLimit(String type) => switch (type) {
  'POST' => 1,
  'CPOST' => 3,
  'EAN13' ||
  'EAN13+2' ||
  'EAN13+5' ||
  'EAN8' ||
  'EAN8+2' ||
  'EAN8+5' ||
  'EAN14' ||
  'UPCA' ||
  'UPCA+2' ||
  'UPCA+5' ||
  'UPCE' ||
  'UPCE+2' ||
  'UPCE+5' ||
  'UPA+5' ||
  'UPE+5' => 8,
  '128' ||
  'EAN128' ||
  'EAN128M' ||
  '25' ||
  '25C' ||
  '25S' ||
  '25I' ||
  '39' ||
  '39C' ||
  '93' ||
  'CODA' ||
  'MSI' ||
  'MSIC' ||
  'PLESSEY' ||
  'ITF14' ||
  '11' => 10,
  _ => null,
};

/// Checks the ratio for a native TSPL symbology.
bool koiTsplBarWidthValid(String type, int narrow, int wide) {
  if (_tsplSingleRatio.contains(type)) return narrow == wide;
  if (_tsplTripleRatio.contains(type)) return narrow * 3 == wide;
  if (type == 'CPOST') return narrow * 7 == wide * 3;
  return narrow * 2 == wide || narrow * 3 == wide || narrow * 5 == wide * 2;
}

final _tsplTextEscape = RegExp(r'\\\[(?:"|R|L)\]');

/// Identifies literal data that would be interpreted as a TSPL escape.
bool koiTsplHasQuotedEscape(String data) => _tsplTextEscape.hasMatch(data);

/// Returns the byte length after inserting TSPL quote and line escapes.
int koiTsplQuotedDataLength(List<int> data) =>
    data.length +
    3 *
        data
            .where((byte) => byte == 0x22 || byte == 0x0d || byte == 0x0a)
            .length;

/// Encodes a TSPL command with a quoted or byte-counted payload.
Uint8List koiTsplLabelLine(
  String command,
  List<String> fields,
  List<int> data, {
  bool counted = false,
  int? quotedLimit,
}) {
  final header = ascii.encode('$command ${fields.join(',')},');
  final result = BytesBuilder(copy: false)..add(header);
  if (counted) {
    result.add(data);
  } else {
    if (data.contains(0) || koiTsplHasQuotedEscape(latin1.decode(data))) {
      throw const FormatException('TSPL 引号内容包含空字节或已有转义序列');
    }
    if (quotedLimit != null && koiTsplQuotedDataLength(data) > quotedLimit) {
      throw FormatException('TSPL 转义后的内容最多 $quotedLimit 字节');
    }
    result.addByte(0x22);
    for (final byte in data) {
      switch (byte) {
        case 0x22:
          result.add(const [0x5c, 0x5b, 0x22, 0x5d]);
        case 0x0d:
          result.add(const [0x5c, 0x5b, 0x52, 0x5d]);
        case 0x0a:
          result.add(const [0x5c, 0x5b, 0x4c, 0x5d]);
        default:
          result.addByte(byte);
      }
    }
    result.addByte(0x22);
  }
  return (result..add(const [0x0d, 0x0a])).takeBytes();
}

/// Nominal TSPL2 fixed-pitch cells in dots (TSC TEXT and BLOCK tables).
/// Device fonts, TrueType fonts and earlier TSPL models can differ.
({int width, int height})? koiTsplFontMetrics(String font) => switch (font) {
  '1' => (width: 8, height: 12),
  '2' => (width: 12, height: 20),
  '3' => (width: 16, height: 24),
  '4' => (width: 24, height: 32),
  '5' => (width: 32, height: 48),
  '6' => (width: 14, height: 19),
  '7' => (width: 21, height: 27),
  '8' => (width: 14, height: 25),
  _ => null,
};

/// A TSPL TEXT expression of device variables and printable ASCII literals.
///
/// TSC programming guide, SET COUNTER and Printer Global Variables.
/// Accept only operands joined by +. Never pass arbitrary BASIC or template
/// substitutions through the unquoted expression path.
final class KoiTsplDeviceExpression {
  KoiTsplDeviceExpression._(this._terms);

  /// Parses counters, clock fields, printer identity and concatenated literals.
  factory KoiTsplDeviceExpression.parse(String source) {
    const invalid = FormatException(
      '请使用计数器、时钟或设备信息变量，可用 + 拼接双引号内的 ASCII 文字',
    );
    if (source.isEmpty || source.length > 8191 || _invalid.hasMatch(source)) {
      throw invalid;
    }
    final terms = <({String? variable, String literal})>[];
    var position = 0;
    var hasVariable = false;
    while (true) {
      final match = _operand.matchAsPrefix(source, position);
      if (match == null) throw invalid;
      final variable = match[1];
      if (variable != null) {
        if (!_clock.containsKey(variable) &&
            !_counter.hasMatch(variable) &&
            variable != '@LABEL' &&
            !_identity.contains(variable)) {
          throw invalid;
        }
        hasVariable = true;
      }
      terms.add((
        variable: variable,
        literal: match[2]?.replaceAll(r'\["]', '"') ?? '',
      ));
      position = match.end;
      if (position == source.length) break;
      if (source[position++] != '+') throw invalid;
    }
    if (!hasVariable) throw invalid;
    return KoiTsplDeviceExpression._(terms);
  }

  final List<({String? variable, String literal})> _terms;
  static final _operand = RegExp(
    r' *(?:(@[A-Z0-9]+|_[A-Z]+\$)|"((?:[^"\\]|\\\["\])*)") *',
  );
  static const _identity = {r'_MODEL$', r'_SERIAL$', r'_VERSION$'};
  static final _counter = RegExp(r'^@(?:[0-9]|[1-5][0-9]|60)$');
  static final _invalid = RegExp(r'[^\x20-\x7e]');
  static final _digits = RegExp(r'^[0-9]+$');
  static const _clock = {
    '@YEAR': ('00', '99'),
    '@MONTH': ('01', '12'),
    '@DATE': ('01', '31'),
    '@DAY': ('1', '7'),
    '@HOUR': ('00', '23'),
    '@MINUTE': ('00', '59'),
    '@SECOND': ('00', '59'),
  };

  /// Referenced registers in first-use order, without duplicates.
  Set<String> get references => {for (final term in _terms) ?term.variable};

  /// Reports a malformed preview value. Empty input means unknown.
  static String? simulationError(String variable, String? value) {
    if (value == null || value.isEmpty) return null;
    if (_clock[variable] case (final low, final high)) {
      if (value.length != low.length ||
          !_digits.hasMatch(value) ||
          value.compareTo(low) < 0 ||
          value.compareTo(high) > 0) {
        return '取值范围 $low 至 $high';
      }
    } else if (variable == '@LABEL') {
      if (value.length > 9 || !_digits.hasMatch(value)) {
        return '取值范围 0 至 999999999';
      }
    } else if (_identity.contains(variable)) {
      if (_invalid.hasMatch(value)) return '请使用可打印的 ASCII 字符';
    } else if (!_counter.hasMatch(variable)) {
      return '未知的设备变量';
    } else if (value.length > 101 || _invalid.hasMatch(value)) {
      return '最多 101 个可打印 ASCII 字符';
    }
    return null;
  }

  /// Resolves against a preview-only snapshot. Missing registers stay unknown.
  String? simulate(Map<String, String> values) {
    final result = StringBuffer();
    for (final term in _terms) {
      final name = term.variable;
      if (name == null) {
        result.write(term.literal);
      } else {
        final value = values[name];
        if (value == null ||
            value.isEmpty ||
            simulationError(name, value) != null) {
          return null;
        }
        result.write(value);
      }
    }
    return result.toString();
  }
}

/// Encodes a validated device expression without the literal TEXT quotes.
Uint8List koiTsplExpressionLine(List<String> fields, String expression) {
  KoiTsplDeviceExpression.parse(expression);
  return ascii.encode('TEXT ${fields.join(',')},$expression\r\n');
}
