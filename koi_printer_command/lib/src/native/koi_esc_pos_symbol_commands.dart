part of 'koi_native_commands.dart';

/// Symbol family identified in an Epson `GS ( k` size response.
/// Values are ordered by the `cn` request byte (48–54).
enum KoiEscPosSymbolFamily implements KoiNativeReply {
  /// PDF417.
  pdf417(0x2f),

  /// QR Code.
  qrCode(0x36),

  /// MaxiCode.
  maxiCode(0x37),

  /// GS1 DataBar.
  gs1DataBar(0x4f),

  /// Composite Symbology.
  composite(0x50),

  /// Aztec Code.
  aztec(0x58),

  /// DataMatrix.
  dataMatrix(0x59);

  const KoiEscPosSymbolFamily(this._identifier);

  final int _identifier;
}

/// Printable status and dimensions returned by an Epson symbol size query.
class KoiEscPosSymbolSize {
  const KoiEscPosSymbolSize._(
    this.family,
    this.width,
    this.height,
    this.printable,
  );

  /// Family whose storage was queried.
  final KoiEscPosSymbolFamily family;

  /// Horizontal size in dots, excluding the quiet zone.
  final int width;

  /// Vertical size in dots, excluding the quiet zone.
  final int height;

  /// Whether the printer reports that the stored data can be printed.
  final bool printable;

  static final _fields = RegExp(
    r'^([0-9]{1,5})\x1f([0-9]{1,5})\x1f1\x1f([01])$',
  );

  /// Decodes exactly one complete reply. Returns null for an unrelated or
  /// malformed frame, including a frame for a different [expectedFamily].
  static KoiEscPosSymbolSize? tryDecode(
    List<int> bytes, {
    KoiEscPosSymbolFamily? expectedFamily,
  }) {
    if (bytes.length < 10 ||
        bytes.length > 18 ||
        bytes.first != 0x37 ||
        bytes.last != 0 ||
        bytes.any((byte) => byte < 0 || byte > 0x7f)) {
      return null;
    }
    final family = KoiEscPosSymbolFamily.values
        .where((family) => family._identifier == bytes[1])
        .firstOrNull;
    if (family == null || expectedFamily != null && family != expectedFamily) {
      return null;
    }
    final fields = _fields.firstMatch(
      String.fromCharCodes(bytes, 2, bytes.length - 1),
    );
    if (fields == null) return null;
    return KoiEscPosSymbolSize._(
      family,
      int.parse(fields[1]!),
      int.parse(fields[2]!),
      fields[3] == '0',
    );
  }
}

// GS ( k uses cn for the symbol family and fn for the operation. The
// reference numbers the forms by family and operation, for example 180.
const _symbolNames = {
  48: 'PDF417',
  49: 'QR Code',
  50: 'MaxiCode',
  51: 'GS1 DataBar',
  52: '复合条码',
  53: 'Aztec',
  54: 'DataMatrix',
};

const _ArgumentWire _symbolByte = _ArgumentWire.byte;
const _ArgumentWire _symbolWord = _ArgumentWire.word;
const _moduleWidth8 = KoiNativeArgument._integer(
  '模块宽度',
  2,
  8,
  '3',
  _symbolByte,
);
const _moduleWidth16 = KoiNativeArgument._integer(
  '模块宽度',
  2,
  16,
  '4',
  _symbolByte,
);
const _maxSymbolWidth = KoiNativeArgument._integer(
  '最大宽度（0 为自动）',
  0,
  3952,
  '0',
  _symbolWord,
);

KoiNativeCommand _symbolForm(
  int cn,
  int fn,
  String description, {
  List<KoiNativeArgument> arguments = const [],
  List<int> fixed = const [],
  String trailer = '',
  void Function(List<String>)? validate,
}) {
  final reference = ((cn - 48) * 100 + fn).toString().padLeft(3, '0');
  return KoiNativeCommand._(
    KoiCommandProtocol.escPos,
    'GS ( k <fn=$reference>',
    '${_symbolNames[cn]} $description',
    arguments,
    const [0x1d, 0x28, 0x6b],
    reply: fn == 82 ? _fixedReply(KoiEscPosSymbolFamily.values[cn - 48]) : null,
    suffix: trailer,
    lengthFieldBytes: 2,
    bodyPrefix: [cn, fn, ...fixed],
    validateValues: validate,
  );
}

KoiNativeCommand _storeSymbol(int cn, int maxBytes) => _symbolForm(
  cn,
  80,
  '存储符号数据',
  fixed: const [0x30],
  arguments: [
    KoiNativeArgument._hex('数据（十六进制）', '41 42', (min: 1, max: maxBytes)),
  ],
);

