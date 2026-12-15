part of 'koi_native_commands.dart';

const _escUserFamily = [0x1d, 0x28, 0x45];
const _escPaperFamily = [0x1c, 0x28, 0x4c];
const _escUserPageRange = [
  KoiNativeArgument._integer('起始字码', 128, 255, '128', _ArgumentWire.byte),
  KoiNativeArgument._integer('结束字码', 128, 255, '128', _ArgumentWire.byte),
];
final _escDecimalField = RegExp(r'^-?[0-9]+$');
final _escBtHex = RegExp(r'^[0-9A-F]{4,16}$');

Uint8List _escShortFrame(List<int> prefix, List<int> body) =>
    Uint8List.fromList([
      ...prefix,
      ...koiUnsignedLittleEndian(body.length, 2),
      ...body,
    ]);

Uint8List _escUserFrame(int function, List<int> data) =>
    _escShortFrame(_escUserFamily, [function, ...data]);

void _validateEscMemorySwitches(List<String> values) {
  final records = _decodeHex(values.single);
  if (records.length % 9 != 0) {
    throw const FormatException('每组须包含一个开关编号和八个位值');
  }
  for (var offset = 0; offset < records.length; offset += 9) {
    if (records[offset] == 0 ||
        records
            .getRange(offset + 1, offset + 9)
            .any((bit) => bit < 48 || bit > 50)) {
      throw const FormatException('开关编号不能为 0，位值须为 30、31 或 32（十六进制）');
    }
  }
}

void _validateEscUserPageRange(List<String> values) {
  if (int.parse(values[0]) > int.parse(values[1])) {
    throw const FormatException('字码范围的起始值须小于或等于结束值');
  }
}

KoiNativeCommand _escUserPageGlyphs(int function) {
  final column = function == 8;
  return _escSetup(
    function,
    column ? '以列格式定义代码页字模' : '以行格式定义代码页字模',
    arguments: [
      _escChoice('字形尺寸（字体编号）', ['17', '10', '12', '18']),
      ..._escUserPageRange,
      KoiNativeArgument._hex('字模像素（按字码顺序）', '00 ' * 16, (min: 16, max: 6144)),
    ],
    encode: (values) {
      final font = values[0];
      final first = values[1];
      final last = values[2];
      final content = values[3];
      _validateEscUserPageRange([first, last]);
      final (width, height) = switch (font) {
        '10' => (9, 17),
        '12' => (12, 24),
        '17' => (8, 16),
        _ => (10, 24),
      };
      final y = column ? (height + 7) ~/ 8 : (width + 7) ~/ 8;
      final x = column ? width : height;
      final data = _decodeHex(content);
      final count = int.parse(last) - int.parse(first) + 1;
      if (data.length != count * x * y) {
        throw FormatException('所选字码和字形尺寸需要 ${count * x * y} 字节的像素数据');
      }
      final body = BytesBuilder(copy: false)
        ..add([y, int.parse(first), int.parse(last)]);
      for (var index = 0; index < data.length; index += x * y) {
        body
          ..addByte(x)
          ..add(Uint8List.sublistView(data, index, index + x * y));
      }
      return _escUserFrame(function, body.takeBytes());
    },
  );
}

void _validateEscBuzzerPatterns(List<String> values) {
  final records = _decodeHex(values.single);
  if (records.length % 13 != 0) {
    throw const FormatException('每个音型须包含编号及六组声音和时长，共 13 字节');
  }
  for (var start = 0; start < records.length; start += 13) {
    if (records[start] < 1 || records[start] > 5) {
      throw const FormatException('音型编号须为 1 到 5');
    }
    for (var offset = start + 1; offset < start + 13; offset += 2) {
      if (records[offset] > 1 || records[offset + 1] > 100) {
        throw const FormatException('声音须为 0 或 1，时长须为 0 到 100');
      }
    }
  }
}

