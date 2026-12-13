part of 'koi_native_commands.dart';

const _tsplMatrixRectangleWords = {
  (8, 18): 5,
  (8, 32): 10,
  (12, 26): 16,
  (12, 36): 22,
  (16, 36): 32,
  (16, 48): 49,
};
const _tsplMatrixSize = [
  KoiNativeArgument._integer('行数（0 为自动）', 0, 144, '0'),
  KoiNativeArgument._integer('列数（0 为自动）', 0, 144, '0'),
];
const _tsplQrEcc = KoiNativeArgument._choice('纠错级别', ['L', 'M', 'Q', 'H'], 'M');
const _tsplQrWidth = KoiNativeArgument._integer('模块宽度（点）', 1, 10, '4');

int? _tsplMatrixWords(String shape, int rows, int columns) {
  if (rows == 0 && columns == 0) {
    return shape == '1' ? 49 : _cpclDataMatrixCodewords[144];
  }
  if (shape == '1') return _tsplMatrixRectangleWords[(rows, columns)];
  if (rows != columns) return null;
  return rows == 44 ? 144 : _cpclDataMatrixCodewords[rows];
}

List<int> _tsplMatrixPayload(List<int> bytes, int escape) {
  final payload = <int>[];
  for (var index = 0; index < bytes.length; index++) {
    final value = bytes[index];
    if (value != escape) {
      payload.add(value);
      continue;
    }
    if (++index == bytes.length) {
      throw const FormatException('DMATRIX 转义符后缺少数据');
    }
    final code = bytes[index];
    if (code == escape) {
      payload.add(escape);
    } else if (code == 0x31) {
      payload.add(_dataMatrixFnc1);
    } else if (code == 0x64) {
      final value = _cpclMatrixEscapedNumber(bytes, index + 1, 3);
      if (value > 255) throw const FormatException('DMATRIX 字节须在 0–255 内');
      payload.add(value);
      index += 3;
    } else if (code >= 0x40 && code <= 0x5f) {
      payload.add(code - 0x40);
    } else {
      throw const FormatException('DMATRIX 转义须为重复转义符、1、dNNN 或 @ 至 _');
    }
  }
  return payload;
}

KoiNativeCommand _tsplDataMatrix({bool binary = false}) => KoiNativeCommand._(
  KoiCommandProtocol.tspl,
  binary ? 'DMATRIX <bytes>' : 'DMATRIX',
  '绘制 ECC200 Data Matrix',
  [
    ..._tsplImagePosition,
    _tsplWidth,
    _tsplHeight,
    KoiNativeArgument._integer('转义字节（0 为省略）', 0, 255, binary ? '126' : '0'),
    const KoiNativeArgument._integer('模块宽度（0 为自动）', 0, 65535, '0'),
    _tsplRotation,
    const KoiNativeArgument._choice('形状（空值使用默认方形）', ['', '0', '1'], ''),
    ..._tsplMatrixSize,
    if (binary)
      const KoiNativeArgument._hex('数据字节（十六进制）', '41 42 43', (
        min: 1,
        max: 3116,
      ))
    else
      _tsplLabelData,
  ],
  const [],
  encodeValues: (values) {
    final x = values[0];
    final y = values[1];
    final width = values[2];
    final height = values[3];
    final escape = values[4];
    final module = values[5];
    final rotation = values[6];
    final shape = values[7];
    final rows = values[8];
    final columns = values[9];
    final payload = values[10];
    final capacity = _tsplMatrixWords(
      shape,
      int.parse(rows),
      int.parse(columns),
    );
    if (capacity == null) throw const FormatException('DMATRIX 在所选形状下无此行列组合');
    final escapeByte = int.parse(escape);
    if (escapeByte != 0 &&
        (escapeByte < 0x21 ||
            escapeByte > 0x7e ||
            escapeByte == 0x22 ||
            escapeByte == 0x31 ||
            escapeByte == 0x64)) {
      throw const FormatException('DMATRIX 转义字节须为无歧义的 ASCII 可见字符');
    }
    final raw = binary ? _decodeHex(payload) : ascii.encode(payload);
    if (binary && escapeByte == 0) {
      throw const FormatException('DMATRIX 原始字节需要一个转义字节');
    }
    final bytes = binary
        ? <int>[
            for (final byte in raw)
              if (byte == escapeByte) ...[
                escapeByte,
                escapeByte,
              ] else if (byte < 0x20 || byte > 0x7e) ...[
                escapeByte,
                0x64,
                ...ascii.encode(byte.toString().padLeft(3, '0')),
              ] else
                byte,
          ]
        : raw;
    if (!_dataMatrixFits(_tsplMatrixPayload(bytes, escapeByte), capacity)) {
      throw const FormatException('DMATRIX 数据为空或超过所选矩阵的容量');
    }
    return koiTsplLabelLine('DMATRIX', [
      x,
      y,
      width,
      height,
      if (escapeByte != 0) 'c$escape',
      if (module != '0') 'x$module',
      if (rotation != '0') 'r$rotation',
      if (shape.isNotEmpty) 'a$shape',
      if (rows != '0') ...[rows, columns],
    ], bytes);
  },
);

