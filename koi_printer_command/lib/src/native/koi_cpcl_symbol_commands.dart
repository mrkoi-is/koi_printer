part of 'koi_native_commands.dart';

const _cpclSymbolVerbs = ['BARCODE', 'VBARCODE', 'B', 'VB'];
const _cpclSymbolPosition = [
  KoiNativeArgument._decimal('X（当前单位）', 0, 65535, '10', 4),
  KoiNativeArgument._decimal('Y（当前单位）', 0, 65535, '10', 4),
];

final _cpclSymbolCommands = <KoiNativeCommand>[
  for (final verb in _cpclSymbolVerbs) ...[
    _cpclPdf417Form(verb),
    for (final input in _CpclQrInput.values) _cpclQrForm(verb, input),
  ],
  KoiNativeCommandCatalog._line(
    KoiCommandProtocol.cpcl,
    'ENDPDF',
    '结束 PDF417 数据',
  ),
  KoiNativeCommandCatalog._line(KoiCommandProtocol.cpcl, 'ENDQR', '结束二维码数据'),
];

KoiNativeCommand _cpclPdf417Form(String verb) => KoiNativeCommand._(
  KoiCommandProtocol.cpcl,
  '$verb PDF-417',
  verb.startsWith('V') ? '绘制纵向 PDF417' : '绘制横向 PDF417',
  const [
    ..._cpclSymbolPosition,
    KoiNativeArgument._optionalInteger('模块宽度（点）', 0, 65535, '2'),
    KoiNativeArgument._optionalInteger('模块高度（点）', 0, 65535, '6'),
    KoiNativeArgument._optionalInteger('列数', 1, 30, '3'),
    KoiNativeArgument._optionalInteger('行数（0 为自动）', 0, 90, '0'),
    KoiNativeArgument._optionalInteger('纠错级别', 0, 8, '1'),
    KoiNativeArgument._choice('压缩模式（B1 强制使用字节）', ['', 'B0', 'B1'], 'B0'),
    KoiNativeArgument._hex('编码数据（十六进制）', '41 42 43', (min: 1, max: 8191)),
  ],
  const [],
  encodeCpclValues: (values, syntax) => _encodeCpclPdf417(verb, values, syntax),
);

Uint8List _encodeCpclPdf417(
  String verb,
  List<String> values,
  KoiCpclSyntax syntax,
) {
  final x = values[0];
  final y = values[1];
  final width = values[2];
  final height = values[3];
  final columns = values[4];
  final rows = values[5];
  final ecc = values[6];
  final mode = values[7];
  final value = values[8];
  final data = _decodeHex(value);
  _checkCpclSymbolData(data, 'ENDPDF');
  if (!koiCpclPdf417Fits(
    data,
    columns: columns.isEmpty ? 3 : int.parse(columns),
    rows: rows.isEmpty ? 0 : int.parse(rows),
    errorLevel: ecc.isEmpty ? 1 : int.parse(ecc),
    forceBinary: mode == 'B1',
  )) {
    throw const FormatException('PDF417 数据和纠错码字超出了行列容量');
  }
  return _cpclSymbolBlock(
    [
      '$verb PDF-417 $x $y',
      if (width.isNotEmpty) 'XD $width',
      if (height.isNotEmpty) 'YD $height',
      if (columns.isNotEmpty) 'C $columns',
      if (rows.isNotEmpty) 'R $rows',
      if (ecc.isNotEmpty) 'S $ecc',
      if (mode.isNotEmpty) mode,
    ].join(' '),
    data,
    'ENDPDF',
    syntax,
  );
}

enum _CpclQrInput {
  text(
    '',
    'A',
    KoiNativeArgument._text('文本数据（ASCII）', 'SAMPLE', _ArgumentWire.text, 7089),
  ),
  bytes(
    ' BYTES',
    'A',
    KoiNativeArgument._hex('自动识别的原始数据（十六进制）', '41 42 43', (min: 1, max: 7089)),
  ),
  manual(
    ' MANUAL',
    'M',
    KoiNativeArgument._lines(
      '每行一个分段（N 数字、A 字符、B/K 十六进制）',
      'N 012345\nA HELLO\nB 41 FF',
      null,
    ),
  );