KoiNativeArgument _escOptionalDimension(String label, String example) =>
    KoiNativeArgument._text('$label（0.1 毫米）', example, _ArgumentWire.text, 5);

void _validateEscLayout(
  List<String> measurements,
  List<(int, int)> ranges,
) {
  for (final (index, value) in measurements.indexed) {
    if (value.isEmpty) continue;
    final number = int.tryParse(value, radix: 10);
    final (minimum, maximum) = ranges[index];
    if (!_escDecimalField.hasMatch(value) ||
        number == null ||
        number < minimum ||
        number > maximum) {
      throw FormatException('第 ${index + 1} 个尺寸须为 $minimum 到 $maximum 的十进制整数');
    }
  }
}

final _escPosUserCommands = <KoiNativeCommand>[
  _escSetup(
    3,
    '按位更改内存开关',
    arguments: [
      _escNumber('内存开关编号（按机型）', 1, 255, 1),
      for (var bit = 8; bit >= 1; bit--)
        _escChoice('位 $bit（50 保持，48 关闭，49 开启）', ['50', '48', '49']),
    ],
  ),
  _escSetup(
    3,
    '在一条指令中更改多组内存开关',
    variant: ' <records>',
    arguments: const [
      KoiNativeArgument._hex(
        '每组 9 字节（开关编号、位 8 至位 1）',
        '01 32 32 32 32 32 32 32 31',
        (min: 9, max: 65529),
      ),
    ],
    validate: _validateEscMemorySwitches,
  ),
  _escSetup(
    4,
    '查询内存开关的八个位',
    reply: _fixedReply(KoiNativeReplyFormat.escPosMemorySwitch),
    arguments: [
      _escNumber('内存开关编号（按机型）', 1, 255, 1),
    ],
  ),
  _escSetup(
    5,
    '写入指定的自定义设置值',
    arguments: [
      _escNumber('设置项编号（按机型）', 1, 255, 5),
      _escWord('设置值（按设置项）', 0, 65535, 0),
    ],
  ),
  _escSetup(
    5,
    '在一条指令内写入多项自定义设置',
    variant: ' <records>',
    arguments: const [
      KoiNativeArgument._hex(
        '每组 3 字节（设置项编号、低位、高位）',
        '05 00 00 06 01 00',
        (min: 3, max: 65532),
      ),
    ],
    validate: (values) {
      final records = _decodeHex(values.single);
      if (records.length % 3 != 0 ||
          records.indexed.any((entry) => entry.$1 % 3 == 0 && entry.$2 == 0)) {
        throw const FormatException('每组须包含非零设置项编号和两字节设置值');
      }
    },
  ),
  _escSetup(
    6,
    '查询自定义设置值',
    reply: KoiEscPosReplyField.customized._select,
    arguments: [
      _escNumber('设置项编号（按机型）', 1, 255, 5),
    ],
  ),
  _escSetup(
    7,
    '在存储区和编辑区之间复制代码页',
    arguments: [
      _escChoice('字体编号', ['12', '10', '17', '18']),
      _escChoice('源区（30 编辑，31 存储，旧版 48/49）', ['49', '48', '31', '30']),
      _escChoice('目标区（30 编辑，31 存储，旧版 48/49）', ['48', '49', '30', '31']),
    ],
    validate: (values) {
      // Epson GS ( E Function 7 lists 30 and 31. Keep existing ASCII
      // selections byte-for-byte, but never combine the two conventions.
      if (values[1] == values[2]) throw const FormatException('源区和目标区须不同');
      if (values[1][0] != values[2][0]) {
        throw const FormatException('源区和目标区须使用同一组编号（30/31 或 48/49）');
      }
    },
  ),
  _escUserPageGlyphs(8),
  _escUserPageGlyphs(9),
  _escSetup(
    10,
    '清除编辑区的指定代码页字模',
    arguments: _escUserPageRange,
    validate: _validateEscUserPageRange,
  ),
  for (final (item, name, values) in const [
    (
      1,
      '波特率（按机型）',
      ['1200', '2400', '4800', '9600', '19200', '38400', '57600', '115200'],
    ),
    (2, '奇偶校验', ['0', '1', '2']),
    (3, '流量控制', ['0', '1']),
    (4, '数据位数', ['7', '8']),
  ])
    _escSetup(
      11,
      '设置串口$name',
      variant: item == 1 ? '' : ' <item=$item>',
      arguments: [
        KoiNativeArgument._choice(
          name,
          values,
          item == 1 ? '19200' : values.first,
        ),
      ],
      encode: (values) =>
          _escUserFrame(11, [item, ...ascii.encode(values.single)]),
    ),
  _escSetup(
    12,
    '查询串口设置',
    reply: KoiEscPosReplyField.serial._select,
    arguments: [
      _escChoice('设置项（1 波特率，2 校验，3 流控，4 数据位）', ['1', '2', '3', '4']),
    ],
  ),
  for (final (item, name, min, max, example) in const [
    (49, '配对密钥', 4, 16, '0000'),
    (65, '设备名称', 1, 31, 'EPSON'),
    (70, 'Bundle Seed ID', 10, 10, 'ABCDEFGHIJ'),
    (73, 'iOS 自动连接', 1, 1, '1'),
  ])
    _escSetup(
      13,
      '设置蓝牙$name',
      variant: item == 49 ? '' : ' <item=$item>',
      arguments: [
        if (item == 73)
          KoiNativeArgument._choice(name, const ['0', '1'], example)
        else
          KoiNativeArgument._text(name, example, _ArgumentWire.text, max),
      ],
      encode: (values) {
        final value = values.single;
        if (value.length < min ||
            (item == 49 && !_escBtHex.hasMatch(value)) ||
            ((item == 65 || item == 70) && value.contains('"'))) {
          throw FormatException('蓝牙$name 的长度或内容无效');
        }
        return _escUserFrame(13, [item, ...ascii.encode(value)]);
      },
    ),
  _escSetup(
    13,
    '按原始字符字节设置旧版蓝牙配对密钥或名称',
    variant: ' <legacy bytes>',
    arguments: [
      _escChoice('设置项（49 密钥，65 名称）', ['49', '65']),
      const KoiNativeArgument._hex('原始字符字节', '50 41 53 53', (min: 1, max: 31)),
    ],
    validate: (values) {
      final bytes = _decodeHex(values.last);
      if (bytes.any((byte) => byte < 32) ||
          (values.first == '49' && (bytes.length < 4 || bytes.length > 16))) {
        throw const FormatException('旧版蓝牙字段须为可打印字节，并符合字段长度');
      }
    },
  ),
  _escSetup(
    13,
    '设置旧版蓝牙的 Bundle Seed ID',
    variant: ' <item=70 legacy>',
    arguments: const [
      KoiNativeArgument._text(
        'Bundle Seed ID（旧版）',
        'ABCDEFGHIJ',
        _ArgumentWire.text,
        31,
      ),
    ],
    validate: (values) {
      if (values.single.isEmpty) {
        throw const FormatException('旧版 Bundle Seed ID 至少需要一个字符');
      }
    },
    encode: (values) => _escUserFrame(13, [70, ...ascii.encode(values.single)]),
  ),
  _escSetup(
    14,
    '查询蓝牙接口设置',
    reply: (fields) => fields.single == '65'
        ? KoiEscPosHandshake.bluetoothName
        : KoiEscPosReplyField.bluetooth._select(fields),
    arguments: [
      _escChoice('设置项（48 地址，49 密钥，65 名称，70 ID，73 自动连接）', [
        '48',
        '49',
        '65',
        '70',
        '73',
      ]),
    ],
  ),
  _escSetup(
    15,
    '设置 USB 类或 IEEE1284 标识回传',
    arguments: [
      _escChoice('设置项（1 USB 类，32 IEEE1284 标识）', ['1', '32']),
      _escChoice('选项（按设置项）', _escAsciiBinary),
    ],
  ),
  _escSetup(
    16,
    '查询 USB 接口设置',
    reply: KoiEscPosReplyField.usb._select,
    arguments: [
      _escChoice('设置项（1 USB 类，32 IEEE1284 标识）', ['1', '32']),
    ],
  ),
  _escSetup(
    49,
    '将纸张布局写入设备存储',
    arguments: [
      const KoiNativeArgument._choice('布局基准（空值保持，48 无，49 黑标，64 标签）', [
        '',
        '48',
        '49',
        '64',
      ], '49'),
      _escOptionalDimension('重复间距', '400'),
      _escOptionalDimension('标记或间隙长度', '30'),
      _escOptionalDimension('起印偏移', '40'),
      _escOptionalDimension('切纸偏移', '380'),
      _escOptionalDimension('打印区域长度', '300'),
      _escOptionalDimension('左边距', '50'),
      _escOptionalDimension('打印区域宽度', '500'),
    ],
    encode: (values) {
      _validateEscLayout(values.sublist(1), const [
        (135, 3000),
        (25, 100),
        (0, 3000),
        (0, 3000),
        (38, 3000),
        (27, 507),
        (240, 720),
      ]);
      final encoded = ascii.encode('${values.join(';')};');
      if (encoded.length > 35) throw const FormatException('纸张布局数据超过长度上限');
      return _escUserFrame(49, encoded);
    },
  ),
  _escSetup(
    51,
    '设置无底纸标签的浓度或切纸停位',
    arguments: [
      const KoiNativeArgument._choice('浓度等级（空值保持）', [
        '',
        '1',
        '2',
        '3',
        '4',
        '5',
        '6',
      ], '6'),
      _escChoice('切纸停位（空值保持）', ['', 'Arbitrary', 'Specified']),
    ],
    encode: (values) {
      final density = values[0];
      final position = values[1];
      if (density.isEmpty && position.isEmpty) {
        throw const FormatException('至少指定一项介质设置');
      }
      final data = jsonEncode({
        'LinerFreeLabel': {
          if (density.isNotEmpty) 'DensityLevel': 'Level $density',
          if (position.isNotEmpty) 'StopPosition': position,
        },
      });
      return _escUserFrame(51, ascii.encode(data));
    },
  ),
  _escSetup(
    52,
    '查询无底纸标签控制设置',
    reply: _fixedReply(KoiEscPosHandshake.mediaSettings),
    arguments: [
      _escNumber('查询参数 m（按机型）', 0, 255, 0),
    ],
    suffix: 'LinerFreeLabel\x00',
  ),
  _escSetup(
    99,
    '写入设备内置蜂鸣音型',
    arguments: const [
      KoiNativeArgument._hex(
        '每组 13 字节（音型编号和六对声音/时长）',
        '01 00 02 01 0A 00 00 00 00 00 00 00 00',
        (min: 13, max: 65533),
      ),
    ],
    validate: _validateEscBuzzerPatterns,
  ),
  for (final (function, name) in const [
    (1, '保存当前打印设置'),
    (2, '从存储区读取打印设置'),
    (3, '设置初始化时加载的配置'),
  ]) ...[
    for (final asciiFunction in const [false, true])
      _escControl(
        'GS ( M <fn=${function + (asciiFunction ? 48 : 0)}>',
        name,
        const [0x1d, 0x28, 0x4d],
        device: true,
        body: [function + (asciiFunction ? 48 : 0)],
        arguments: [_escNumber('存储区编号（按机型）', function == 1 ? 1 : 0, 255, 1)],
      ),
  ],
  _escControl(
    'FS ( L <fn=33>',
    '配置标签或黑标纸布局',
    _escPaperFamily,
    device: true,
    arguments: [
      _escChoice('布局基准（0 无，1 间隙，2 标签黑标，3 小票黑标）', ['0', '1', '2', '3']),
      _escOptionalDimension('参考点间距', '0'),
      _escOptionalDimension('起印偏移', '0'),
      _escOptionalDimension('切纸偏移', '0'),
      _escOptionalDimension('可打印长度修正', '0'),
      _escOptionalDimension('剥离或退纸偏移', '0'),
      _escOptionalDimension('纸宽', '580'),
    ],
    encode: (values) {
      final dimensions = values.sublist(1);
      _validateEscLayout(dimensions, const [
        (0, 3100),
        (-150, 3000),
        (-290, 50),
        (0, 15),
        (-15, 15),
        (0, 800),
      ]);
      final data = ascii.encode('${values.first}${dimensions.join(';')};');
      if (data.length > 25) throw const FormatException('纸张布局数据超过长度上限');
      return _escShortFrame(_escPaperFamily, [33, ...data]);
    },
  ),
  _escControl(
    'FS ( L <fn=80>',
    '设置纸张布局检测容差',
    _escPaperFamily,
    body: const [80],
    device: true,
    arguments: const [
      KoiNativeArgument._integer('检测容差（0.1 毫米，按机型）', 0, 99, '10'),
    ],
  ),
];

