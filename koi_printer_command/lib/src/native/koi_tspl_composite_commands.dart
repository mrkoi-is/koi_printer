part of 'koi_native_commands.dart';

const _tsplSmallNumber = KoiNativeArgument._integer('条码模块宽度（点）', 1, 65535, '2');
final _tsplTlcCharacters = RegExp(r'^[0-9A-Za-z]+(?:,[0-9A-Za-z]+)*$');
final _tsplPostalCharacters = RegExp(r'^[0-9A-Z]{1,6}$');

KoiNativeCommand _tsplPdf417({bool binary = false}) => KoiNativeCommand._(
  KoiCommandProtocol.tspl,
  binary ? 'PDF417 <bytes>' : 'PDF417',
  '在指定区域绘制 PDF417',
  [
    ..._tsplImagePosition,
    const KoiNativeArgument._integer('区域宽度（点）', 1, 65535, '400'),
    const KoiNativeArgument._integer('区域高度（点）', 1, 65535, '200'),
    const KoiNativeArgument._choice('逆时针旋转角度', ['0', '90', '180', '270'], '0'),
    const KoiNativeArgument._choice('压缩方式（0 自动、1 字节）', ['0', '1'], '0'),
    const KoiNativeArgument._integer('纠错级别', 0, 8, '2'),
    const KoiNativeArgument._choice('在区域中居中', ['0', '1'], '0'),
    const KoiNativeArgument._integer('可读文字 X（点）', 0, 65535, '0'),
    const KoiNativeArgument._integer('可读文字 Y（点）', 0, 65535, '0'),
    const KoiNativeArgument._integer('可读文字每行字数（0 关闭）', 0, 2048, '0'),
    const KoiNativeArgument._integer('模块宽度（点）', 2, 9, '2'),
    const KoiNativeArgument._integer('模块高度（点）', 4, 99, '6'),
    const KoiNativeArgument._integer('最多行数', 3, 90, '90'),
    const KoiNativeArgument._integer('最多列数', 1, 30, '30'),
    const KoiNativeArgument._choice('截短符号', ['0', '1'], '0'),
    if (binary)
      const KoiNativeArgument._hex('内容字节（十六进制）', '41 42 43', (
        min: 1,
        max: 2048,
      ))
    else
      const KoiNativeArgument._lines(
        '内容',
        'PDF417 SAMPLE',
        2710,
      ),
  ],
  const [],
  encodeValues: (values) {
    final x = values[0];
    final y = values[1];
    final width = values[2];
    final height = values[3];
    final rotation = values[4];
    final compression = values[5];
    final ecc = values[6];
    final center = values[7];
    final textX = values[8];
    final textY = values[9];
    final textCount = values[10];
    final moduleWidth = values[11];
    final moduleHeight = values[12];
    final rowLimit = values[13];
    final columnLimit = values[14];
    final truncate = values[15];
    final content = values[16];
    final data = binary ? _decodeHex(content) : ascii.encode(content);
    if (data.isEmpty ||
        !koiTsplPdf417Fits(
          data,
          width: int.parse(width),
          height: int.parse(height),
          rotation: int.parse(rotation),
          moduleWidth: int.parse(moduleWidth),
          moduleHeight: int.parse(moduleHeight),
          rowLimit: int.parse(rowLimit),
          columnLimit: int.parse(columnLimit),
          truncate: truncate == '1',
          errorLevel: int.parse(ecc),
          forceBinary: compression == '1',
        )) {
      throw const FormatException('PDF417 数据及纠错码超出区域或指定行列的容量');
    }
    return koiTsplLabelLine(
      'PDF417',
      [
        x,
        y,
        width,
        height,
        rotation,
        'P$compression',
        'E$ecc',
        'M$center',
        if (textCount != '0') ...['U$textX', textY, textCount],
        'W$moduleWidth',
        'H$moduleHeight',
        'R$rowLimit',
        'C$columnLimit',
        'T$truncate',
        if (binary) 'L${data.length}',
      ],
      data,
      counted: binary,
    );
  },
);