KoiNativeCommand _tsplAztec({bool binary = false}) => KoiNativeCommand._(
  KoiCommandProtocol.tspl,
  binary ? 'AZTEC <bytes>' : 'AZTEC',
  '绘制 Aztec 条码',
  [
    ..._tsplImagePosition,
    _tsplRotation,
    const KoiNativeArgument._integer('模块宽度（点）', 1, 20, '6'),
    const KoiNativeArgument._integer('纠错百分比或层数编号', 0, 300, '0'),
    const KoiNativeArgument._choice('识别 ESC 标志', ['0', '1'], '0'),
    const KoiNativeArgument._choice('扫描器菜单符号', ['0', '1'], '0'),
    const KoiNativeArgument._integer('符号数量', 1, 26, '1'),
    const KoiNativeArgument._choice('反白', ['0', '1'], '0'),
    if (binary) _tsplLabelBytes else _tsplLabelData,
  ],
  const [],
  encodeValues: (values) {
    final data = binary ? _decodeHex(values.last) : ascii.encode(values.last);
    if (data.isEmpty) throw const FormatException('Aztec 需要输入数据');
    _validateAztecData(
      data,
      int.parse(values[4]),
      int.parse(values[7]),
      flags: values[5] == '1',
    );
    return koiTsplLabelLine(
      'AZTEC',
      [
        ...values.take(9),
        if (binary) data.length.toString(),
      ],
      data,
      counted: binary,
    );
  },
);

KoiNativeCommand _tsplQrForm(_CpclQrInput input, {required bool counted}) {
  final suffix = switch (input) {
    _CpclQrInput.text => '',
    _CpclQrInput.bytes => ' <bytes>',
    _CpclQrInput.manual => counted ? ' <manual>' : ' <manual quoted>',
  };
  return KoiNativeCommand._(
    KoiCommandProtocol.tspl,
    'QRCODE$suffix',
    '绘制 QR Code',
    [
      ..._tsplImagePosition,
      _tsplQrEcc,
      _tsplQrWidth,
      _tsplRotation,
      const KoiNativeArgument._integer('对齐位置（0 为省略）', 0, 9, '0'),
      const KoiNativeArgument._choice('型号（空值使用 M1）', ['', '1', '2'], ''),
      const KoiNativeArgument._choice('掩码（空值使用默认值）', [
        '',
        '0',
        '1',
        '2',
        '3',
        '4',
        '5',
        '6',
        '7',
        '8',
      ], ''),
      const KoiNativeArgument._integer('最大条码区域（0 为省略）', 0, 65535, '0'),
      if (input == _CpclQrInput.manual && !counted)
        const KoiNativeArgument._lines(
          '每行一个分段（N 数字、A 字符、B/K 十六进制）',
          'N 123456\nA HELLO\nB 41 42',
          null,
        )
      else
        input.parameter,
    ],
    const [],
    encodeValues: (values) {
      final x = values[0];
      final y = values[1];
      final ecc = values[2];
      final width = values[3];
      final rotation = values[4];
      final align = values[5];
      final model = values[6];
      final mask = values[7];
      final area = values[8];
      final content = values[9];
      final version = model.isEmpty ? '1' : model;
      final data = switch (input) {
        _CpclQrInput.text => ascii.encode(content),
        _CpclQrInput.bytes => _decodeHex(content),
        _CpclQrInput.manual => _encodeCpclQrSegments(
          content,
          version,
          ecc,
          false,
          separator: 0x21,
        ),
      };
      if (input != _CpclQrInput.manual) {
        final fits = version == '1'
            ? koiTsplQrModules(data, ecc) != null
            : _qrAutomaticBits(data) <= _cpclQrModel2Codewords[ecc]! * 8;
        if (!fits || data.isEmpty) {
          throw const FormatException('QR Code 数据为空或超过所选型号及纠错级别的容量');
        }
      }
      return koiTsplLabelLine(
        'QRCODE',
        [
          x,
          y,
          ecc,
          width,
          input.wireMode,
          rotation,
          if (align != '0') 'J$align',
          if (model.isNotEmpty) 'M$model',
          if (mask.isNotEmpty) 'S$mask',
          if (area != '0') 'X$area',
          if (counted) 'L${data.length}',
        ],
        data,
        counted: counted,
      );
    },
  );
}

final _tsplMatrixCommands = <KoiNativeCommand>[
  for (final binary in const [false, true]) ...[
    _tsplDataMatrix(binary: binary),
    _tsplAztec(binary: binary),
  ],
  _tsplQrForm(_CpclQrInput.text, counted: false),
  _tsplQrForm(_CpclQrInput.bytes, counted: true),
  _tsplQrForm(_CpclQrInput.manual, counted: false),
  _tsplQrForm(_CpclQrInput.manual, counted: true),
  KoiNativeCommand._(
    KoiCommandProtocol.tspl,
    'RMQR',
    '绘制矩形微型二维码',
    const [
      ..._tsplImagePosition,
      KoiNativeArgument._choice('纠错级别', ['M', 'H'], 'H'),
      KoiNativeArgument._integer('模块宽度（点）', 1, 65535, '6'),
      KoiNativeArgument._integer('符号尺寸编号（0 为自动）', 0, 38, '0'),
      _tsplRotation,
      KoiNativeArgument._text('内容', 'RMQR SAMPLE', _ArgumentWire.text, 361),
    ],
    const [],
    encodeValues: (values) {
      final content = values.last;
      if (content.isEmpty) throw const FormatException('RMQR 需要输入数据');
      return koiTsplLabelLine(
        'RMQR',
        values.sublist(0, 6),
        ascii.encode(content),
      );
    },
  ),
];
