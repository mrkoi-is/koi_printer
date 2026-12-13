part of 'koi_native_commands.dart';

const _cpclPcxExample =
    '0A050101000000000700000048004800000000FFFFFF00000000000000000000'
    '0000000000000000000000000000000000000000000000000000000000000000'
    '0001020001000000000000000000000000000000000000000000000000000000'
    '0000000000000000000000000000000000000000000000000000000000000000'
    'C1FF00';

KoiNativeCommand _cpclLabelBitmap(String id, {required bool binary}) =>
    KoiNativeCommand._(
      KoiCommandProtocol.cpcl,
      id,
      binary ? '绘制原始二进制位图' : '绘制 ASCII 十六进制位图',
      const [
        KoiNativeArgument._integer('每行字节数', 0, 999, '2'),
        KoiNativeArgument._integer('数据行数（点单位）', 0, 65535, '2'),
        ..._cpclSymbolPosition,
        KoiNativeArgument._hex('位图字节（十六进制）', '00 FF 80 01', (
          min: 0,
          max: 999 * 65535,
        )),
      ],
      const [],
      encodeCpclValues: (values, syntax) {
        final width = values[0];
        final height = values[1];
        final x = values[2];
        final y = values[3];
        final hex = values[4];
        if (hex.length ~/ 2 != int.parse(width) * int.parse(height)) {
          throw const FormatException('位图字节数须等于每行字节数与数据行数的乘积');
        }
        final data = binary ? _decodeHex(hex) : ascii.encode(hex.toUpperCase());
        return _cpclBinaryLine('$id $width $height $x $y', data, syntax);
      },
    );

void _validateCpclPcx(Uint8List data) {
  if (data.length < 128 ||
      data[0] != 10 ||
      !const {0, 2, 3, 4, 5}.contains(data[1]) ||
      data[2] != 1 ||
      data[3] != 1 ||
      data[65] != 1) {
    throw const FormatException('须提供单平面双色 RLE PCX 文件');
  }
  final header = ByteData.sublistView(data, 0, 128);
  int word(int offset) => header.getUint16(offset, Endian.little);
  final width = word(8) - word(4) + 1;
  final height = word(10) - word(6) + 1;
  final stride = word(66);
  if (width <= 0 || height <= 0 || stride < (width + 7) ~/ 8) {
    throw const FormatException('PCX 文件的尺寸或每行字节数无效');
  }
  final expected = stride * height;
  var decoded = 0;
  for (var index = 128; index < data.length; index++) {
    final byte = data[index];
    final run = byte >= 0xc0;
    final count = run ? byte & 0x3f : 1;
    if (run && (++index == data.length || count == 0)) {
      throw const FormatException('PCX 文件含有不完整的 RLE 记录');
    }
    decoded += count;
    if (decoded > expected) break;
  }
  if (decoded != expected) {
    throw const FormatException('PCX 位图长度与文件头不符');
  }
}

KoiNativeCommand _cpclPcx(String id) => KoiNativeCommand._(
  KoiCommandProtocol.cpcl,
  id,
  '绘制双色 PCX 文件',
  [
    ..._cpclSymbolPosition,
    if (id == 'PCXMAG') ...const [
      KoiNativeArgument._decimal('横向缩放倍数', 0, 65535, '2', 4),
      KoiNativeArgument._decimal('纵向缩放倍数', 0, 65535, '2', 4),
    ],
    const KoiNativeArgument._hex('完整 PCX 文件（十六进制）', _cpclPcxExample, (
      min: 128,
      max: 0x7fffffff,
    )),
  ],
  const [],
  encodeCpclValues: (values, syntax) {
    final bitmap = _decodeHex(values.last);
    _validateCpclPcx(bitmap);
    final fields = values.take(values.length - 1).join(' ');
    return _cpclBinaryLine('$id $fields', bitmap, syntax);
  },
);

KoiNativeCommand _cpclBatteryIndicator(String id, {bool immediate = false}) =>
    KoiNativeCommand._(
      KoiCommandProtocol.cpcl,
      id,
      '绘制电池电量图标',
      const [
        ..._cpclSymbolPosition,
        KoiNativeArgument._choice('电量图标大小', ['', 'S', 'M', 'L'], 'M'),
        KoiNativeArgument._choice('文字显示方式', ['', 'P', 'DBG'], ''),
      ],
      const [],
      deviceOperation: immediate,
      cpclOpensSession: immediate,
      encodeCpclValues: (values, syntax) {
        final args = values.where((value) => value.isNotEmpty).join(' ');
        return ascii.encode('$id $args${syntax._lineEnding}');
      },
    );

final _cpclGraphicCommands = <KoiNativeCommand>[
  for (final id in const [
    'CG',
    'VCG',
    'COMPRESSED-GRAPHICS',
    'VCOMPRESSED-GRAPHICS',
  ])
    _cpclLabelBitmap(id, binary: true),
  for (final id in const [
    'EG',
    'VEG',
    'EXPANDED-GRAPHICS',
    'VEXPANDED-GRAPHICS',
  ])
    _cpclLabelBitmap(id, binary: false),
  for (final id in const ['PCX', 'PCX90', 'PCX180', 'PCX270', 'PCXMAG'])
    _cpclPcx(id),
  for (final id in const ['BAT-INDICATOR', 'BI']) ...[
    _cpclBatteryIndicator(id),
    _cpclBatteryIndicator('! U1 $id', immediate: true),
  ],
  KoiNativeCommandCatalog._line(
    KoiCommandProtocol.cpcl,
    'PATTERN',
    '设置图形填充图案',
    const [
      KoiNativeArgument._integer('填充图案编号', 0, 106, '100'),
    ],
  ),
  for (final id in const ['IMAGE', '! U1 IMAGE'])
    KoiNativeCommandCatalog._line(
      KoiCommandProtocol.cpcl,
      id,
      '设置打印绘图混合方式',
      const [
        KoiNativeArgument._choice('混合方式', ['OR', 'XOR'], 'OR'),
      ],
      true,
    ),
];
