part of 'koi_native_commands.dart';

enum _ZplSyntaxChange { format, control, delimiter }

/// Unit used by ZPL measurements after `^MU`.
enum KoiZplMeasurementUnit {
  /// Whole printhead dots.
  dots('D', 1),

  /// Inches, including fractions.
  inches('I', 150),

  /// Millimeters, including fractions.
  millimeters('M', 6);

  const KoiZplMeasurementUnit(this.commandValue, this._lowestDotsPerUnit);

  /// Parameter value used by `^MU`.
  final String commandValue;
  final int _lowestDotsPerUnit;
}

/// The active ZPL command bytes and measurement unit.
///
/// A printer may already have custom values. Start the sequence with those
/// values, then carry forward the syntax returned by each encoded instruction.
final class KoiZplSyntax {
  /// Creates a syntax matching the current printer configuration.
  factory KoiZplSyntax({
    int formatPrefix = 0x5e,
    int controlPrefix = 0x7e,
    int delimiter = 0x2c,
    KoiZplMeasurementUnit measurementUnit = KoiZplMeasurementUnit.dots,
  }) {
    if ([formatPrefix, controlPrefix, delimiter].any(
      (value) => value < 0 || value > 0x7f,
    )) {
      throw const FormatException('ZPL 指令前缀和分隔符须为 ASCII 字节');
    }
    if (formatPrefix == controlPrefix ||
        formatPrefix == delimiter ||
        controlPrefix == delimiter) {
      throw const FormatException('ZPL 格式前缀、控制前缀、分隔符须各不相同');
    }
    return KoiZplSyntax._(
      formatPrefix,
      controlPrefix,
      delimiter,
      measurementUnit,
    );
  }

  /// The factory syntax using `^`, `~` and `,`.
  const KoiZplSyntax.standard()
    : this._(0x5e, 0x7e, 0x2c, KoiZplMeasurementUnit.dots);

  const KoiZplSyntax._(
    this.formatPrefix,
    this.controlPrefix,
    this.delimiter,
    this.measurementUnit,
  );

  /// Introduces format instructions such as `^XA` and `^FO`.
  final int formatPrefix;

  /// Introduces control instructions such as `~HS`.
  final int controlPrefix;

  /// Separates ZPL parameters.
  final int delimiter;

  /// Interprets lengths in subsequent instructions.
  final KoiZplMeasurementUnit measurementUnit;

  KoiZplSyntax _change(_ZplSyntaxChange change, int value) => switch (change) {
    _ZplSyntaxChange.format => KoiZplSyntax(
      formatPrefix: value,
      controlPrefix: controlPrefix,
      delimiter: delimiter,
      measurementUnit: measurementUnit,
    ),
    _ZplSyntaxChange.control => KoiZplSyntax(
      formatPrefix: formatPrefix,
      controlPrefix: value,
      delimiter: delimiter,
      measurementUnit: measurementUnit,
    ),
    _ZplSyntaxChange.delimiter => KoiZplSyntax(
      formatPrefix: formatPrefix,
      controlPrefix: controlPrefix,
      delimiter: value,
      measurementUnit: measurementUnit,
    ),
  };

  KoiZplSyntax _withMeasurementUnit(String parameter) => KoiZplSyntax._(
    formatPrefix,
    controlPrefix,
    delimiter,
    switch (parameter) {
      'I' || 'i' => KoiZplMeasurementUnit.inches,
      'M' || 'm' => KoiZplMeasurementUnit.millimeters,
      _ => KoiZplMeasurementUnit.dots,
    },
  );

  String get _format => String.fromCharCode(formatPrefix);
  String get _control => String.fromCharCode(controlPrefix);
  String get _separator => String.fromCharCode(delimiter);

  int get _hexIndicator => _chooseHexIndicator();

  int _chooseHexIndicator({int? excluded}) =>
      const [0x5f, 0x5c, 0x25, 0x21, 0x3f].firstWhere(
        (value) => value != excluded && !_isReserved(value),
      );

  bool _isReserved(int value, {bool checkDelimiter = true}) =>
      value == formatPrefix ||
      value == controlPrefix ||
      (checkDelimiter && value == delimiter);

  void _validateParameter(String value, {bool checkDelimiter = true}) {
    if (value.codeUnits.any(
      (byte) => _isReserved(byte, checkDelimiter: checkDelimiter),
    )) {
      throw const FormatException('参数不能包含当前 ZPL 指令前缀或分隔符');
    }
  }

  List<int> _tokens(List<int> tokens) {
    if (formatPrefix == 0x5e && controlPrefix == 0x7e && delimiter == 0x2c) {
      return tokens;
    }
    return [
      for (final (index, byte) in tokens.indexed)
        switch (byte) {
          0x5e => formatPrefix,
          0x7e => controlPrefix,
          0x2c => delimiter,
          0x5f
              when index == 3 &&
                  tokens[0] == 0x5e &&
                  tokens[1] == 0x46 &&
                  tokens[2] == 0x48 =>
            _hexIndicator,
          _ => byte,
        },
    ];
  }

  String _fieldHex(Iterable<int> data, {int? hexIndicator}) {
    final indicator = hexIndicator ?? _hexIndicator;
    final escaped = StringBuffer();
    for (final byte in data) {
      escaped
        ..writeCharCode(indicator)
        ..write(byte.toRadixString(16).padLeft(2, '0').toUpperCase());
    }
    final encoded = escaped.toString();
    _validateParameter(encoded, checkDelimiter: false);
    return encoded;
  }

  String _escapeField(
    String value, {
    bool escapeDelimiter = false,
    int? hexIndicator,
  }) {
    final indicator = hexIndicator ?? _hexIndicator;
    final escaped = StringBuffer();
    for (final byte in value.codeUnits) {
      if (byte == indicator ||
          _isReserved(byte, checkDelimiter: escapeDelimiter)) {
        escaped.write(_fieldHex([byte], hexIndicator: indicator));
      } else {
        escaped.writeCharCode(byte);
      }
    }
    return escaped.toString();
  }

  String get _enableFieldHex =>
      '${_format}FH${String.fromCharCode(_hexIndicator)}';

  String _parameters(
    List<Object> values, {
    bool trimTrailingEmpty = false,
    bool trailingDelimiter = false,
  }) {
    final fields = values.map((value) => value.toString()).toList();
    if (trimTrailingEmpty) {
      while (fields.isNotEmpty && fields.last.isEmpty) {
        fields.removeLast();
      }
    }
    fields.forEach(_validateParameter);
    if (trailingDelimiter) fields.add('');
    return fields.join(_separator);
  }
}

final _zplSyntaxCommands = <KoiNativeCommand>[
  for (final prefix in const ['^', '~'])
    for (final (id, label, example, change) in const [
      ('CC', '更改格式指令前缀', '2F', _ZplSyntaxChange.format),
      ('CD', '更改参数分隔符', '3B', _ZplSyntaxChange.delimiter),
      ('CT', '更改控制指令前缀', '2B', _ZplSyntaxChange.control),
    ])
      KoiNativeCommand._(
        KoiCommandProtocol.zpl,
        '$prefix$id',
        label,
        [KoiNativeArgument._hex('新 ASCII 字节（十六进制）', example, (min: 1, max: 1))],
        ascii.encode('$prefix$id'),
        deviceOperation: true,
        zplSyntaxChange: change,
      ),
];
