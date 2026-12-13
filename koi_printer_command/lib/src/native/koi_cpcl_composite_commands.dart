part of 'koi_native_commands.dart';

const _cpclRssFixedLengths = {
  1: 13,
  2: 13,
  3: 13,
  4: 13,
  5: 13,
  7: 12,
  8: 7,
  9: 12,
  10: 7,
};
const _cpclMaxiCodeEnd = 'ENDMAXICODE';

void _validateCpclRssLinear(Uint8List data, int type) {
  final bool valid;
  if (_cpclRssFixedLengths[type] case final length?) {
    valid = data.length == length && data.every(_cpclAsciiDigit);
  } else if (type == 6) {
    valid =
        data.isNotEmpty &&
        data.every((byte) => byte >= 0x20 && byte <= 0x7e) &&
        data.length <= (data.every(_cpclAsciiDigit) ? 74 : 41);
  } else {
    valid =
        data.isNotEmpty &&
        data.length <= 48 &&
        data.every(
          (byte) =>
              (byte > 0x20 &&
                  byte < 0x7f &&
                  !const [0x28, 0x29].contains(byte)) ||
              (byte >= 128 && byte <= 132),
        );
  }
  if (!valid) throw FormatException('一维数据不符合 GS1 DataBar 类型 $type 的格式');
}

void _validateCpclRssComposite(Uint8List data, int type) {
  // Lower bound in sixths of a codeword across numeric, text and byte modes.
  var cost = 0;
  for (final byte in data) {
    if (const [0, 10, 13].contains(byte)) {
      throw const FormatException('组合数据不能包含空字节或换行');
    }
    cost += _cpclAsciiDigit(byte)
        ? 2
        : byte < 0x80
        ? 3
        : 5;
  }
  if (cost > (type == 12 ? 863 : 336) * 6) {
    throw const FormatException('组合数据超过二维码部分的容量');
  }
}

KoiNativeCommand _cpclRssForm(
  String verb, {
  bool binary = false,
}) => KoiNativeCommand._(
  KoiCommandProtocol.cpcl,
  '$verb RSS${binary ? ' <bytes>' : ''}',
  '绘制 GS1 DataBar 或组合条码',
  [
    ..._cpclSymbolPosition,
    const KoiNativeArgument._decimal('缩放（当前单位）', 0, 65535, '2', 4),
    const KoiNativeArgument._decimal('一维条码高度（当前单位）', 0, 65535, '0', 4),
    const KoiNativeArgument._decimal('组件间隔高度（当前单位）', 0, 65535, '2', 4),
    const KoiNativeArgument._decimal('每行分段数（当前单位）', 0, 65535, '0', 4),
    const KoiNativeArgument._integer('GS1 DataBar 类型', 1, 12, '1'),
    if (binary) ...const [
      KoiNativeArgument._hex(
        '一维字节（十六进制）',
        '31 32 33 34 35 36 37 38 39 30 31 32 33',
        (min: 1, max: 8191),
      ),
      KoiNativeArgument._hex('组合字节（可留空）', '', (min: 0, max: 8191)),
    ] else ...const [
      KoiNativeArgument._text(
        '一维数据',
        '1234567890123',
        _ArgumentWire.text,
        8191,
      ),
      KoiNativeArgument._text('组合数据（可留空）', '', _ArgumentWire.text, 8191),
    ],
  ],
  const [],
  encodeCpclValues: (values, syntax) {
    final segments = values[5];
    final form = values[6];
    final linear = values[7];
    final composite = values[8];
    final type = int.parse(form);
    final component = binary ? _decodeHex(composite) : ascii.encode(composite);
    final main = binary ? _decodeHex(linear) : ascii.encode(linear);
    if (type >= 11) {
      for (var index = 0; index < main.length; index++) {
        if (main[index] == 0) main[index] = 128;
      }
    }
    if (main.any((byte) => const [0, 10, 13, 0x7c].contains(byte))) {
      throw const FormatException('一维数据不能包含空字节、换行或组件分隔符');
    }
    final length = main.length + (component.isEmpty ? 0 : 1 + component.length);
    if (length > 8191) throw const FormatException('条码数据最多 8191 字节');
    if (type == 6 && double.parse(segments) < (component.isEmpty ? 1 : 4)) {
      throw const FormatException('GS1 DataBar Expanded 的每行分段数过少');
    }
    _validateCpclRssLinear(main, type);
    _validateCpclRssComposite(component, type);
    final heading = values.take(7).join(' ');
    final result = BytesBuilder(copy: false)
      ..add(ascii.encode('$verb RSS $heading '))
      ..add(main);
    if (component.isNotEmpty) {
      result
        ..addByte(0x7c)
        ..add(component);
    }
    return (result..add(ascii.encode(syntax._lineEnding))).takeBytes();
  },
);

