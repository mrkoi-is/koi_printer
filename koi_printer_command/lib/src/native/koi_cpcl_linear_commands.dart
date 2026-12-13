part of 'koi_native_commands.dart';

const _cpclLinearExamples = {
  '128': 'ABC123',
  '128A': 'ABC123',
  '128B': 'Abc123',
  '128C': '123456',
  '128E': 'ABC123',
  '39': 'ABC123',
  '39C': 'ABC123',
  '93': 'ABC123',
  'CODABAR': 'A12345B',
  'CODABAR16': 'A12345B',
  'EAN13': '123456789012',
  'EAN132': '123456789012 12',
  'EAN135': '123456789012 12345',
  'EAN8': '1234567',
  'EAN82': '1234567 12',
  'EAN85': '1234567 12345',
  'F39': 'abc123',
  'F39C': 'abc123',
  'FIM': 'A',
  'I2OF5': '123456',
  'I2OF5C': '12345',
  'I2OF5G': '12345678901',
  'INDUST2OF5': '123456',
  'INDUST2OF5C': '12345',
  'MSI': '123456',
  'MSI10': '123456',
  'MSI1010': '123456',
  'MSI1110': '123456',
  'NW7': 'A12345B',
  'NW7HEX': 'A12345B',
  'PLESSEY': '123456',
  'PLUS2': '12',
  'PLUS5': '12345',
  'POSTNET': '12345-6789',
  'UCCEAN128': '0101234567890128',
  'UCCEAN128E': '0101234567890128',
  'UPCA': '123456789012',
  'UPCA2': '123456789012 12',
  'UPCA5': '123456789012 12345',
  'UPCE': '0123456',
  'UPCE2': '0123456 12',
  'UPCE5': '0123456 12345',
};

const _cpclCode128Types = {
  '128',
  '128A',
  '128B',
  '128C',
  '128E',
  'UCCEAN128',
  'UCCEAN128E',
};
const _cpclFullAsciiTypes = {'39', '39C', '93', 'F39', 'F39C'};
final Map<String, RegExp> _cpclLinearSyntax = {
  for (final (types, pattern) in const [
    (['CODABAR', 'CODABAR16', 'NW7', 'NW7HEX'], r'^[A-D]?[\d\-$:/.+]+[A-D]?$'),
    (['FIM'], r'^[ABC]$'),
    (['I2OF5', 'I2OF5C', 'INDUST2OF5', 'INDUST2OF5C'], r'^\d+$'),
    (['I2OF5G'], r'^\d{11,14}$'),
    (['MSI', 'MSI10', 'MSI1010', 'MSI1110', 'PLESSEY'], r'^\d{1,13}$'),
    (['PLUS2'], r'^\d{2}$'),
    (['PLUS5'], r'^\d{5}$'),
    (['POSTNET'], r'^-*(?:\d-*)+$'),
  ])
    for (final type in types) type: RegExp(pattern),
};
const _cpclRetailLength = {
  'EAN13': (12, 13),
  'EAN8': (6, 8),
  'UPCA': (11, 12),
  'UPCE': (6, 7),
};
final _cpclBarcodeDigits = RegExp(r'^\d+$');

bool _validateCpclRetail(String type, String data) {
  final supplement = type.endsWith('2') || type.endsWith('5');
  final mainType = supplement ? type.substring(0, type.length - 1) : type;
  final (min, max) = _cpclRetailLength[mainType]!;
  final parts = data.split(' ');
  if (parts.length != (supplement ? 2 : 1) ||
      !parts.every(_cpclBarcodeDigits.hasMatch)) {
    return false;
  }
  final primary = parts.first;
  if (primary.length < min ||
      primary.length > max ||
      (supplement && parts.last.length != int.parse(type[type.length - 1]))) {
    return false;
  }
  return !mainType.startsWith('EAN') ||
      primary.length < max ||
      koiGs1CheckDigitMatches(primary);
}

bool _validateCpclCode128(String type, Uint8List bytes) {
  if (!const {'128A', '128B', '128C'}.contains(type)) {
    return bytes.every((byte) => byte <= 137);
  }
  var set = type.codeUnitAt(3);
  int? shiftedSet;
  for (final byte in bytes) {
    // 135–137 represent NUL, LF and CR data rather than Code 128 controls.
    if (shiftedSet != null && byte >= 128 && byte <= 134) return false;
    final active = shiftedSet ?? set;
    shiftedSet = null;
    switch (byte) {
      case >= 128 && <= 133:
        if (active == 0x43 && byte < 132) return false;
        if (byte == 130) shiftedSet = active == 0x41 ? 0x42 : 0x41;
        if (byte == 131) set = 0x43;
        if (byte == 132 && active != 0x42) set = 0x42;
        if (byte == 133 && active != 0x41) set = 0x41;
      case 134:
        break; // FNC1 is legal in all three sets.
      default:
        final character = switch (byte) {
          135 => 0,
          136 => 10,
          137 => 13,
          _ => byte,
        };
        final valid = switch (active) {
          0x41 => character <= 95,
          0x42 => character >= 32 && character <= 127,
          _ => character >= 48 && character <= 57,
        };
        if (!valid) return false;
    }
  }
  return shiftedSet == null;
}

