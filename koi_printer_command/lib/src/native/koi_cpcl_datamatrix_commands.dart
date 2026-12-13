part of 'koi_native_commands.dart';

const _cpclDataMatrixCodewords = {
  10: 3,
  12: 5,
  14: 8,
  16: 12,
  18: 18,
  20: 22,
  22: 30,
  24: 36,
  26: 44,
  32: 62,
  36: 86,
  40: 114,
  48: 174,
  52: 204,
  64: 280,
  72: 368,
  80: 456,
  88: 576,
  96: 696,
  104: 816,
  120: 1050,
  132: 1304,
  144: 1558,
};
const _cpclLegacyMatrixCapacity = {
  '0': (596, 413, 271),
  '50': (457, 305, 200),
  '80': (402, 268, 176),
  '100': (300, 200, 131),
  '140': (144, 96, 63),
};
final _cpclLegacyMatrixAlphabet = {
  '1': RegExp(r'^[0-9 ]+$'),
  '2': RegExp(r'^[A-Z ]+$'),
  '3': RegExp(r'^[0-9A-Z .,/\-]+$'),
  '4': RegExp(r'^[0-9A-Z ]+$'),
};
const _cpclDataMatrixEnd = 'ENDDATAMATRIX';

int _cpclMatrixEscapedNumber(List<int> bytes, int start, int length) {
  if (start + length > bytes.length) {
    throw const FormatException('Data Matrix 转义缺少完整的数字参数');
  }
  var value = 0;
  for (var index = start; index < start + length; index++) {
    final byte = bytes[index];
    if (!_cpclAsciiDigit(byte)) {
      throw const FormatException('Data Matrix 转义参数须为 ASCII 数字');
    }
    value = value * 10 + byte - 0x30;
  }
  return value;
}

void _validateCpclMatrixAppend(List<int> bytes, int start) {
  final sequence = _cpclMatrixEscapedNumber(bytes, start, 3);
  final first = _cpclMatrixEscapedNumber(bytes, start + 3, 3);
  final second = _cpclMatrixEscapedNumber(bytes, start + 6, 3);
  final count = 17 - (sequence & 0x0f);
  final index = (sequence >> 4) + 1;
  if (sequence < 1 ||
      sequence > 254 ||
      count > 16 ||
      index > count ||
      first < 1 ||
      first > 254 ||
      second < 1 ||
      second > 254) {
    throw const FormatException('Data Matrix 结构化追加的编号、张数或文件标识无效');
  }
}

void _validateCpclMatrixEcc200(Uint8List data, int escape, int size) {
  final bytes = data.where((byte) => byte != 0x0d && byte != 0x0a).toList();
  final capacity = _cpclDataMatrixCodewords[size == 0 ? 144 : size]!;
  final payload = <int>[];
  var prefixWords = 0;
  for (var index = 0; index < bytes.length; index++) {
    if (bytes[index] != escape) {
      payload.add(bytes[index]);
      continue;
    }
    final atStart = index == 0;
    if (++index == bytes.length) {
      throw const FormatException('Data Matrix 转义缺少代码');
    }
    final code = bytes[index];
    if (code == escape) {
      payload.add(escape);
      continue;
    }
    switch (code) {
      case 0x64: // dnnn
        final value = _cpclMatrixEscapedNumber(bytes, index + 1, 3);
        if (value > 255) {
          throw const FormatException('Data Matrix 字节须在 0–255 内');
        }
        payload.add(value);
        index += 3;
      case 0x31: // FNC1
        payload.add(_dataMatrixFnc1);
      case 0x32 when atStart: // Structured append.
        _validateCpclMatrixAppend(bytes, index + 1);
        prefixWords = 4;
        index += 9;
      case 0x37 when atStart: // Extended channel interpretation.
        final eci = _cpclMatrixEscapedNumber(bytes, index + 1, 6);
        prefixWords = eci <= 126
            ? 2
            : eci <= 16382
            ? 3
            : 4;
        index += 6;
      case 0x33 || 0x35 || 0x36 || 0x38 || 0x39 when atStart:
        prefixWords = 1;
      case >= 0x40 && <= 0x5f: // Low-ASCII control characters.
        payload.add(code - 0x40);
      default:
        throw const FormatException('Data Matrix 转义无效或只能放在数据开头');
    }
  }
  if (!_dataMatrixFits(payload, capacity, prefixWords: prefixWords)) {
    throw const FormatException('Data Matrix 数据超过所选矩阵的容量');
  }
}

void _validateCpclLegacyMatrix(
  Uint8List data,
  String ecc,
  String mode,
  int size,
) {
  final bytes = data.where((byte) => byte != 0x0d && byte != 0x0a).toList();
  final (numeric, text, binary) = _cpclLegacyMatrixCapacity[ecc]!;
  final alphabet = _cpclLegacyMatrixAlphabet[mode];
  if ((alphabet != null && !alphabet.hasMatch(latin1.decode(bytes))) ||
      (mode == '5' && bytes.any((byte) => byte > 0x7f))) {
    throw const FormatException('Data Matrix 数据包含所选编码格式无法表示的字节');
  }
  final maximum = switch (mode) {
    '1' => numeric,
    '4' => text,
    '6' => binary,
    _ => numeric,
  };
  final minimumBits = switch (mode) {
    '1' => 3,
    '2' => 4,
    '3' || '4' => 5,
    '5' => 7,
    _ => 8,
  };
  final dimension = size == 0 ? 49 : size;
  if (bytes.length > maximum ||
      bytes.length * minimumBits > dimension * dimension) {
    throw const FormatException('Data Matrix 数据超过所选矩阵的容量');
  }
}