KoiNativeCommand _tsplMaxiCode({
  bool structured = false,
  bool binary = false,
}) => KoiNativeCommand._(
  KoiCommandProtocol.tspl,
  switch ((structured, binary)) {
    (true, _) => 'MAXICODE <postal>',
    (_, true) => 'MAXICODE <bytes>',
    _ => 'MAXICODE',
  },
  '绘制 MaxiCode',
  [
    ..._tsplImagePosition,
    if (structured) ...const [
      KoiNativeArgument._choice('字段模式', ['2', '3'], '2'),
      KoiNativeArgument._integer('服务类别', 0, 999, '300'),
      KoiNativeArgument._integer('国家代码', 0, 999, '840'),
      KoiNativeArgument._text(
        '邮编（美国 ZIP+4 用连字符）',
        '06810-7317',
        _ArgumentWire.text,
        10,
      ),
    ] else if (binary)
      const KoiNativeArgument._choice('字段模式', ['4', '5'], '4')
    else
      const KoiNativeArgument._choice('字段模式（6 仅支持旧 TSPL）', [
        '4',
        '5',
        '6',
      ], '4'),
    if (binary)
      const KoiNativeArgument._hex('内容字节（十六进制）', '41 42 43', (min: 1, max: 138))
    else
      const KoiNativeArgument._lines(
        '内容',
        'MAXICODE SAMPLE',
        138,
      ),
  ],
  const [],
  encodeValues: (values) {
    final data = binary ? _decodeHex(values.last) : ascii.encode(values.last);
    if (data.isEmpty) throw const FormatException('MaxiCode 需要输入数据');
    final fields = values.take(3).toList();
    if (structured) {
      final country = values[4];
      final postal = values[5];
      fields.addAll([values[3].padLeft(3, '0'), country.padLeft(3, '0')]);
      if (country == '840') {
        final zip = postal.split('-');
        if (values[2] != '2' ||
            zip.length != 2 ||
            zip[0].length != 5 ||
            zip[1].length != 4 ||
            !zip.every((part) => part.codeUnits.every(_cpclAsciiDigit))) {
          throw const FormatException('美国邮编需要模式 2 及五位 ZIP 加四位扩展码');
        }
        fields.addAll(zip);
      } else {
        if (!_tsplPostalCharacters.hasMatch(postal)) {
          throw const FormatException('邮编须为 1–6 个 ASCII 大写字母或数字');
        }
        fields.add('"$postal"');
      }
    } else if (binary) {
      fields.add('L${data.length}');
    }
    return koiTsplLabelLine('MAXICODE', fields, data, counted: binary);
  },
);

const _tsplRssTypes = [
  'RSS14',
  'RSS14T',
  'RSS14S',
  'RSS14SO',
  'RSSLIM',
  'RSSEXP',
  'UPCA',
  'UPCE',
  'EAN13',
  'EAN8',
  'UCC128CCA',
  'UCC128CCC',
];
const _tsplRssNumeric = {
  'RSS14': 14,
  'RSS14T': 14,
  'RSS14S': 14,
  'RSS14SO': 14,
  'RSSLIM': 14,
  'UPCA': 12,
  'UPCE': 12,
  'EAN13': 13,
  'EAN8': 8,
};

// TSC pp. 107–110 specify four compression patterns for a 12-digit
// source. Keep the printer's short-input form (e.g. "000" on p. 108).
bool _tsplRssUpceValid(String digits) {
  if (digits.length != 12) return true;
  if (!digits.startsWith('00')) return false;
  return (digits.codeUnitAt(4) <= 0x32 && digits.startsWith('0000', 5)) ||
      digits.startsWith('00000', 5) ||
      digits.startsWith('00000', 6) ||
      (digits.startsWith('0000', 7) && digits.codeUnitAt(11) >= 0x35);
}

KoiNativeCommand _tsplRss([String? type]) => KoiNativeCommand._(
  KoiCommandProtocol.tspl,
  type == null ? 'RSS' : 'RSS $type',
  '绘制 GS1 DataBar 或复合条码',
  [
    ..._tsplImagePosition,
    if (type == null)
      const KoiNativeArgument._choice('码制', _tsplRssTypes, 'RSS14'),
    _tsplRotation,
    _tsplQrWidth,
    const KoiNativeArgument._integer('分隔行模块高度', 1, 2, '2'),
    if (type == null || type == 'RSSEXP')
      const KoiNativeArgument._integer('扩展段宽（偶数）', 2, 22, '22'),
    if (type == null || type.startsWith('UCC128'))
      const KoiNativeArgument._integer('UCC/EAN-128 高度（点）', 1, 500, '25'),
    KoiNativeArgument._text(
      '线性数据或 线性数据|二维数据',
      type == 'UPCE' ? '001200000456|ABCDEFG' : '1234567|ABCDEFG',
      _ArgumentWire.text,
      8191,
    ),
  ],
  const [],
  encodeValues: (values) {
    final selected = type ?? values[2];
    final offset = type == null ? 3 : 2;
    final content = values.last;
    final separator = content.indexOf('|');
    final linear = separator == -1 ? content : content.substring(0, separator);
    final maximum = _tsplRssNumeric[selected];
    if (linear.isEmpty ||
        separator == content.length - 1 ||
        (maximum != null &&
            (linear.length > maximum ||
                !linear.codeUnits.every(_cpclAsciiDigit)))) {
      throw FormatException('RSS $selected 的线性数据长度或字符无效');
    }
    if (selected == 'UPCE' && !_tsplRssUpceValid(linear)) {
      throw const FormatException('RSS UPCE 的 12 位线性数据不符合压缩规则');
    }
    if (selected == 'RSSEXP' && int.parse(values[offset + 3]).isOdd) {
      throw const FormatException('RSS Expanded 的段宽必须为 2–22 内的偶数');
    }
    return koiTsplLabelLine('RSS', [
      values[0],
      values[1],
      '"$selected"',
      ...values.skip(offset).take(3),
      if (selected == 'RSSEXP') values[offset + 3],
      if (selected.startsWith('UCC128'))
        values[offset + (type == null ? 4 : 3)],
    ], ascii.encode(content));
  },
);