final _escPosSymbolCommands = <KoiNativeCommand>[
  _symbolForm(
    48,
    65,
    '设置列数',
    arguments: const [
      KoiNativeArgument._integer('列数（0 为自动）', 0, 30, '0', _symbolByte),
    ],
  ),
  _symbolForm(
    48,
    66,
    '设置行数',
    arguments: const [
      KoiNativeArgument._integer('行数（0 为自动）', 0, 90, '0', _symbolByte),
    ],
    validate: (values) {
      if (values.single == '1' || values.single == '2') {
        throw const FormatException('PDF417 行数应为 0 或 3–90');
      }
    },
  ),
  _symbolForm(48, 67, '设置模块宽度', arguments: const [_moduleWidth8]),
  _symbolForm(
    48,
    68,
    '设置行高倍数',
    arguments: const [
      KoiNativeArgument._integer('行高倍数', 2, 8, '3', _symbolByte),
    ],
  ),
  _symbolForm(
    48,
    69,
    '设置纠错',
    arguments: const [
      KoiNativeArgument._choice(
        '纠错方式（48 为级别）',
        ['48', '49'],
        '48',
        _symbolByte,
      ),
      KoiNativeArgument._integer('纠错参数', 1, 56, '48', _symbolByte),
    ],
    validate: (values) {
      final correction = int.parse(values[1]);
      final valid = values[0] == '48' ? correction >= 48 : correction <= 40;
      if (!valid) {
        throw const FormatException('PDF417 纠错级别应为 48–56，比例应为 1–40');
      }
    },
  ),
  _symbolForm(
    48,
    70,
    '选择标准或截短符号',
    arguments: const [
      KoiNativeArgument._choice('选项', ['0', '1'], '0', _symbolByte),
    ],
  ),
  _symbolForm(
    49,
    65,
    '选择模型',
    trailer: '\x00',
    arguments: const [
      KoiNativeArgument._choice(
        '模型（50 为 Model 2）',
        ['49', '50', '51'],
        '50',
        _symbolByte,
      ),
    ],
  ),
  _symbolForm(
    49,
    67,
    '设置模块大小',
    arguments: const [
      KoiNativeArgument._integer('模块大小', 1, 16, '4', _symbolByte),
    ],
  ),
  _symbolForm(
    49,
    69,
    '设置纠错等级',
    arguments: const [
      KoiNativeArgument._integer(
        '纠错等级（L 到 H 对应 48–51）',
        48,
        51,
        '49',
        _symbolByte,
      ),
    ],
  ),
  _symbolForm(
    50,
    65,
    '选择编码模式',
    arguments: const [
      KoiNativeArgument._integer('模式（50–54 对应 2–6）', 50, 54, '52', _symbolByte),
    ],
  ),
  for (final cn in [51, 52]) ...[
    _symbolForm(cn, 67, '设置模块宽度', arguments: const [_moduleWidth8]),
    _symbolForm(
      cn,
      71,
      '设置 Expanded Stacked 最大宽度',
      arguments: const [_maxSymbolWidth],
      validate: (values) {
        final width = int.parse(values.single);
        if (width > 0 && width < 106) {
          throw const FormatException('最大宽度应为 0 或 106–3952');
        }
      },
    ),
  ],
  _symbolForm(
    52,
    72,
    '选择可读字符字体',
    arguments: const [
      KoiNativeArgument._choice(
        '字体编号',
        ['0', '1', '2', '3', '48', '49', '50', '51', '97', '98'],
        '0',
        _symbolByte,
      ),
    ],
  ),
  _symbolForm(
    53,
    66,
    '设置模式与层数',
    arguments: const [
      KoiNativeArgument._choice(
        '模式（0 为全模式）',
        ['0', '1', '48', '49'],
        '0',
        _symbolByte,
      ),
      KoiNativeArgument._integer('层数（0 为自动）', 0, 32, '0', _symbolByte),
    ],
    validate: (values) {
      final compact = values[0] == '1' || values[0] == '49';
      final layers = int.parse(values[1]);
      if (layers != 0 && (compact ? layers > 4 : layers < 4)) {
        throw const FormatException('Aztec 紧凑模式支持 1–4 层，全模式支持 4–32 层');
      }
    },
  ),
  _symbolForm(53, 67, '设置模块大小', arguments: const [_moduleWidth16]),
  _symbolForm(
    53,
    69,
    '设置纠错级别',
    arguments: const [
      KoiNativeArgument._integer('纠错百分比', 5, 95, '23', _symbolByte),
    ],
  ),
  _symbolForm(
    54,
    66,
    '设置符号形状和尺寸',
    arguments: const [
      KoiNativeArgument._choice(
        '形状（0 为正方形）',
        ['0', '1', '48', '49'],
        '0',
        _symbolByte,
      ),
      KoiNativeArgument._integer('尺寸 d1', 0, 144, '0', _symbolByte),
      KoiNativeArgument._integer('尺寸 d2', 0, 144, '0', _symbolByte),
    ],
    validate: _validateDataMatrixSize,
  ),
  _symbolForm(54, 67, '设置模块大小', arguments: const [_moduleWidth16]),
  for (final (cn, maxBytes) in const [
    (48, 65532),
    (49, 7089),
    (50, 138),
    (53, 3832),
    (54, 3116),
  ])
    _storeSymbol(cn, maxBytes),
  _symbolForm(
    51,
    80,
    '存储符号数据',
    fixed: const [0x30],
    arguments: const [
      KoiNativeArgument._choice('类型编号', ['72', '73', '76'], '72', _symbolByte),
      KoiNativeArgument._hex('数据（十六进制）', '30313233343536373839303132', (
        min: 2,
        max: 255,
      )),
    ],
    validate: (values) =>
        _validateDataBarSymbol(int.parse(values[0]), values[1]),
  ),
  _symbolForm(
    52,
    80,
    '存储组件数据',
    fixed: const [0x30],
    arguments: const [
      KoiNativeArgument._choice('组件（48 为线性）', ['48', '49'], '48', _symbolByte),
      KoiNativeArgument._integer('组件类型', 65, 77, '65', _symbolByte),
      KoiNativeArgument._hex('数据（十六进制）', '30313233343536', (min: 1, max: 2361)),
    ],
    validate: _validateCompositeSymbol,
  ),
  for (final cn in _symbolNames.keys)
    for (final (fn, action) in const [(81, '打印符号'), (82, '查询符号尺寸')])
      _symbolForm(cn, fn, action, fixed: const [0x30]),
];

