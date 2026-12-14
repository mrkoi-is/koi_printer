part of 'koi_native_commands.dart';

const _escBuzzerFamily = [0x1b, 0x28, 0x41];
const _escBuzzerStop = [0x37, 0x54, 0x40, 0x00];
const _escBmpExample =
    '42 4D 42 00 00 00 00 00 00 00 3E 00 00 00 '
    '28 00 00 00 01 00 00 00 01 00 00 00 01 00 01 00 '
    '00 00 00 00 04 00 00 00 00 00 00 00 00 00 00 00 '
    '02 00 00 00 00 00 00 00 00 00 00 00 FF FF FF 00 '
    '80 00 00 00';

/// Whether the response is a complete Epson buzzer termination acknowledgement.
bool koiIsEscPosBuzzerStopResponse(List<int> bytes) =>
    bytes.length == _escBuzzerStop.length &&
    bytes.indexed.every((entry) => entry.$2 == _escBuzzerStop[entry.$1]);

void _escValidateBitmapFile(List<String> values) {
  final image = _decodeHex(values.last);
  final fields = ByteData.sublistView(image);
  int word(int offset) => fields.getUint16(offset, Endian.little);
  int dword(int offset) => fields.getUint32(offset, Endian.little);
  final pixels = dword(10);
  final header = dword(14);
  if (word(0) != 0x4d42 ||
      image.length != dword(2) ||
      header < 40 ||
      pixels < header + 14 ||
      pixels >= image.length) {
    throw const FormatException('BMP 文件头、像素偏移或文件长度不一致');
  }
  final width = fields.getInt32(18, Endian.little);
  final height = fields.getInt32(22, Endian.little).abs();
  final bits = word(28);
  final compression = dword(30);
  if (word(26) != 1 ||
      width <= 0 ||
      height <= 0 ||
      !const {1, 4, 8, 16, 24, 32}.contains(bits)) {
    throw const FormatException('BMP 图像尺寸、平面或位深无效');
  }
  final available = image.length - pixels;
  final imageBytes = dword(34);
  if (imageBytes > available) throw const FormatException('BMP 像素数据不完整');
  if (compression == 0 || compression == 3 || compression == 6) {
    final stride = ((width * bits + 31) ~/ 32) * 4;
    if (height > available ~/ stride) {
      throw const FormatException('BMP 像素长度不足以容纳所有行');
    }
  }
}

Uint8List _escOldNvImages(List<String> values) {
  final data = _decodeHex(values.single);
  final fields = ByteData.sublistView(data);
  var offset = 0;
  var count = 0;
  while (offset < data.length) {
    if (offset + 4 > data.length || count == 255) {
      throw const FormatException('位图记录头不完整或超过 255 个位图');
    }
    final horizontal = fields.getUint16(offset, Endian.little);
    final vertical = fields.getUint16(offset + 2, Endian.little);
    if (horizontal == 0 || horizontal > 1023 || vertical == 0) {
      throw const FormatException('位图横向须为 1–1023 字节，纵向须大于零');
    }
    final next = offset + 4 + horizontal * vertical * 8;
    if (next > data.length) {
      throw const FormatException('位图记录像素数据与宽高不符');
    }
    offset = next;
    count++;
  }
  return (BytesBuilder(copy: false)
        ..add([0x1c, 0x71, count])
        ..add(data))
      .takeBytes();
}

final _escPosOptionalCommands = <KoiNativeCommand>[
  _escControl(
    'DLE DC4 (fn=3)',
    '实时停止蜂鸣（支持返回结束状态的机型）',
    const [0x10, 0x14, 3, 0, 0, 0, 1, 0],
    device: true,
    reply: _fixedReply(KoiNativeReplyFormat.escPosBuzzerStop),
  ),
  _escControl(
    'DLE DC4 <fn=3> <pattern>',
    '按机型配置实时蜂鸣音型',
    const [0x10, 0x14, 3],
    device: true,
    arguments: [
      _escNumber('实时操作 a（按机型）', 1, 255, 1),
      _escNumber('音型编号 n（按机型）', 0, 255, 1),
      _escNumber('重复次数（0 为持续）', 0, 255, 1),
      _escNumber('发声时长 t1（按机型）', 0, 255, 1),
      _escNumber('间隔 t2（按机型）', 0, 255, 1),
    ],
  ),
  _escControl(
    'ESC ( A <fn=48>',
    '按音色和周期蜂鸣',
    _escBuzzerFamily,
    device: true,
    body: const [48],
    arguments: [
      _escNumber('音色编号（48 为停止，按机型）', 48, 58, 49),
      _escNumber('蜂鸣次数（按机型）', 1, 255, 2),
      _escNumber('周期（100 毫秒）', 1, 255, 10),
    ],
  ),
  _escControl(
    'ESC ( A <fn=97>',
    '播放已登记的蜂鸣音型',
    _escBuzzerFamily,
    device: true,
    body: const [97],
    arguments: [
      _escNumber('音型编号', 1, 7, 1),
      _escNumber('蜂鸣次数（0 为持续）', 0, 255, 1),
    ],
  ),
  _escControl(
    'ESC ( A <fn=97> <timed>',
    '按指定发声时长蜂鸣',
    _escBuzzerFamily,
    device: true,
    body: const [97, 100],
    arguments: [
      _escNumber('蜂鸣次数（0 为持续，按机型）', 0, 255, 1),
      _escNumber('发声时间（100 毫秒，按机型）', 1, 50, 2),
      _escNumber('间隔时间（100 毫秒，按机型）', 1, 50, 1),
    ],
  ),
  for (final (function, target) in const [(67, 'NV'), (83, '下载内存')])
    _escControl(
      'GS D <fn=$function>',
      '将 Windows BMP 定义为 $target 图形',
      [0x1d, 0x44, 48, function, 48],
      device: true,
      arguments: [
        ..._graphicsKey,
        _escChoice('色调（48 单色，52 多阶）', ['48', '52']),
        const KoiNativeArgument._hex('完整 BMP 文件（十六进制）', _escBmpExample, (
          min: 55,
          max: 0x7fffffff,
        )),
      ],
      encode: (values) {
        _escValidateBitmapFile(values);
        return (BytesBuilder(copy: false)
              ..add([
                0x1d,
                0x44,
                48,
                function,
                48,
                ...values.take(3).map(int.parse),
                49,
              ])
              ..add(_decodeHex(values.last)))
            .takeBytes();
      },
    ),
  _escControl(
    'FS q',
    '写入一组旧版 NV 位图',
    const [0x1c, 0x71],
    device: true,
    arguments: const [
      KoiNativeArgument._hex(
        '位图记录（横向字节、纵向字节各占两字节，随后是列位图）',
        '01 00 01 00 80 00 00 00 00 00 00 00',
        (min: 12, max: 0x7fffffff),
      ),
    ],
    encode: _escOldNvImages,
  ),
  _escControl(
    'FS q <image>',
    '写入单幅旧版 NV 位图',
    const [0x1c, 0x71, 1],
    device: true,
    arguments: [
      _escWord('横向字节（每字节八点）', 1, 1023, 1),
      _escWord('纵向字节（每字节八点）', 1, 65535, 1),
      const KoiNativeArgument._hex('列位图像素', '80 00 00 00 00 00 00 00', (
        min: 8,
        max: 0x7fffffff,
      )),
    ],
    validate: (values) {
      final expected = int.parse(values[0]) * int.parse(values[1]) * 8;
      if (values.last.length ~/ 2 != expected) {
        throw FormatException('位图记录需要 $expected 字节');
      }
    },
  ),
];