  const _CpclQrInput(this.idSuffix, this.wireMode, this.parameter);

  final String idSuffix;
  final String wireMode;
  final KoiNativeArgument parameter;
}

KoiNativeCommand _cpclQrForm(String verb, _CpclQrInput input) =>
    KoiNativeCommand._(
      KoiCommandProtocol.cpcl,
      '$verb QR${input.idSuffix}',
      verb.startsWith('V') ? '绘制纵向二维码' : '绘制横向二维码',
      [
        ..._cpclSymbolPosition,
        const KoiNativeArgument._choice('型号', ['', '1', '2'], '2'),
        const KoiNativeArgument._optionalInteger('模块宽度（点）', 0, 65535, '6'),
        const KoiNativeArgument._choice('纠错级别', ['L', 'M', 'Q', 'H'], 'M'),
        const KoiNativeArgument._choice('掩码（省略为自动）', [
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
          '9',
        ], ''),
        const KoiNativeArgument._integer('当前编号', 1, 16, '1'),
        const KoiNativeArgument._integer('结构化追加总数（1 为单张）', 1, 16, '1'),
        const KoiNativeArgument._hex('结构化追加奇偶值', '00', (min: 1, max: 1)),
        input.parameter,
        if (input != _CpclQrInput.manual)
          const KoiNativeArgument._choice('自动模式标记', ['A', ''], 'A'),
      ],
      const [],
      encodeCpclValues: (values, syntax) =>
          _encodeCpclQr(verb, input, values, syntax),
      allowTrailingExample: input != _CpclQrInput.manual,
    );

Uint8List _encodeCpclQr(
  String verb,
  _CpclQrInput input,
  List<String> values,
  KoiCpclSyntax syntax,
) {
  final x = values[0];
  final y = values[1];
  final model = values[2];
  final width = values[3];
  final ecc = values[4];
  final mask = values[5];
  final index = values[6];
  final total = values[7];
  final parity = values[8];
  final value = values[9];
  final extra = values.sublist(10);
  final mode = extra.singleOrNull ?? input.wireMode;
  final effectiveModel = model.isEmpty ? '2' : model;
  final part = int.parse(index);
  final count = int.parse(total);
  if (part > count || (count == 1 && parity != '00')) {
    throw const FormatException('分段编号和奇偶值必须与结构化追加总数一致');
  }
  final append = count == 1
      ? ''
      : 'D${index.padLeft(2, '0')}${total.padLeft(2, '0')}'
            '${parity.toUpperCase()},';
  final data = switch (input) {
    _CpclQrInput.text => ascii.encode(value),
    _CpclQrInput.bytes => _decodeHex(value),
    _CpclQrInput.manual => _encodeCpclQrSegments(
      value,
      effectiveModel,
      ecc,
      count > 1,
    ),
  };
  _checkCpclSymbolData(data, 'ENDQR');
  if (input != _CpclQrInput.manual &&
      !_cpclQrAutomaticFits(data, effectiveModel, ecc, append: count > 1)) {
    throw const FormatException('二维码自动编码的数据超出容量');
  }
  final end = syntax._lineEnding;
  final header = [
    '$verb QR $x $y',
    if (model.isNotEmpty) 'M $model',
    if (width.isNotEmpty) 'U $width',
  ].join(' ');
  return (BytesBuilder()
        ..add(
          ascii.encode(
            '$header$end'
            '$append$ecc$mask$mode,',
          ),
        )
        ..add(data)
        ..add(ascii.encode('\r\nENDQR\r\n')))
      .takeBytes();
}

final _cpclQrNumeric = RegExp(r'^[0-9]+$');
final _cpclQrAlpha = RegExp(r'^[0-9A-Z $%*+\-./:]+$');
const _cpclQrModel1Capacity = {'N': 1167, 'A': 707, 'B': 486, 'K': 299};
const _cpclQrModel2Codewords = {'L': 2956, 'M': 2334, 'Q': 1666, 'H': 1276};

bool _cpclQrAutomaticFits(
  Uint8List data,
  String model,
  String ecc, {
  required bool append,
}) {
  final capacity = model == '1'
      ? koiQrModel1DataBits(ecc)
      : _cpclQrModel2Codewords[ecc]! * 8;
  final bits = _qrAutomaticBits(
    _cpclQrAutomaticSymbols(data),
    model1: model == '1',
  );
  return bits + (append ? 20 : 0) <= capacity;
}

