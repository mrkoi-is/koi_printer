part of 'koi_native_commands.dart';

bool _cpclAsciiDigit(int byte) => byte >= 0x30 && byte <= 0x39;

int _cpclAztecCharacters(Uint8List data, {required bool flags}) {
  if (!flags) return data.length;
  var characters = 0;
  for (var offset = 0; offset < data.length; offset++) {
    if (data[offset] != 0x1b) {
      characters++;
      continue;
    }
    if (++offset == data.length) {
      throw const FormatException('Aztec 转义缺少标志编号');
    }
    final flag = data[offset];
    if (flag == 0x1b) {
      characters++;
    } else if (flag >= 0x31 && flag <= 0x36) {
      final end = offset + flag - 0x30;
      if (end >= data.length ||
          !data.getRange(offset + 1, end + 1).every(_cpclAsciiDigit)) {
        throw const FormatException('Aztec ECI 标志需要指定数量的数字');
      }
      offset = end;
    } else if (flag != 0x30 && flag != 0x37) {
      throw const FormatException('未知的 Aztec 标志');
    }
  }
  return characters;
}

void _validateAztecData(
  Uint8List data,
  int correction,
  int symbols, {
  required bool flags,
}) {
  if (correction == 300) {
    if (data.isEmpty ||
        data.length > 3 ||
        !data.every(_cpclAsciiDigit) ||
        int.parse(ascii.decode(data)) > 255) {
      throw const FormatException('Aztec Rune 的数据须为 0–255 的 ASCII 数字');
    }
    return;
  }

  final (layers, compact) = switch (correction) {
    >= 0 && <= 99 => (32, false),
    >= 101 && <= 104 => (correction - 100, true),
    >= 201 && <= 232 => (correction - 200, false),
    _ => throw const FormatException('Aztec 纠错或层数编号无效'),
  };
  final availableBits = ((compact ? 88 : 112) + 16 * layers) * layers;
  final characters = _cpclAztecCharacters(data, flags: flags);
  // The most compact punctuation pairs encode two bytes with five bits.
  if (characters * 5 > availableBits * 2 * (symbols == 0 ? 1 : symbols)) {
    throw const FormatException('Aztec 数据超过所选符号的最大容量');
  }
}

KoiNativeCommand _cpclAztecForm(
  String verb, {
  bool binary = false,
}) => KoiNativeCommand._(
  KoiCommandProtocol.cpcl,
  '$verb AZTEC${binary ? ' <bytes>' : ''}',
  verb.startsWith('V') ? '绘制纵向 Aztec' : '绘制横向 Aztec',
  [
    ..._cpclSymbolPosition,
    const KoiNativeArgument._integer('模块宽度（点）', 0, 65535, '6'),
    const KoiNativeArgument._integer('纠错百分比或层数编号', 0, 300, '0'),
    const KoiNativeArgument._choice('识别 ESC 标志', ['0', '1'], '0'),
    const KoiNativeArgument._choice('扫描器菜单符号', ['0', '1'], '0'),
    const KoiNativeArgument._integer('结构化追加张数（0 为关闭）', 0, 26, '0'),
    const KoiNativeArgument._text('结构化追加标识（可留空）', '', _ArgumentWire.text, 25),
    if (binary)
      const KoiNativeArgument._hex('条码字节（十六进制）', '41 42 43', (
        min: 0,
        max: 65535,
      ))
    else
      const KoiNativeArgument._lines(
        '条码数据',
        'AZTEC BARCODE',
        65535,
      ),
  ],
  const [],
  encodeCpclValues: (values, syntax) {
    final x = values[0];
    final y = values[1];
    final width = values[2];
    final correction = values[3];
    final flags = values[4];
    final menu = values[5];
    final symbols = values[6];
    final id = values[7];
    final payload = values[8];
    if (id.contains(' ')) {
      throw const FormatException('Aztec 结构化追加标识不能包含空格');
    }
    final data = binary ? _decodeHex(payload) : _cpclMultilineBytes(payload);
    _checkCpclSymbolData(data, 'ENDAZTEC', allowEmpty: true);
    _validateAztecData(
      data,
      int.parse(correction),
      int.parse(symbols),
      flags: flags == '1',
    );
    final arguments = [
      '$verb AZTEC $x $y',
      'XD $width EC $correction F $flags ME $menu',
      if (symbols != '0') 'M $symbols',
      if (id.isNotEmpty) 'ID $id',
    ];
    return _cpclSymbolBlock(arguments.join(' '), data, 'ENDAZTEC', syntax);
  },
);

final _cpclAztecCommands = <KoiNativeCommand>[
  for (final verb in _cpclSymbolVerbs) ...[
    _cpclAztecForm(verb),
    _cpclAztecForm(verb, binary: true),
  ],
  KoiNativeCommandCatalog._line(
    KoiCommandProtocol.cpcl,
    'ENDAZTEC',
    '结束 Aztec 数据',
  ),
];