const _cpclMaxiCodeNumeric = {'X', 'Y', 'H', 'CC', 'SC'};
const _cpclMaxiCodeUps = {
  'SCAC': 9,
  'HEAD': 9,
  'SHIPPER': 6,
  'PICKDAY': 3,
  'SHIPID': 30,
  'NX': 7,
  'WEIGH': 3,
  'VAL': 1,
  'STADDR': 35,
  'TN': 18,
  'CITY': 20,
  'ST': 2,
  'EXTRA': 81,
};
final Map<String, int> _cpclMaxiCodeLimits = {
  ..._cpclMaxiCodeUps,
  for (final field in _cpclMaxiCodeNumeric) field: 5,
  'FILLC': 1,
  'NOTEXT': 1,
  'ZIPPER': 1,
  'UPS5': 1,
  'EOT': 1,
  'RS': 1,
  'GS': 1,
  'LPMS': 3,
  'POST': 9,
  'MSG': 88,
};
final _cpclMaxiByteEscape = RegExp(r'\\(?:\\|x[0-9a-fA-F]{2})');

Map<String, String> _cpclMaxiFields(String source) {
  final fields = <String, String>{};
  for (final line in source.split('\n')) {
    if (line.trim().isEmpty) continue;
    final separator = line.indexOf(' ');
    if (separator <= 0) {
      throw const FormatException('MaxiCode 每行须包含字段名和字段值');
    }
    final field = line.substring(0, separator).toUpperCase();
    if (!_cpclMaxiCodeLimits.containsKey(field)) {
      throw FormatException('未知的 MaxiCode 字段 $field');
    }
    fields[field] = line
        .substring(separator + 1)
        .replaceAllMapped(
          _cpclMaxiByteEscape,
          (match) => match[0]!.length == 2
              ? r'\'
              : String.fromCharCode(
                  int.parse(match[0]!.substring(2), radix: 16),
                ),
        );
  }
  return fields;
}

void _validateCpclMaxiField(String name, String text, {required bool ups}) {
  if (text.length > _cpclMaxiCodeLimits[name]! ||
      text.codeUnits.any(
        (byte) => byte > 0x7f || const [0, 10, 13].contains(byte),
      )) {
    throw FormatException('MaxiCode 字段 $name 的长度或 ASCII 字节无效');
  }
  if ((_cpclMaxiCodeUps.containsKey(name) && !ups) || (name == 'MSG' && ups)) {
    throw FormatException('MaxiCode 字段 $name 与 UPS5 模式不匹配');
  }
  if (_cpclMaxiCodeNumeric.contains(name) &&
      (text.isEmpty ||
          !text.codeUnits.every(_cpclAsciiDigit) ||
          int.parse(text) > 65535)) {
    throw FormatException('MaxiCode 字段 $name 须为 0–65535 的数字');
  }
  if (name == 'POST' && !text.codeUnits.every(_cpclAsciiDigit)) {
    throw const FormatException('MaxiCode 类型 2 的邮政编码须为数字');
  }
  if (const [
        'FILLC',
        'NOTEXT',
        'ZIPPER',
        'UPS5',
        'EOT',
        'RS',
        'GS',
        'LPMS',
      ].contains(name) &&
      text.length != _cpclMaxiCodeLimits[name]) {
    throw FormatException('MaxiCode 字段 $name 必须使用指定的字节数');
  }
}

KoiNativeCommand _cpclMaxiCodeForm(String verb) => KoiNativeCommand._(
  KoiCommandProtocol.cpcl,
  '$verb MAXICODE',
  '绘制 MaxiCode 类型 2',
  const [
    ..._cpclSymbolPosition,
    KoiNativeArgument._lines(
      r'字段（每行名称和值，\xNN 表示 ASCII 字节）',
      'ZIPPER 1\nCC 840\nSC 001\nPOST 555555555\nMSG Maxicode Test Barcode',
      8191,
    ),
  ],
  const [],
  encodeCpclValues: (values, syntax) {
    final x = values[0];
    final y = values[1];
    final source = values[2];
    final fields = _cpclMaxiFields(source);
    final ups = fields['UPS5'] == '1';
    final lines = <String>[];
    for (final MapEntry(:key, :value) in fields.entries) {
      _validateCpclMaxiField(key, value, ups: ups);
      lines.add('$key $value');
    }
    if (lines.isEmpty) {
      final newline = syntax._lineEnding;
      return ascii.encode(
        '$verb MAXICODE $x $y$newline$_cpclMaxiCodeEnd$newline',
      );
    }
    final data = ascii.encode(lines.join(syntax._lineEnding));
    return _cpclSymbolBlock(
      '$verb MAXICODE $x $y',
      data,
      _cpclMaxiCodeEnd,
      syntax,
    );
  },
);

final _cpclCompositeCommands = <KoiNativeCommand>[
  for (final verb in _cpclSymbolVerbs) ...[
    _cpclRssForm(verb),
    _cpclRssForm(verb, binary: true),
    _cpclMaxiCodeForm(verb),
  ],
  KoiNativeCommandCatalog._line(
    KoiCommandProtocol.cpcl,
    _cpclMaxiCodeEnd,
    '结束 MaxiCode 数据',
  ),
];