void _validateDataMatrixSize(List<String> values) {
  const squares = {
    0,
    10,
    12,
    14,
    16,
    18,
    20,
    22,
    24,
    26,
    32,
    36,
    40,
    44,
    48,
    52,
    64,
    72,
    80,
    88,
    96,
    104,
    120,
    132,
    144,
  };
  const rectangles = {
    (8, 0),
    (8, 18),
    (8, 32),
    (12, 0),
    (12, 26),
    (12, 36),
    (16, 0),
    (16, 36),
    (16, 48),
  };
  final square = values[0] == '0' || values[0] == '48';
  final d1 = int.parse(values[1]);
  final d2 = int.parse(values[2]);
  if (square
      ? d1 != d2 || !squares.contains(d1)
      : !rectangles.contains((d1, d2))) {
    throw const FormatException('形状与 DataMatrix 尺寸不匹配');
  }
}

final _digitsHex = RegExp(r'^(?:3[0-9])+$');

void _validateDataBarSymbol(int type, String hex) {
  if (type == 76 || type == 75) {
    if (hex.length > 510 || !_escGs1Data(_decodeHex(hex), expanded: true)) {
      throw const FormatException('GS1 DataBar Expanded 的应用标识符或转义无效');
    }
    return;
  }
  if (hex.length != 26 ||
      !_digitsHex.hasMatch(hex) ||
      type == 73 && !hex.startsWith('30') && !hex.startsWith('31')) {
    throw const FormatException('GS1 DataBar 数据须符合所选码制的 13 位数字要求');
  }
}

void _validateCompositeSymbol(List<String> values) {
  final type = int.parse(values[1]);
  final hex = values[2];
  if (values[0] == '49') {
    if (type > 66) {
      throw const FormatException('二维组件仅支持类型 65 和 66');
    }
    return;
  }
  if (type >= 70 && type <= 76) {
    _validateDataBarSymbol(type, hex);
    return;
  }
  if (type == 77) {
    if (hex.length > 510 || !_escGs1Data(_decodeHex(hex), expanded: false)) {
      throw const FormatException('GS1-128 组件需要 2–255 个有效的 ASCII 字节');
    }
    return;
  }
  const lengths = {65: 7, 66: 12, 67: 11, 68: 6, 69: 11};
  if (hex.length != 2 * lengths[type]! ||
      !_digitsHex.hasMatch(hex) ||
      type == 69 && !hex.startsWith('30')) {
    throw const FormatException('数据不符合所选线性组件的数字要求');
  }
}