final _tsplCompositeCommands = <KoiNativeCommand>[
  _tsplPdf417(),
  _tsplPdf417(binary: true),
  _tsplMaxiCode(),
  _tsplMaxiCode(structured: true),
  _tsplMaxiCode(binary: true),
  _tsplRss(),
  for (final type in _tsplRssTypes) _tsplRss(type),
  KoiNativeCommand._(
    KoiCommandProtocol.tspl,
    'TLC39',
    '绘制 TLC39 复合条码',
    const [
      ..._tsplImagePosition,
      _tsplRotation,
      KoiNativeArgument._integer('Code 39 高度（点）', 1, 65535, '40'),
      KoiNativeArgument._integer('Code 39 窄条宽度（点）', 1, 65535, '2'),
      KoiNativeArgument._integer('Code 39 宽条宽度（点）', 1, 65535, '4'),
      _tsplSmallNumber,
      KoiNativeArgument._integer('MicroPDF417 模块高度（点）', 1, 65535, '4'),
      KoiNativeArgument._integer('六位 ECI 编号', 0, 999999, '123456'),
      KoiNativeArgument._text(
        '序列号和附加数据',
        'SN00000001,00601,01501',
        _ArgumentWire.text,
      ),
    ],
    const [],
    encodeValues: (values) {
      if (!_tsplTlcCharacters.hasMatch(values.last) ||
          !koiTsplBarWidthValid(
            '39',
            int.parse(values[4]),
            int.parse(values[5]),
          )) {
        throw const FormatException('TLC39 的条宽比例或序列号和附加数据无效');
      }
      return koiTsplLabelLine(
        'TLC39',
        values.sublist(0, 8),
        ascii.encode('${values[8].padLeft(6, '0')},${values.last}'),
      );
    },
  ),
  KoiNativeCommand._(
    KoiCommandProtocol.tspl,
    'CODABLOCK',
    '绘制 Codablock F',
    const [
      ..._tsplImagePosition,
      _tsplRotation,
      KoiNativeArgument._integer('每行高度（模块）', 1, 65535, '8'),
      _tsplSmallNumber,
      _tsplLabelData,
    ],
    const [],
    encodeValues: (values) {
      if (values.last.isEmpty) {
        throw const FormatException('Codablock F 需要输入数据');
      }
      return koiTsplLabelLine(
        'CODABLOCK',
        values.sublist(0, 5),
        ascii.encode(values.last),
      );
    },
  ),
  KoiNativeCommand._(
    KoiCommandProtocol.tspl,
    'MPDF417',
    '绘制 MicroPDF417',
    const [
      ..._tsplImagePosition,
      _tsplRotation,
      KoiNativeArgument._integer('模块宽度（点）', 1, 65535, '1'),
      KoiNativeArgument._integer('模块高度（点）', 1, 65535, '10'),
      KoiNativeArgument._integer('列数（0 为自动）', 0, 4, '0'),
      _tsplLabelData,
    ],
    const [],
    encodeValues: (values) {
      final x = values[0];
      final y = values[1];
      final rotation = values[2];
      final width = values[3];
      final height = values[4];
      final columns = values[5];
      final content = values[6];
      final capacity = const [176, 28, 52, 132, 176][int.parse(columns)];
      // Numeric compaction needs at least one codeword per three characters
      // after rounding down. ECC lowers the actual capacity further.
      if (content.isEmpty || content.length > capacity * 3) {
        throw const FormatException('MicroPDF417 数据为空或超过所选列数的容量');
      }
      return koiTsplLabelLine('MPDF417', [
        x,
        y,
        rotation,
        'W$width',
        'H$height',
        'C$columns',
      ], ascii.encode(content));
    },
  ),
];