/// Numeric replies from Epson device setup queries.
enum KoiEscPosSettingReplyKind {
  /// Reply to GS ( E function 6.
  customized(0x27, 255, 65535),

  /// Reply to GS ( E function 12.
  serial(0x33, 4, 999999),

  /// Reply to GS ( E function 16.
  usb(0x52, 32, 1);

  const KoiEscPosSettingReplyKind(this._id, this._maxItem, this._maxValue);
  final int _id;
  final int _maxItem;
  final int _maxValue;

  /// Decodes one complete, NUL-terminated setting response.
  ({int item, int value})? tryDecode(List<int> bytes) {
    if (bytes.length < 6 ||
        bytes.length > 13 ||
        bytes[0] != 0x37 ||
        bytes[1] != _id ||
        bytes.last != 0) {
      return null;
    }
    final separator = bytes.indexOf(0x1f, 2);
    if (separator < 3 || separator > 5 || separator >= bytes.length - 2) {
      return null;
    }
    final fields = bytes.sublist(2, bytes.length - 1);
    if (fields.indexed.any(
      (entry) => entry.$1 != separator - 2 && (entry.$2 < 48 || entry.$2 > 57),
    )) {
      return null;
    }
    final item = int.parse(String.fromCharCodes(bytes, 2, separator));
    final value = int.parse(
      String.fromCharCodes(bytes, separator + 1, bytes.length - 1),
    );
    // GS ( E functions 6, 12 and 16 have different decimal field
    // widths. Numeric bounds alone would accept an overlong padded value.
    final width = bytes.length - separator - 2;
    final valid = switch (this) {
      customized => item != 0 && width <= 5,
      // Function 12 describes up to five digits but also references
      // function 11, which explicitly allows the six-digit rate 115200.
      serial =>
        separator == 3 && (width <= 5 || (item == 1 && value == 115200)),
      usb => separator <= 4 && (item == 1 || item == 32) && width == 1,
    };
    return valid && item <= _maxItem && value <= _maxValue
        ? (item: item, value: value)
        : null;
  }
}

/// An eight-bit memory-switch setting sent in response to GS ( E function 4.
int? koiTryDecodeEscPosMemorySwitch(List<int> bytes) {
  if (bytes.length != 11 ||
      bytes[0] != 0x37 ||
      bytes[1] != 0x21 ||
      bytes[10] != 0) {
    return null;
  }
  var mask = 0;
  for (final bit in bytes.getRange(2, 10)) {
    if (bit != 48 && bit != 49) return null;
    mask = mask * 2 + bit - 48;
  }
  return mask;
}