Iterable<int> _cpclQrAutomaticSymbols(Uint8List data) sync* {
  for (var index = 0; index < data.length; index++) {
    final byte = data[index];
    if ((byte >= 0x80 && byte <= 0xa0) || byte >= 0xe0) {
      if (index + 1 >= data.length ||
          !_cpclQrKanjiPair(byte, data[index + 1])) {
        throw const FormatException(
          'CPCL QR 自动模式遇到无效的 Shift-JIS 字节，请用手动 B 分段编码原始字节',
        );
      }
      yield (byte << 8) | data[++index];
    } else {
      yield byte;
    }
  }
}

// Minimum QR bit cost at the largest version of the selected model. A
// numeric group costs 4/3/3 bits and an alphanumeric pair costs 6/5 bits.
// Keeping the group remainders lets us consider all segment boundaries in
// one pass, including the headers between runs of different symbol types.
int _qrAutomaticBits(Iterable<int> symbols, {bool model1 = false}) {
  const infinity = 1 << 30;
  final numericHeader = model1 ? 16 : 18;
  final alphaHeader = model1 ? 15 : 17;
  final kanjiHeader = model1 ? 14 : 16;
  var numeric0 = infinity;
  var numeric1 = infinity;
  var numeric2 = infinity;
  var alpha0 = infinity;
  var alpha1 = infinity;
  var bytes = infinity;
  var kanji = infinity;
  var best = 0;
  for (final symbol in symbols) {
    if (symbol > 0xff) {
      kanji = 13 + math.min(kanji, best + kanjiHeader);
      best = kanji;
      numeric0 = numeric1 = numeric2 = alpha0 = alpha1 = bytes = infinity;
      continue;
    }
    kanji = infinity;
    bytes = 8 + math.min(bytes, best + 20);
    if (_cpclQrAlpha.hasMatch(String.fromCharCode(symbol))) {
      (alpha0, alpha1) = (
        alpha1 + 5,
        6 + math.min(alpha0, best + alphaHeader),
      );
    } else {
      alpha0 = alpha1 = infinity;
    }
    if (symbol >= 0x30 && symbol <= 0x39) {
      (numeric0, numeric1, numeric2) = (
        numeric2 + 3,
        4 + math.min(numeric0, best + numericHeader),
        numeric1 + 3,
      );
    } else {
      numeric0 = numeric1 = numeric2 = infinity;
    }
    best = [
      numeric0,
      numeric1,
      numeric2,
      alpha0,
      alpha1,
      bytes,
    ].reduce(math.min);
  }
  return best;
}

int _cpclNumericBits(int digits) =>
    digits ~/ 3 * 10 + const [0, 4, 7][digits % 3];

Uint8List _encodeCpclQrSegments(
  String value,
  String model,
  String ecc,
  bool append, {
  int separator = 0x2c,
}) {
  final lines = value.replaceFirst(RegExp(r'\n+$'), '').split('\n');
  if (lines.length > 201) throw const FormatException('二维码最多支持 200 次分段类型切换');
  final result = BytesBuilder();
  var bits = append ? 20 : 0;
  for (final (index, line) in lines.indexed) {
    if (line.length < 3 || line[1] != ' ') {
      throw FormatException('第 ${index + 1} 行需要编码类型、空格和数据');
    }
    final kind = line[0];
    final segment = _cpclQrSegment(kind, line.substring(2));
    if (model == '1' && segment.characters > _cpclQrModel1Capacity[kind]!) {
      throw const FormatException('二维码型号 1 的分段超出容量');
    }
    if (index != 0) result.addByte(separator);
    result.addByte(kind.codeUnitAt(0));
    if (kind == 'B') {
      result.add(ascii.encode(segment.characters.toString().padLeft(4, '0')));
    }
    result.add(segment.bytes);
    bits += segment.bits - (model == '1' && kind != 'B' ? 2 : 0);
  }
  final capacity = model == '1'
      ? koiQrModel1DataBits(ecc)
      : _cpclQrModel2Codewords[ecc]! * 8;
  if (bits > capacity) {
    throw const FormatException('二维码分段超出所选纠错级别的容量');
  }
  return result.takeBytes();
}

