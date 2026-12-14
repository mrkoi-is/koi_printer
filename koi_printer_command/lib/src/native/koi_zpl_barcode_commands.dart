part of 'koi_native_commands.dart';

const _zplBarHeight = KoiNativeArgument._optionalInteger(
  '条码高度（点）',
  1,
  32000,
  '60',
);
const _zplShortBarHeight = KoiNativeArgument._optionalInteger(
  '条码高度（点）',
  1,
  9999,
  '60',
);
const _zplInterpretation = KoiNativeArgument._choice(
  '打印可读文字',
  _zplOptionalYesNo,
  'Y',
);
const _zplAbove = KoiNativeArgument._choice(
  '将可读文字放在条码上方',
  _zplOptionalYesNo,
  'N',
);
const _zplCheck = KoiNativeArgument._choice('打印校验位', _zplOptionalYesNo, 'N');
const _zplRatio = KoiNativeArgument._decimal(
  '宽窄条比例',
  2,
  3,
  '3.0',
  1,
  _ArgumentWire.optionalNumber,
);
const _zplMagnify = KoiNativeArgument._optionalInteger('模块宽度（点）', 1, 10, '2');

void _validateZplPdf417Fields(List<String> values) {
  final columns = int.tryParse(values[3]);
  final rows = int.tryParse(values[4]);
  if (columns != null && rows != null && columns * rows > 928) {
    throw const FormatException('PDF417 的行列乘积不能超过 928');
  }
}

void _validateZplCodablockFields(List<String> values) {
  final rows = int.tryParse(values[4]);
  if (values[5] != 'A' &&
      (values[2] == 'N' || (rows != null && (rows < 2 || rows > 4)))) {
    throw const FormatException('CODABLOCK E 或 F 需要校验和，且固定行数须在 2–4 之间');
  }
}