Uint8List _cpclMatrixLiteralBytes(Uint8List data, int escape) {
  final encoded = BytesBuilder(copy: false);
  for (final byte in data) {
    // Decimal escapes also keep literal terminator lines out of the stream.
    if (escape != 0x64) {
      encoded
        ..addByte(escape)
        ..add(ascii.encode('d${byte.toString().padLeft(3, '0')}'));
    } else if (byte <= 0x1f) {
      encoded
        ..addByte(escape)
        ..addByte(byte + 0x40);
    } else {
      encoded.addByte(byte);
      if (byte == escape) encoded.addByte(byte);
    }
  }
  return encoded.takeBytes();
}

KoiNativeCommand _cpclDataMatrixForm(
  String verb, {
  bool binary = false,
}) => KoiNativeCommand._(
  KoiCommandProtocol.cpcl,
  '$verb DATAMATRIX${binary ? ' <bytes>' : ''}',
  verb.startsWith('V') ? '绘制纵向 Data Matrix' : '绘制横向 Data Matrix',
  [
    ..._cpclSymbolPosition,
    const KoiNativeArgument._optionalInteger('模块宽度（点）', 0, 65535, '6'),
    const KoiNativeArgument._choice('纠错级别', [
      '',
      '0',
      '50',
      '80',
      '100',
      '140',
      '200',
    ], '200'),
    const KoiNativeArgument._optionalInteger('列数（0 为自动）', 0, 144, '0'),
    const KoiNativeArgument._optionalInteger('行数（0 为自动）', 0, 144, '0'),
    const KoiNativeArgument._choice('旧版编码格式', [
      '',
      '1',
      '2',
      '3',
      '4',
      '5',
      '6',
    ], '6'),
    const KoiNativeArgument._hex('ECC 200 转义字符（留空使用下划线）', '5F', (
      min: 0,
      max: 1,
    )),
    if (binary)
      const KoiNativeArgument._hex('条码字节（十六进制）', '00 41 0D 0A', (
        min: 1,
        max: 8191,
      ))
    else
      const KoiNativeArgument._lines(
        '条码数据（支持 ECC 200 转义）',
        'Basic Data Matrix',
        65535,
      ),
  ],
  const [],
  encodeCpclValues: (values, syntax) {
    final x = values[0];
    final y = values[1];
    final scale = values[2];
    final ecc = values[3];
    final columns = values[4];
    final rows = values[5];
    final mode = values[6];
    final escapeHex = values[7];
    final payload = values[8];
    final correction = ecc.isEmpty ? '0' : ecc;
    final modern = correction == '200';
    final columnCount = int.tryParse(columns) ?? 0;
    final rowCount = int.tryParse(rows) ?? 0;
    final size = columnCount == 0 ? rowCount : columnCount;
    if (columnCount != 0 && rowCount != 0 && columnCount != rowCount) {
      throw const FormatException('CPCL Data Matrix 仅支持方形矩阵');
    }
    if (size != 0 &&
        (modern
            ? !_cpclDataMatrixCodewords.containsKey(size)
            : size < 9 || size > 49 || size.isEven)) {
      throw const FormatException('Data Matrix 尺寸不适用于所选纠错级别');
    }
    final escape = escapeHex.isEmpty ? 0x5f : _hexByteAt(escapeHex, 0);
    if (modern && const {0, 9, 10, 13, 32}.contains(escape)) {
      throw const FormatException('Data Matrix 转义字符不能是空字节或空白');
    }
    final raw = binary ? _decodeHex(payload) : _cpclMultilineBytes(payload);
    if (!modern &&
        binary &&
        raw.any((byte) => byte == 0 || byte == 10 || byte == 13)) {
      throw const FormatException('旧版 Data Matrix 无法编码空字节或换行');
    }
    final data = modern && binary ? _cpclMatrixLiteralBytes(raw, escape) : raw;
    _checkCpclSymbolData(data, _cpclDataMatrixEnd);
    if (modern) {
      _validateCpclMatrixEcc200(data, escape, size);
    } else {
      _validateCpclLegacyMatrix(
        data,
        correction,
        mode.isEmpty ? '6' : mode,
        size,
      );
    }
    final heading = [
      '$verb DATAMATRIX $x $y',
      if (scale.isNotEmpty) 'H $scale',
      if (ecc.isNotEmpty) 'S $ecc',
      if (columns.isNotEmpty) 'C $columns',
      if (rows.isNotEmpty) 'R $rows',
      if (modern && escapeHex.isNotEmpty) 'G ${String.fromCharCode(escape)}',
      if (!modern && mode.isNotEmpty) 'F $mode',
    ].join(' ');
    return _cpclSymbolBlock(
      heading,
      data,
      _cpclDataMatrixEnd,
      syntax,
    );
  },
);

final _cpclDataMatrixCommands = <KoiNativeCommand>[
  for (final verb in _cpclSymbolVerbs) ...[
    _cpclDataMatrixForm(verb),
    _cpclDataMatrixForm(verb, binary: true),
  ],
  KoiNativeCommandCatalog._line(
    KoiCommandProtocol.cpcl,
    _cpclDataMatrixEnd,
    '结束 Data Matrix 数据',
  ),
];