({Uint8List bytes, int characters, int bits}) _cpclQrSegment(
  String kind,
  String source,
) {
  switch (kind) {
    case 'N':
      if (!_cpclQrNumeric.hasMatch(source) || source.length > 7089) {
        throw const FormatException('N 分段只接受 1–7089 个数字');
      }
      final digits = source.length;
      return (
        bytes: ascii.encode(source),
        characters: digits,
        bits: 18 + _cpclNumericBits(digits),
      );
    case 'A':
      if (!_cpclQrAlpha.hasMatch(source) || source.length > 4296) {
        throw const FormatException('A 分段需要 QR 字母数字字符，最多 4296 个');
      }
      final characters = source.length;
      return (
        bytes: ascii.encode(source),
        characters: characters,
        bits: 17 + characters ~/ 2 * 11 + characters % 2 * 6,
      );
    case 'B':
      final validated = const KoiNativeArgument._hex('B 分段', '41', (
        min: 1,
        max: 2953,
      )).validate(source);
      final bytes = _decodeHex(validated);
      return (
        bytes: bytes,
        characters: bytes.length,
        bits: 20 + bytes.length * 8,
      );
    case 'K':
      final validated = const KoiNativeArgument._hex('K 分段', '81 40', (
        min: 2,
        max: 3634,
      )).validate(source);
      final bytes = _decodeHex(validated);
      if (!_cpclQrKanji(bytes)) {
        throw const FormatException('K 分段需要有效的双字节 Shift-JIS 字符');
      }
      return (
        bytes: bytes,
        characters: bytes.length ~/ 2,
        bits: 16 + bytes.length ~/ 2 * 13,
      );
    default:
      throw const FormatException('二维码手动分段类型应为 N、A、B 或 K');
  }
}

bool _cpclQrKanji(Uint8List bytes) {
  if (bytes.length.isOdd) return false;
  for (var index = 0; index < bytes.length; index += 2) {
    if (!_cpclQrKanjiPair(bytes[index], bytes[index + 1])) return false;
  }
  return true;
}

bool _cpclQrKanjiPair(int high, int low) {
  final pair = high * 256 + low;
  return low >= 0x40 &&
      low != 0x7f &&
      low <= 0xfc &&
      (pair >= 0x8140 && pair <= 0x9ffc || pair >= 0xe040 && pair <= 0xebbf);
}

Uint8List _cpclSymbolBlock(
  String heading,
  List<int> data,
  String end,
  KoiCpclSyntax syntax, {
  bool fixedEnd = true,
}) {
  final newline = syntax._lineEnding;
  final closing = fixedEnd ? '\r\n' : newline;
  return (BytesBuilder(copy: false)
        ..add(latin1.encode('$heading$newline'))
        ..add(data)
        ..add(ascii.encode('$closing$end$closing')))
      .takeBytes();
}

Uint8List _cpclMultilineBytes(
  String value, [
  KoiCpclSyntax syntax = const KoiCpclSyntax.standard(),
]) => ascii.encode(value.replaceAll('\n', syntax._lineEnding));

Uint8List _cpclBinaryLine(
  String header,
  List<int> payload,
  KoiCpclSyntax syntax,
) =>
    (BytesBuilder(copy: false)
          ..add(ascii.encode('$header '))
          ..add(payload)
          ..add(ascii.encode(syntax._lineEnding)))
        .takeBytes();

void _checkCpclSymbolData(
  Uint8List data,
  String end, {
  bool allowEmpty = false,
  KoiCpclSyntax? syntax,
}) {
  var lines = latin1.decode(data);
  final separator = syntax == null ? '\r\n' : '\n';
  if (syntax != null) {
    lines = lines.replaceAll('\r\n', '\n');
    if (syntax.lineMode == KoiCpclLineMode.cr) {
      lines = lines.replaceAll('\r', '\n');
    }
  }
  if ((!allowEmpty && data.isEmpty) ||
      data.contains(0) ||
      '$separator$lines$separator'.contains('$separator$end$separator')) {
    throw FormatException('条码数据为空或包含空字节、$end 结束序列');
  }
}