Uint8List _encodeCpclLinearPayload(String type, Uint8List data) {
  if (data.isEmpty) throw const FormatException('条码数据不能为空');
  final escapesControls =
      _cpclCode128Types.contains(type) ||
      const {'F39', 'F39C', '93'}.contains(type);
  final bytes = Uint8List.fromList([
    for (final byte in data)
      if (escapesControls)
        switch (byte) {
          0 => 135,
          10 => 136,
          13 => 137,
          _ => byte,
        }
      else
        byte,
  ]);
  if (bytes.contains(0) || bytes.contains(10) || bytes.contains(13)) {
    throw const FormatException('该码制的数据不能包含空字节或换行');
  }
  if (_cpclCode128Types.contains(type)) {
    if (_validateCpclCode128(type, bytes)) return bytes;
  } else if (_cpclFullAsciiTypes.contains(type)) {
    if (bytes.every(
      (byte) => byte < 128 || (escapesControls && byte >= 135 && byte <= 137),
    )) {
      return bytes;
    }
  } else {
    final text = latin1.decode(bytes);
    final valid = type.startsWith('EAN') || type.startsWith('UPC')
        ? _validateCpclRetail(type, text)
        : _cpclLinearSyntax[type]!.hasMatch(text);
    if (valid) return bytes;
  }
  throw FormatException('数据不符合 $type 的字符、位数或校验位要求');
}

KoiNativeCommand _cpclLinearForm(
  String verb, {
  String? type,
  bool hex = false,
}) {
  final id = type == null ? (hex ? '$verb <bytes>' : verb) : '$verb type $type';
  final example = _cpclLinearExamples[type ?? '128']!;
  return KoiNativeCommand._(
    KoiCommandProtocol.cpcl,
    id,
    '${verb.startsWith('V') ? '纵向' : '横向'}一维条码${type == null ? '' : ' $type'}',
    [
      if (type == null)
        KoiNativeArgument._choice(
          '码制',
          _cpclLinearExamples.keys.toList(),
          '128',
        ),
      const KoiNativeArgument._decimal('窄条宽度（当前单位）', 0, 65535, '1', 4),
      KoiNativeArgument._choice('宽窄比编号', [
        for (var ratio = 0; ratio <= 4; ratio++) '$ratio',
        for (var ratio = 20; ratio <= 30; ratio++) '$ratio',
      ], '2'),
      const KoiNativeArgument._decimal('高度（当前单位）', 0, 65535, '40', 4),
      ..._cpclSymbolPosition,
      if (hex)
        const KoiNativeArgument._hex('条码字节（十六进制）', '41 42 43', (
          min: 1,
          max: 8191,
        ))
      else
        KoiNativeArgument._text('条码数据', example, _ArgumentWire.text, 8191),
    ],
    const [],
    encodeCpclValues: (values, syntax) {
      final selectedType = type ?? values.first;
      final fields = values.skip(type == null ? 1 : 0).take(5).join(' ');
      final input = hex ? _decodeHex(values.last) : ascii.encode(values.last);
      final payload = _encodeCpclLinearPayload(selectedType, input);
      return (BytesBuilder(copy: false)
            ..add(ascii.encode('$verb $selectedType $fields '))
            ..add(payload)
            ..add(ascii.encode(syntax._lineEnding)))
          .takeBytes();
    },
  );
}

final _cpclLinearCommands = <KoiNativeCommand>[
  for (final verb in _cpclSymbolVerbs) ...[
    _cpclLinearForm(verb),
    _cpclLinearForm(verb, hex: true),
  ],
  for (final verb in const ['BARCODE', 'VBARCODE'])
    for (final type in _cpclLinearExamples.keys)
      _cpclLinearForm(verb, type: type),
  for (final verb in const ['BARCODE-TEXT', 'BT']) ...[
    KoiNativeCommandCatalog._line(
      KoiCommandProtocol.cpcl,
      '$verb OFF',
      '关闭条码下方文字',
    ),
    KoiNativeCommand._(
      KoiCommandProtocol.cpcl,
      verb,
      '以预缩放字体显示条码文字',
      const [
        KoiNativeArgument._text('字体文件或编号', '7', _ArgumentWire.text, 44),
        KoiNativeArgument._integer('字号', 0, 999, '0'),
        KoiNativeArgument._decimal('与条码的距离（当前单位）', 0, 999, '2', 4),
      ],
      ascii.encode('$verb '),
      separator: ' ',
      suffix: '\r\n',
      validateValues: (values) {
        final name = values.first;
        if (!_cpclFontName.hasMatch(name) ||
            const [
              'TTF',
              'FNT',
              'CSF',
            ].contains(name.split('.').last.toUpperCase())) {
          throw const FormatException('预缩放字体须为内置字体编号或 CPF 字体名称');
        }
      },
    ),
    KoiNativeCommand._(
      KoiCommandProtocol.cpcl,
      '$verb <scalable font>',
      '以可缩放字体显示条码文字',
      const [
        KoiNativeArgument._text('字体文件', 'VERAMOIT.TTF', _ArgumentWire.text, 44),
        KoiNativeArgument._integer('横向字号（点）', 0, 999, '35'),
        KoiNativeArgument._integer('纵向字号（点）', 0, 999, '35'),
        KoiNativeArgument._decimal('与条码的距离（当前单位）', 0, 999, '5', 4),
      ],
      ascii.encode('$verb '),
      separator: ' ',
      suffix: '\r\n',
      validateValues: (values) {
        final name = values.first;
        if (!_cpclFontName.hasMatch(name) ||
            !const [
              'TTF',
              'FNT',
            ].contains(name.split('.').last.toUpperCase())) {
          throw const FormatException('可缩放字体须为 TTF 或 FNT 文件');
        }
      },
    ),
  ],
];