const _zplDataMatrixSquare = {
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
const _zplDataMatrixRectangle = {
  (18, 8),
  (32, 8),
  (26, 12),
  (36, 12),
  (36, 16),
  (48, 16),
};

void _validateZplDataMatrixFields(List<String> values) {
  final columns = int.tryParse(values[3]) ?? 0;
  final rows = int.tryParse(values[4]) ?? 0;
  final rectangular = values[7] == '2';
  if (values[2] == '200') {
    final symbols = rectangular
        ? _zplDataMatrixRectangle
        : _zplDataMatrixSquare.map((size) => (size, size));
    if (!symbols.any(
      (size) =>
          (columns == 0 || columns == size.$1) &&
          (rows == 0 || rows == size.$2),
    )) {
      throw const FormatException('ECC 200 的行列数须对应所选形状的有效尺寸');
    }
  } else if (rectangular ||
      [
        columns,
        rows,
      ].any((size) => size != 0 && (size < 9 || size > 49 || size.isEven))) {
    throw const FormatException('ECC 0–140 须使用正方形，固定行列数须为 9–49 的奇数');
  }
}

Uint8List _encodeZplDataMatrix(List<String> values, KoiZplSyntax syntax) {
  final escape = values[6];
  final command = '${syntax._format}BX';
  // The examples on p. 146 use the firmware default, including ECC 200.
  if (escape.isEmpty) {
    return ascii.encode(
      '$command${syntax._parameters(values, trimTrailingEmpty: true)}',
    );
  }
  final byte = escape.codeUnitAt(0);
  if (byte == syntax.formatPrefix ||
      byte == syntax.delimiter ||
      (byte == syntax.controlPrefix && escape != '~')) {
    throw const FormatException('Data Matrix 转义符须为一个非字段分隔的 ASCII 字符');
  }
  final beforeEscape = syntax._parameters(values.sublist(0, 6));
  final aspect = values[7];
  syntax._validateParameter(aspect);
  final suffix = aspect.isEmpty ? '' : '${syntax._separator}$aspect';
  return ascii.encode(
    '$command$beforeEscape${syntax._separator}$escape$suffix',
  );
}

final _zplBarcodeCommands = <KoiNativeCommand>[
  KoiNativeCommand._(
    KoiCommandProtocol.zpl,
    '^FD <Code 93>',
    '写入 Code 93 全 ASCII 字段数据',
    const [
      KoiNativeArgument._hex('ASCII 字节（十六进制）', '41 61 3F', (min: 1, max: 3072)),
    ],
    const [],
    encodeZplValues: (values, syntax) {
      final data = koiZplCode93Data(latin1.decode(_decodeHex(values.single)));
      if (data.length > 3072) {
        throw const FormatException('Code 93 的转义字段超过 3072 字节');
      }
      return ascii.encode(
        '${syntax._enableFieldHex}${syntax._format}FD'
        '${syntax._escapeField(data)}',
      );
    },
  ),
  for (final (id, description) in const [
    ('^B5', 'PLANET'),
    ('^B8', 'EAN-8'),
    ('^BE', 'EAN-13'),
    ('^BI', 'Industrial 2 of 5'),
    ('^BJ', 'Standard 2 of 5'),
    ('^BS', 'UPC/EAN 补充条码'),
  ])
    _zplForm(
      id,
      '配置 $description',
      arguments: [
        _zplOrientation,
        if (id == '^B5') _zplShortBarHeight else _zplBarHeight,
        _zplInterpretation,
        _zplAbove,
      ],
    ),
  for (final (id, label) in const [
    ('^B9', 'UPC-E'),
    ('^BA', 'Code 93'),
    ('^BU', 'UPC-A'),
  ])
    _zplForm(
      id,
      '配置 $label',
      arguments: [
        _zplOrientation,
        if (id == '^BU') _zplShortBarHeight else _zplBarHeight,
        _zplInterpretation,
        _zplAbove,
        _zplCheck,
      ],
    ),
  _zplForm(
    '^B1',
    '配置 Code 11',
    arguments: [
      _zplOrientation,
      _zplOptionalSelect('单校验位（N 为双校验位）', _zplYesNo),
      _zplBarHeight,
      _zplInterpretation,
      _zplAbove,
    ],
  ),
  _zplForm(
    '^B2',
    '配置 Interleaved 2 of 5',
    arguments: [
      _zplOrientation,
      _zplBarHeight,
      _zplInterpretation,
      _zplAbove,
      _zplCheck,
    ],
  ),
  _zplForm(
    '^B3',
    '配置 Code 39',
    arguments: [
      _zplOrientation,
      _zplCheck,
      _zplBarHeight,
      _zplInterpretation,
      _zplAbove,
    ],
  ),
  _zplForm(
    '^B4',
    '配置 Code 49',
    arguments: [
      _zplOrientation,
      _zplBarHeight,
      _zplOptionalSelect('可读文字位置', ['N', 'A', 'B']),
      _zplOptionalSelect('起始模式', ['A', '0', '1', '2', '3', '4', '5']),
    ],
  ),
  _zplForm(
    '^B7',
    '配置 PDF417',
    arguments: [
      _zplOrientation,
      _zplOptionalInteger('行高（点）', 1, 32000, 6),
      _zplOptionalInteger('纠错等级', 0, 8, 2),
      _zplSelect('固定列数（留空自动）', ['', for (var n = 1; n <= 30; n++) '$n']),
      _zplSelect('固定行数（留空自动）', ['', for (var n = 3; n <= 90; n++) '$n']),
      _zplOptionalSelect('截断右侧行指示符', _zplYesNo),
    ],
    validate: _validateZplPdf417Fields,
  ),
  _zplForm(
    '^BB',
    '配置 CODABLOCK',
    arguments: [
      _zplOrientation,
      _zplOptionalInteger('行高倍数', 2, 32000, 8),
      _zplOptionalSelect('校验和', _zplYesNo, 'Y'),
      _zplSelect('每行字符数（留空自动）', ['', for (var n = 2; n <= 62; n++) '$n']),
      _zplSelect('固定行数（留空自动）', ['', for (var n = 1; n <= 22; n++) '$n']),
      _zplOptionalSelect('编码模式', ['F', 'A', 'E']),
    ],
    validate: _validateZplCodablockFields,
  ),
  _zplForm(
    '^BC',
    '配置 Code 128',
    arguments: [
      _zplOrientation,
      _zplBarHeight,
      _zplInterpretation,
      _zplAbove,
      _zplOptionalSelect('UCC 校验位', _zplYesNo),
      _zplOptionalSelect('编码模式', ['N', 'U', 'A', 'D']),
    ],
  ),
  _zplForm(
    '^BD',
    '配置 MaxiCode',
    arguments: [
      _zplOptionalInteger('编码模式', 2, 6, 4),
      _zplOptionalInteger('分段编号', 1, 8, 1),
      _zplOptionalInteger('分段总数', 1, 8, 1),
    ],
    validate: (values) {
      if ((int.tryParse(values[1]) ?? 1) > (int.tryParse(values[2]) ?? 1)) {
        throw const FormatException('分段编号不能超过分段总数');
      }
    },
  ),
  _zplForm(
    '^BF',
    '配置 MicroPDF417',
    arguments: [
      _zplOrientation,
      _zplOptionalInteger('行高（点）', 1, 9999, 10),
      _zplOptionalInteger('编码模式', 0, 33, 0),
    ],
  ),
  _zplForm(
    '^BK',
    '配置 ANSI Codabar',
    arguments: [
      _zplOrientation,
      _zplOptionalSelect('校验位', ['N']),
      _zplBarHeight,
      _zplInterpretation,
      _zplAbove,
      _zplOptionalSelect('起始字符', ['A', 'B', 'C', 'D']),
      _zplOptionalSelect('终止字符', ['A', 'B', 'C', 'D']),
    ],
  ),
  _zplForm(
    '^BL',
    '配置 LOGMARS',
    arguments: [_zplOrientation, _zplBarHeight, _zplAbove],
  ),
  _zplForm(
    '^BM',
    '配置 MSI',
    arguments: [
      _zplOrientation,
      _zplOptionalSelect('校验组合', ['A', 'B', 'C', 'D']),
      _zplBarHeight,
      _zplInterpretation,
      _zplAbove,
      _zplOptionalSelect('显示校验位', _zplYesNo),
    ],
  ),
  for (final id in const ['^B0', '^BO'])
    _zplForm(
      id,
      '配置 Aztec Code',
      arguments: [
        _zplOrientation,
        _zplMagnify,
        _zplSelect('扩展通道 ECIC', _zplOptionalYesNo),
        _zplOptionalSelect('纠错率或符号层数', [
          '0',
          for (var n = 1; n <= 99; n++) n.toString().padLeft(2, '0'),
          for (var n = 101; n <= 104; n++) '$n',
          for (var n = 201; n <= 232; n++) '$n',
          '300',
        ]),
        _zplSelect('扫码器初始化符号', _zplOptionalYesNo),
        _zplOptionalInteger('结构追加符号数', 1, 26, 1),
        const KoiNativeArgument._text(
          '结构追加标识（可空）',
          '',
          _ArgumentWire.zplOptionalText,
          24,
        ),
      ],
      validate: (values) {
        if (values.last.contains(',') ||
            values.last.contains('^') ||
            values.last.contains('~')) {
          throw const FormatException('Aztec 标识不能包含 ZPL 分隔符');
        }
      },
    ),
  _zplForm(
    '^BP',
    '配置 Plessey',
    arguments: [
      _zplOrientation,
      _zplCheck,
      _zplBarHeight,
      _zplInterpretation,
      _zplAbove,
    ],
  ),
  _zplForm(
    '^BQ',
    '配置 QR Code',
    arguments: [
      _zplOptionalSelect('原生方向', ['N']),
      _zplOptionalSelect('QR 模型', ['2', '1']),
      _zplOptionalInteger('模块宽度（点）', 1, 100, 3),
      _zplOptionalSelect('纠错等级', ['Q', 'H', 'M', 'L']),
      _zplOptionalInteger('掩码', 0, 7, 7),
    ],
  ),
  _zplForm(
    '^BR',
    '配置 GS1 DataBar 与复合条码',
    arguments: [
      _zplOrientation,
      _zplOptionalInteger('码制编号', 1, 12, 1),
      _zplMagnify,
      _zplOptionalInteger('分隔条高度（点）', 1, 2, 1),
      _zplBarHeight,
      _zplOptionalSelect('每行分段数', [
        for (var n = 2; n <= 22; n += 2) '$n',
      ], '22'),
    ],
  ),
  _zplForm(
    '^BT',
    '配置 TLC39',
    arguments: [
      _zplOrientation,
      _zplOptionalInteger('Code 39 窄条宽度（点）', 1, 10, 2),
      _zplRatio,
      _zplOptionalInteger('Code 39 高度（点）', 1, 9999, 40),
      _zplOptionalInteger('MicroPDF417 窄条宽度（点）', 1, 10, 2),
      _zplOptionalInteger('MicroPDF417 行高（点）', 1, 255, 4),
    ],
  ),
  _zplForm(
    '^BX',
    '配置 Data Matrix',
    arguments: [
      _zplSelect('方向（留空沿用 ^FW）', ['N', 'R', 'I', 'B', '']),
      const KoiNativeArgument._optionalInteger('模块宽度（0 为自动）', 0, 32000, '3'),
      _zplSelect('纠错级别（留空使用 0）', ['200', '0', '50', '80', '100', '140', '']),
      const KoiNativeArgument._optionalInteger('固定列数（0 为自动）', 0, 144, '0'),
      const KoiNativeArgument._optionalInteger('固定行数（0 为自动）', 0, 144, '0'),
      const KoiNativeArgument._optionalInteger('旧式格式编号（留空使用 6）', 0, 6, '6'),
      const KoiNativeArgument._text(
        'ECC 200 转义字符',
        '_',
        _ArgumentWire.zplOptionalText,
        1,
      ),
      _zplSelect('符号形状（留空使用正方形）', ['1', '2', '']),
    ],
    validate: _validateZplDataMatrixFields,
    encode: _encodeZplDataMatrix,
  ),
  _zplForm(
    '^BY',
    '设置条码尺寸的默认值',
    arguments: [
      _zplMagnify,
      _zplRatio,
      _zplBarHeight,
    ],
  ),
  _zplForm(
    '^BZ',
    '配置邮政条码',
    arguments: [
      _zplOrientation,
      _zplBarHeight,
      _zplInterpretation,
      _zplAbove,
      _zplOptionalSelect('邮政码制', ['0', '1', '3']),
    ],
  ),
];
