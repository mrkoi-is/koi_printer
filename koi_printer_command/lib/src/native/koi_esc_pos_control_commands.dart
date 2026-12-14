part of 'koi_native_commands.dart';

const _escAligned = ['0', '1', '2', '48', '49', '50'];
const _escBinary = ['0', '1', '48', '49'];
const _escAsciiBinary = ['48', '49'];
const _escScale = ['0', '1', '2', '3', '48', '49', '50', '51'];
const _escMode0To4 = ['0', '1', '2', '3', '4', '48', '49', '50', '51', '52'];
const List<String> _escFonts = [..._escMode0To4, '97', '98'];
const _escColors = ['48', '49', '50', '51'];
const _escByte = KoiNativeArgument._integer(
  '数值',
  0,
  255,
  '0',
  _ArgumentWire.byte,
);
const _escBits = KoiNativeArgument._integer(
  '位掩码',
  0,
  255,
  '0',
  _ArgumentWire.byte,
);
const _escRecordKey = [
  KoiNativeArgument._integer(
    '键码第一字节（ASCII）',
    32,
    126,
    '65',
    _ArgumentWire.byte,
  ),
  KoiNativeArgument._integer(
    '键码第二字节（ASCII）',
    32,
    126,
    '66',
    _ArgumentWire.byte,
  ),
];
const _escTwoByteCharacter = [
  KoiNativeArgument._choice(
    '字符码第一字节',
    ['119', '236', '254'],
    '254',
    _ArgumentWire.byte,
  ),
  KoiNativeArgument._integer('字符码第二字节', 33, 254, '161', _ArgumentWire.byte),
];

KoiNativeArgument _escChoice(String label, List<String> choices) =>
    KoiNativeArgument._choice(
      label,
      choices,
      choices.first,
      _ArgumentWire.byte,
    );

KoiNativeArgument _escNumber(String label, int min, int max, int example) =>
    KoiNativeArgument._integer(
      label,
      min,
      max,
      example.toString(),
      _ArgumentWire.byte,
    );

KoiNativeArgument _escWord(String label, int min, int max, int example) =>
    KoiNativeArgument._integer(
      label,
      min,
      max,
      example.toString(),
      _ArgumentWire.word,
    );

KoiNativeCommand _escControl(
  String id,
  String label,
  List<int> prefix, {
  List<KoiNativeArgument> arguments = const [],
  bool device = false,
  _ReplyBuilder? reply,
  List<int>? body,
  String suffix = '',
  void Function(List<String>)? validate,
  Uint8List Function(List<String>)? encode,
}) => KoiNativeCommand._(
  KoiCommandProtocol.escPos,
  id,
  label,
  arguments,
  prefix,
  deviceOperation: device,
  reply: reply,
  lengthFieldBytes: body == null ? 0 : 2,
  bodyPrefix: body ?? const [],
  suffix: suffix,
  validateValues: validate,
  encodeValues: encode,
);

void _validateEscTabStops(List<String> values) {
  var previous = 0;
  for (final position in _decodeHex(values.single)) {
    if (position <= previous) {
      throw const FormatException('制表位置须从 1 到 255 严格递增');
    }
    previous = position;
  }
}

void _validateEscBitImage(List<String> values) {
  final bytesPerColumn = int.parse(values[0]) >= 32 ? 3 : 1;
  final columns = int.parse(values[1]);
  if (values[2].length ~/ 2 != columns * bytesPerColumn) {
    throw const FormatException('位图字节数须与列数和模式一致');
  }
}

void _validateEscAsciiGlyphs(List<String> values) {
  final heightBytes = int.parse(values[0]);
  final first = int.parse(values[1]);
  final last = int.parse(values[2]);
  if (last < first) {
    throw const FormatException('字模终止字码须大于等于起始字码');
  }
  final glyphs = _decodeHex(values[3]);
  var offset = 0;
  for (var code = first; code <= last; code++) {
    if (offset >= glyphs.length) {
      throw const FormatException('字模数量与字符范围不一致');
    }
    final width = glyphs[offset];
    final maximumWidth = heightBytes == 2 ? 8 : 12;
    if (width > maximumWidth) {
      throw const FormatException('字模宽度超出所选高度支持的范围');
    }
    offset += 1 + width * heightBytes;
  }
  if (offset != glyphs.length) {
    throw const FormatException('字模数据长度与各字符宽高不一致');
  }
}

void _validateEscTwoByteCharacter(List<String> values) {
  final lead = int.parse(values[0]);
  final tail = int.parse(values[1]);
  final valid = switch (lead) {
    0x77 => tail >= 0x21 && tail <= 0x7e,
    0xec => tail >= 0x40 && tail <= 0x9e && tail != 0x7f,
    _ => tail >= 0xa1 && tail <= 0xfe,
  };
  if (!valid) {
    throw const FormatException('第二字节不在所选字符码范围内');
  }
  if (values.length == 3) {
    final byteCount = values[2].length ~/ 2;
    final sizes = lead == 0xfe ? const [32, 72] : const [32, 60, 72];
    if (!sizes.contains(byteCount)) {
      throw const FormatException('字模字节数须与当前多字节字符字体一致');
    }
  }
}

KoiNativeCommand _escLogo(
  int function,
  String label, {
  List<KoiNativeArgument> arguments = const [],
  List<int> fixed = const [],
  String suffix = '',
  _ReplyBuilder? reply,
  void Function(List<String>)? validate,
}) => _escControl(
  'FS ( E <fn=$function>',
  label,
  const [0x1c, 0x28, 0x45],
  arguments: arguments,
  body: [function, 2, ...fixed],
  suffix: suffix,
  device: true,
  reply: reply,
  validate: validate,
);

void _validateEscLogoEvents(List<String> values) {
  final data = _decodeHex(values.single);
  if (data.length.isOdd) {
    throw const FormatException('每个标志事件须有事件与开关两个字节');
  }
  for (var index = 0; index < data.length; index += 2) {
    // FS ( E fn 64 lists per-event defaults separately from the two
    // permitted switches. Both enable and disable are valid for each event.
    if (!const {48, 64, 65, 66, 67}.contains(data[index]) ||
        !const {48, 49}.contains(data[index + 1])) {
      throw const FormatException('所选事件与标志开关组合无效');
    }
  }
}

void _validateEscRealtimePermissions(List<String> values) {
  final data = _decodeHex(values.single);
  if (data.length.isOdd) {
    throw const FormatException('每个实时指令须有类型与开关两个字节');
  }
  for (var index = 0; index < data.length; index += 2) {
    if (!const [1, 2].contains(data[index]) ||
        !const [0, 1, 48, 49].contains(data[index + 1])) {
      throw const FormatException('实时指令类型或开关无效');
    }
  }
}

KoiNativeCommand _escNvRecord(
  int function,
  String label, {
  List<KoiNativeArgument> arguments = const [],
  _ReplyBuilder? reply,
  String suffix = '',
  void Function(List<String>)? validate,
}) => _escControl(
  'GS ( C <fn=$function>',
  label,
  const [0x1d, 0x28, 0x43],
  arguments: [
    _escChoice('功能编号', [function.toString(), (function + 48).toString()]),
    const KoiNativeArgument._choice('保留字节', ['0'], '0', _ArgumentWire.byte),
    ...arguments,
  ],
  body: const [0],
  suffix: suffix,
  device: true,
  reply: reply,
  validate: validate,
);

void _validateEscNvRecord(List<String> values) {
  if (_decodeHex(values.last).any((byte) => byte < 32 || byte > 254)) {
    throw const FormatException('记录内容的每个字节须在 32 到 254 之间');
  }
}

void _validateEscRaster(List<String> values) {
  final width = int.parse(values[1]);
  final height = int.parse(values[2]);
  if (values[3].length ~/ 2 != width * height) {
    throw const FormatException('位图数据长度须等于每行字节数乘以行数');
  }
}

KoiNativeCommand _escSetup(
  int function,
  String label, {
  String variant = '',
  List<KoiNativeArgument> arguments = const [],
  String suffix = '',
  _ReplyBuilder? reply,
  void Function(List<String>)? validate,
  Uint8List Function(List<String>)? encode,
}) => _escControl(
  'GS ( E <fn=$function>$variant',
  label,
  const [0x1d, 0x28, 0x45],
  arguments: arguments,
  body: [function],
  suffix: suffix,
  device: true,
  reply: reply,
  validate: validate,
  encode: encode,
);

final _escPosControlCommands = <KoiNativeCommand>[
  _escControl('FF (in Page mode)', '打印本页并返回标准模式', [0x0c]),
  _escControl('FF (in Standard mode)', '结束当前打印作业', [0x0c]),
  _escControl(
    'DLE ENQ',
    '实时恢复打印或清空缓冲',
    [0x10, 0x05],
    device: true,
    arguments: [
      _escChoice('恢复操作', ['1', '0', '2']),
    ],
  ),
  _escControl(
    'DLE DC4 <fn=1>',
    '实时产生钱箱或蜂鸣器脉冲',
    [0x10, 0x14, 1],
    device: true,
    arguments: [
      _escChoice('输出引脚', ['0', '1']),
      _escNumber('脉冲间隔（100 毫秒）', 1, 8, 1),
    ],
  ),
  _escControl(
    'DLE DC4 <fn=2>',
    '执行关机序列并报告',
    [0x10, 0x14, 2, 1, 8],
    device: true,
    reply: _fixedReply(KoiNativeReplyFormat.escPosShutdown),
  ),
  _escControl(
    'DLE DC4 <fn=7>',
    '查询实时状态、离线应答或电池',
    [0x10, 0x14, 7],
    device: true,
    reply: (fields) => switch (fields.single) {
      '1' => KoiNativeReplyFormat.escPosBasicAsb,
      '2' => KoiNativeReplyFormat.escPosExtendedAsb,
      '4' => KoiNativeReplyFormat.escPosOffline,
      _ => KoiNativeReplyFormat.escPosBattery,
    },
    arguments: [
      _escChoice('状态类别', ['1', '2', '4', '5']),
    ],
  ),
  _escControl(
    'DLE DC4 <fn=8>',
    '实时清除接收与打印缓冲',
    [0x10, 0x14, 8, 1, 3, 20, 1, 6, 2, 8],
    device: true,
    reply: _fixedReply(KoiNativeReplyFormat.escPosClear),
  ),
  _escControl(
    'ESC SP',
    '设置字符右侧间距',
    [0x1b, 0x20],
    arguments: [_escNumber('右侧间距', 0, 255, 0)],
  ),
  _escControl(
    'ESC !',
    '选择字体、加粗、倍高、倍宽和下划线',
    [0x1b, 0x21],
    arguments: [_escBits],
  ),
  _escControl('ESC %', '选择或取消自定义字符集', [0x1b, 0x25], arguments: [_escByte]),
  _escControl(
    'ESC &',
    '定义单字节字符字模',
    [0x1b, 0x26],
    arguments: [
      _escChoice('字模高度（每列字节数）', ['3', '2']),
      _escNumber('起始字符码', 32, 126, 65),
      _escNumber('终止字符码', 32, 126, 65),
      const KoiNativeArgument._hex('字模（每个字符先写 1 字节宽度）', '01 7e 81 7e', (
        min: 1,
        max: 3515,
      )),
    ],
    validate: _validateEscAsciiGlyphs,
  ),
  _escControl(
    'ESC ( A <fn=98>',
    '设置离线时的蜂鸣方式',
    [0x1b, 0x28, 0x41],
    device: true,
    body: [98],
    arguments: [
      _escChoice('离线原因', ['48', '49', '50', '51']),
      _escChoice('蜂鸣器模式', ['1']),
      _escChoice('蜂鸣音型', ['100']),
      _escChoice('蜂鸣次数', ['0', '255']),
      _escChoice('发声时间（100 毫秒）', [for (var n = 1; n <= 50; n++) '$n', '255']),
      _escNumber('间隔时间（100 毫秒）', 1, 50, 1),
    ],
  ),
  _escControl(
    'ESC ( A <fn=99>',
    '设置纸将尽时的蜂鸣方式',
    [0x1b, 0x28, 0x41],
    device: true,
    body: [99, 48, 1, 100],
    arguments: [
      _escChoice('蜂鸣次数', ['0', '255']),
      _escChoice('发声时间（100 毫秒）', [for (var n = 1; n <= 50; n++) '$n', '255']),
      _escNumber('间隔时间（100 毫秒）', 1, 50, 1),
    ],
  ),
  _escControl(
    'ESC ( Y',
    '设置批量打印与方向',
    [0x1b, 0x28, 0x59],
    body: [],
    arguments: [_escChoice('批量打印', _escBinary), _escChoice('打印方向', _escBinary)],
  ),
  _escControl(
    'ESC *',
    '存入列格式位图',
    [0x1b, 0x2a],
    arguments: [
      _escChoice('位图模式（8 或 24 点）', ['0', '1', '32', '33']),
      const KoiNativeArgument._integer(
        '图像列数',
        1,
        2400,
        '2',
        _ArgumentWire.word,
      ),
      const KoiNativeArgument._hex('列格式位图', 'ff 81', (min: 1, max: 7200)),
    ],
    validate: _validateEscBitImage,
  ),
  _escControl(
    'ESC -',
    '设置下划线厚度',
    [0x1b, 0x2d],
    arguments: [_escChoice('厚度', _escAligned)],
  ),
  _escControl('ESC 2', '还原默认行距', [0x1b, 0x32]),
  _escControl(
    'ESC 3',
    '设置行距',
    [0x1b, 0x33],
    arguments: [_escNumber('行距', 0, 255, 24)],
  ),
  _escControl('ESC <', '将打印头移到待机位置', [0x1b, 0x3c], device: true),
  _escControl(
    'ESC =',
    '选择打印机或顾客显示器',
    [0x1b, 0x3d],
    device: true,
    arguments: [_escNumber('设备位掩码', 0, 255, 1)],
  ),
  _escControl(
    'ESC ?',
    '删除单字节字符字模',
    [0x1b, 0x3f],
    arguments: [_escNumber('字符码', 32, 126, 65)],
  ),
  _escControl(
    'ESC D',
    '设置水平制表位置',
    [0x1b, 0x44],
    arguments: [
      const KoiNativeArgument._hex('按递增顺序排列的制表位置', '08 10 18', (
        min: 0,
        max: 32,
      )),
    ],
    suffix: '\x00',
    validate: _validateEscTabStops,
  ),
  _escControl('ESC E', '打开或关闭强调打印', [0x1b, 0x45], arguments: [_escByte]),
  _escControl('ESC G', '打开或关闭双重打印', [0x1b, 0x47], arguments: [_escByte]),
  _escControl(
    'ESC J',
    '打印并按点距向前走纸',
    [0x1b, 0x4a],
    arguments: [_escNumber('走纸距离', 0, 255, 24)],
  ),
  _escControl(
    'ESC K',
    '打印并按点距反向走纸',
    [0x1b, 0x4b],
    arguments: [_escNumber('走纸距离', 0, 255, 12)],
  ),
  _escControl(
    'ESC M',
    '选择打印字体',
    [0x1b, 0x4d],
    arguments: [
      _escChoice('字体编号', _escFonts),
    ],
  ),
  _escControl(
    'ESC R',
    '选择国际字符集',
    [0x1b, 0x52],
    arguments: [
      _escChoice('字符集编号', [
        for (var n = 0; n <= 17; n++) '$n',
        for (var n = 66; n <= 75; n++) '$n',
        '82',
      ]),
    ],
  ),
  _escControl('ESC U', '设置单向打印', [0x1b, 0x55], arguments: [_escByte]),
  _escControl(
    'ESC V',
    '设置字符旋转',
    [0x1b, 0x56],
    arguments: [_escChoice('旋转方式', _escAligned)],
  ),
  _escControl(
    'ESC a',
    '设置对齐方式',
    [0x1b, 0x61],
    arguments: [_escChoice('对齐方式', _escAligned)],
  ),
  _escControl(
    'ESC c 3',
    '选择报告纸尽的传感器',
    [0x1b, 0x63, 0x33],
    device: true,
    arguments: [_escBits],
  ),
  _escControl(
    'ESC c 4',
    '选择纸尽时停印的传感器',
    [0x1b, 0x63, 0x34],
    device: true,
    arguments: [_escBits],
  ),
  _escControl(
    'ESC c 5',
    '启用或禁用面板按钮',
    [0x1b, 0x63, 0x35],
    device: true,
    arguments: [_escByte],
  ),
  _escControl(
    'ESC d',
    '打印并向前走纸指定行数',
    [0x1b, 0x64],
    arguments: [_escNumber('行数', 0, 255, 1)],
  ),
  _escControl(
    'ESC e',
    '打印并反向走纸指定行数',
    [0x1b, 0x65],
    arguments: [_escNumber('行数', 0, 255, 1)],
  ),
  _escControl('ESC i', '局部切纸（旧式）', [0x1b, 0x69], device: true),
  _escControl('ESC m', '局部切纸（旧式）', [0x1b, 0x6d], device: true),
  _escControl(
    'ESC p',
    '产生钱箱或蜂鸣器脉冲',
    [0x1b, 0x70],
    device: true,
    arguments: [
      _escChoice('输出引脚', _escBinary),
      _escNumber('导通时长（2 毫秒）', 0, 255, 25),
      _escNumber('关断时长（2 毫秒）', 0, 255, 50),
    ],
  ),
  _escControl(
    'ESC r',
    '选择打印颜色',
    [0x1b, 0x72],
    arguments: [_escChoice('颜色编号', _escBinary)],
  ),
  _escControl(
    'ESC t',
    '选择字符代码页',
    [0x1b, 0x74],
    arguments: [
      _escChoice('代码页编号', [
        for (var n = 0; n <= 8; n++) '$n',
        for (var n = 11; n <= 26; n++) '$n',
        for (var n = 30; n <= 53; n++) '$n',
        for (var n = 66; n <= 75; n++) '$n',
        '82',
        '254',
        '255',
      ]),
    ],
  ),
  _escControl(
    'ESC u',
    '查询钱箱引脚状态（旧式）',
    [0x1b, 0x75],
    device: true,
    reply: _fixedReply(KoiNativeReplyFormat.escPosStatus),
    arguments: [
      _escChoice('引脚状态编号', ['0', '48']),
    ],
  ),
  _escControl(
    'ESC v',
    '查询纸张传感器状态（旧式）',
    [0x1b, 0x76],
    device: true,
    reply: _fixedReply(KoiNativeReplyFormat.escPosPaper),
  ),
  _escControl('ESC {', '设置倒置打印', [0x1b, 0x7b], arguments: [_escByte]),
  _escControl('FS !', '设置多字节字符打印模式', [0x1c, 0x21], arguments: [_escBits]),
  _escControl('FS &', '选择多字节字符模式', [0x1c, 0x26]),
  _escControl(
    'FS ( A <fn=48>',
    '选择多字节字符字体',
    [0x1c, 0x28, 0x41],
    body: [48],
    arguments: [_escChoice('字体编号', _escAligned)],
  ),
  _escControl(
    'FS ( C <fn=48>',
    '选择非 Unicode 或 UTF-8 字符编码',
    [0x1c, 0x28, 0x43],
    body: [48],
    arguments: [
      _escChoice('编码编号', ['1', '2', '49', '50']),
    ],
  ),
  _escControl(
    'FS ( C <fn=60>',
    '设置多字节字符字体优先级',
    [0x1c, 0x28, 0x43],
    body: [60],
    arguments: [
      _escChoice('字体优先顺序', ['0', '1']),
      _escChoice('字体编号', ['0', '11', '20', '30', '41']),
    ],
  ),
  _escLogo(
    60,
    '清除页首或页尾标志设置',
    arguments: [_escChoice('标志位置', _escAsciiBinary)],
    suffix: 'CLR',
  ),
  _escLogo(
    61,
    '查询页首或页尾标志设置',
    arguments: [
      _escChoice('标志位置', ['48', '49', '50']),
    ],
    reply: KoiEscPosReplyField.logo._select,
  ),
  _escLogo(
    62,
    '设置页首标志',
    arguments: [
      ..._escRecordKey,
      _escChoice('对齐方式', ['48', '49', '50']),
      _escNumber('标志后走纸距离', 0, 255, 0),
    ],
  ),
  _escLogo(
    63,
    '设置页尾标志',
    arguments: [
      ..._escRecordKey,
      _escChoice('对齐方式', ['48', '49', '50']),
    ],
  ),
  _escLogo(
    64,
    '设置标志打印事件',
    arguments: [
      const KoiNativeArgument._hex('事件与开关字节对', '30 31', (min: 2, max: 10)),
    ],
    validate: _validateEscLogoEvents,
  ),
  _escLogo(
    65,
    '临时启用或禁用标志打印',
    arguments: [
      _escChoice('标志位置', _escAsciiBinary),
      _escChoice('临时开关', _escAsciiBinary),
    ],
  ),
  _escControl(
    'FS ( L <fn=34>',
    '查询标签或黑标纸布局',
    [0x1c, 0x28, 0x4c],
    body: [34],
    device: true,
    reply: KoiEscPosReplyField.label._select,
    arguments: [
      _escChoice('布局单位', ['64', '80']),
    ],
  ),
  _escControl(
    'FS ( L <fn=48>',
    '查询标签或黑标纸位置',
    [0x1c, 0x28, 0x4c],
    body: [48, 48],
    device: true,
    reply: _fixedReply(KoiNativeReplyFormat.escPosLabelPosition),
  ),
  _escControl(
    'FS ( L <fn=65>',
    '走纸至标签剥离位置',
    [0x1c, 0x28, 0x4c],
    body: [65],
    device: true,
    arguments: [_escChoice('走纸方式', _escAsciiBinary)],
  ),
  _escControl(
    'FS ( L <fn=66>',
    '走纸至切纸位置',
    [0x1c, 0x28, 0x4c],
    body: [66],
    device: true,
    arguments: [_escChoice('走纸方式', _escAsciiBinary)],
  ),
  _escControl(
    'FS ( L <fn=67>',
    '走纸至标签打印起点',
    [0x1c, 0x28, 0x4c],
    body: [67],
    device: true,
    arguments: [
      _escChoice('走纸方式', ['48', '49', '50']),
    ],
  ),
  _escControl(
    'FS ( e',
    '配置扩展自动状态回传',
    [0x1c, 0x28, 0x65],
    body: [51],
    device: true,
    arguments: [_escBits],
  ),
  _escControl(
    'FS -',
    '设置多字节字符下划线',
    [0x1c, 0x2d],
    arguments: [_escChoice('厚度', _escAligned)],
  ),
  _escControl('FS .', '取消多字节字符模式', [0x1c, 0x2e]),
  _escControl(
    'FS 2',
    '定义多字节字符字模',
    [0x1c, 0x32],
    arguments: [
      ..._escTwoByteCharacter,
      KoiNativeArgument._hex('字模（32、60 或 72 字节）', '00 ' * 72, (
        min: 32,
        max: 72,
      )),
    ],
    validate: _validateEscTwoByteCharacter,
  ),
  _escControl(
    'FS ?',
    '删除多字节字符字模',
    [0x1c, 0x3f],
    arguments: _escTwoByteCharacter,
    validate: _validateEscTwoByteCharacter,
  ),
  _escControl(
    'FS C',
    '选择日文字符编码',
    [0x1c, 0x43],
    arguments: [_escChoice('编码编号', _escAligned)],
  ),
  _escControl(
    'FS S',
    '设置多字节字符的左右间距',
    [0x1c, 0x53],
    arguments: [
      _escNumber('左侧间距', 0, 255, 0),
      _escNumber('右侧间距', 0, 255, 0),
    ],
  ),
  _escControl('FS W', '设置多字节字符四倍放大', [0x1c, 0x57], arguments: [_escByte]),
  _escControl(
    'FS p',
    '打印已存位图（旧式）',
    [0x1c, 0x70],
    arguments: [
      _escNumber('位图编号', 1, 255, 1),
      _escChoice('缩放模式', ['0', '1', '2', '3', '48', '49', '50', '51']),
    ],
  ),
  _escControl(
    'GS !',
    '设置字符横向与纵向倍数',
    [0x1d, 0x21],
    arguments: [
      _escNumber('横向倍数', 1, 8, 1),
      _escNumber('纵向倍数', 1, 8, 1),
    ],
    encode: (values) => Uint8List.fromList([
      0x1d,
      0x21,
      ((int.parse(values[0]) - 1) << 4) | (int.parse(values[1]) - 1),
    ]),
  ),
  _escControl(
    'GS ( A',
    '执行打印机自检',
    [0x1d, 0x28, 0x41],
    body: [],
    device: true,
    arguments: [
      _escChoice('纸张类型', _escAligned),
      _escChoice('自检类型', ['2', '1', '3', '49', '50', '51', '64']),
    ],
  ),
  _escNvRecord(0, '删除指定 NV 用户记录', arguments: _escRecordKey),
  _escNvRecord(
    1,
    '保存 NV 用户记录',
    arguments: [
      ..._escRecordKey,
      const KoiNativeArgument._hex('记录内容', '41 42 43', (min: 1, max: 65530)),
    ],
    validate: _validateEscNvRecord,
  ),
  _escNvRecord(
    2,
    '读取指定 NV 用户记录',
    arguments: _escRecordKey,
    reply: _fixedReply(KoiEscPosHandshake.nvRecord),
  ),
  _escNvRecord(
    3,
    '查询已占用的 NV 用户空间',
    reply: _fixedReply(KoiNativeReplyFormat.escPosNvUsed),
  ),
  _escNvRecord(
    4,
    '查询剩余 NV 用户空间',
    reply: _fixedReply(KoiNativeReplyFormat.escPosNvAvailable),
  ),
  _escNvRecord(
    5,
    '查询 NV 用户记录键码列表',
    reply: _fixedReply(KoiEscPosHandshake.nvKeys),
  ),
  _escNvRecord(6, '删除全部 NV 用户记录', suffix: 'CLR'),
  _escControl(
    'GS ( D',
    '设置实时指令的启用状态',
    [0x1d, 0x28, 0x44],
    body: [20],
    device: true,
    arguments: [
      const KoiNativeArgument._hex('实时指令类型与开关字节对', '01 01', (
        min: 2,
        max: 65534,
      )),
    ],
    validate: _validateEscRealtimePermissions,
  ),
  _escSetup(
    1,
    '进入用户设置模式',
    suffix: 'IN',
    reply: _fixedReply(KoiNativeReplyFormat.escPosSettingsMode),
  ),
  _escSetup(2, '退出用户设置模式并重启', suffix: 'OUT'),
  _escSetup(48, '删除纸张布局设置', suffix: 'CLR'),
  _escSetup(
    50,
    '查询纸张布局设置',
    arguments: [
      _escChoice('布局单位', ['64', '80']),
    ],
    reply: KoiEscPosReplyField.receipt._select,
  ),
  _escSetup(
    100,
    '查询内置蜂鸣模式',
    arguments: [_escNumber('模式编号', 1, 5, 1)],
    reply: KoiEscPosReplyField.pattern._select,
  ),
  _escControl(
    'GS ( H <fn=48>',
    '为当前处理的数据设置回传标识',
    [0x1d, 0x28, 0x48],
    body: [48, 48],
    device: true,
    reply: (fields) => KoiEscPosProcessReply(fields.single),
    arguments: [
      const KoiNativeArgument._text(
        '处理标识（4 个 ASCII 字符）',
        'JOB1',
        _ArgumentWire.text,
        4,
      ),
    ],
    validate: (values) {
      final id = values.single;
      if (id.length != 4 ||
          id.codeUnits.any((byte) => byte < 32 || byte > 126)) {
        throw const FormatException('处理标识须为 4 个可打印 ASCII 字符');
      }
    },
  ),
  _escControl(
    'GS ( H <fn=49>',
    '设置离线事件回传模式',
    [0x1d, 0x28, 0x48],
    body: [49, 48],
    device: true,
    arguments: [_escChoice('离线事件回传模式', _escAligned)],
  ),
  _escControl(
    'GS ( K <fn=48>',
    '设置打印控制模式',
    [0x1d, 0x28, 0x4b],
    body: [48],
    arguments: [_escChoice('打印模式', _escMode0To4)],
  ),
  _escControl(
    'GS ( K <fn=49>',
    '设置打印浓度',
    [0x1d, 0x28, 0x4b],
    body: [49],
    arguments: [_escByte],
  ),
  _escControl(
    'GS ( K <fn=50>',
    '设置打印速度级别',
    [0x1d, 0x28, 0x4b],
    body: [50],
    arguments: [
      _escChoice('速度级别', [
        for (var n = 0; n <= 17; n++) '$n',
        for (var n = 48; n <= 57; n++) '$n',
      ]),
    ],
  ),
  _escControl(
    'GS ( K <fn=97>',
    '设置热敏打印头的分段加热',
    [0x1d, 0x28, 0x4b],
    body: [97],
    arguments: [
      _escChoice('加热模式', [..._escMode0To4, '128']),
    ],
  ),
  _escControl(
    'GS ( N <fn=48>',
    '设置字符颜色',
    [0x1d, 0x28, 0x4e],
    body: [48],
    arguments: [
      _escChoice('字符颜色', ['49', '48', '50', '51']),
    ],
  ),
  _escControl(
    'GS ( N <fn=49>',
    '设置背景颜色',
    [0x1d, 0x28, 0x4e],
    body: [49],
    arguments: [_escChoice('背景颜色', _escColors)],
  ),
  _escControl(
    'GS ( N <fn=50>',
    '设置字符阴影开关与颜色',
    [0x1d, 0x28, 0x4e],
    body: [50],
    arguments: [_escChoice('阴影开关', _escBinary), _escChoice('阴影颜色', _escColors)],
  ),
  _escControl(
    'GS ( P <fn=48>',
    '设置页模式可打印区高度',
    [0x1d, 0x28, 0x50],
    body: [48, 255, 255],
    arguments: [_escWord('可打印区高度', 1, 4800, 1662)],
    suffix: '\x00\x00\x01',
  ),
  _escControl(
    'GS ( V <fn=48>',
    '切纸',
    [0x1d, 0x28, 0x56],
    body: [48],
    device: true,
    arguments: [
      _escChoice('切纸方式', ['0', '1']),
    ],
  ),
  _escControl(
    'GS ( V <fn=49>',
    '走纸并切纸',
    [0x1d, 0x28, 0x56],
    body: [49],
    device: true,
    arguments: [
      _escChoice('切纸方式', ['0', '1']),
      _escNumber('额外走纸距离', 0, 255, 0),
    ],
  ),
  _escControl(
    'GS ( V <fn=51>',
    '预约切纸位置',
    [0x1d, 0x28, 0x56],
    body: [51],
    device: true,
    arguments: [
      _escChoice('切纸方式', ['0', '1']),
      _escNumber('额外走纸距离', 0, 255, 0),
    ],
  ),
  _escControl(
    'GS /',
    '打印临时下载的位图（旧式）',
    [0x1d, 0x2f],
    arguments: [_escChoice('缩放模式', _escScale)],
  ),
  _escControl('GS :', '开始或结束宏定义', [0x1d, 0x3a]),
  _escControl('GS B', '设置黑白反转打印', [0x1d, 0x42], arguments: [_escByte]),
  _escControl(
    'GS C 0',
    '设置计数器的打印格式（旧式）',
    [0x1d, 0x43, 0x30],
    arguments: [
      _escNumber('打印位数', 0, 5, 0),
      _escChoice('对齐与填充模式', _escAligned),
    ],
  ),
  _escControl(
    'GS C 1',
    '设置二进制计数器范围（旧式）',
    [0x1d, 0x43, 0x31],
    arguments: [
      _escWord('范围起始值', 0, 65535, 0),
      _escWord('范围终止值', 0, 65535, 100),
      _escNumber('步长', 0, 255, 1),
      _escNumber('重复次数', 0, 255, 1),
    ],
  ),
  _escControl(
    'GS C 2',
    '设置二进制计数器值（旧式）',
    [0x1d, 0x43, 0x32],
    arguments: [_escWord('计数值', 0, 65535, 0)],
  ),
  const KoiNativeCommand._(
    KoiCommandProtocol.escPos,
    'GS C ;',
    '设置十进制计数器（旧式）',
    [
      KoiNativeArgument._integer('范围起始值', 0, 65535, '0'),
      KoiNativeArgument._integer('范围终止值', 0, 65535, '100'),
      KoiNativeArgument._integer('步长', 0, 255, '1'),
      KoiNativeArgument._integer('重复次数', 0, 255, '1'),
      KoiNativeArgument._integer('计数值', 0, 65535, '0'),
    ],
    [0x1d, 0x43, 0x3b],
    separator: ';',
    suffix: ';',
  ),
  _escControl(
    'GS H',
    '设置条码下方或上方文字的位置',
    [0x1d, 0x48],
    arguments: [_escChoice('文字位置', _escScale)],
  ),
  _escControl(
    'GS L',
    '设置左边距',
    [0x1d, 0x4c],
    arguments: [_escWord('左边距', 0, 65535, 0)],
  ),
  _escControl(
    'GS T',
    '清空或打印缓冲后回到行首',
    [0x1d, 0x54],
    arguments: [_escChoice('行位置方式', _escBinary)],
  ),
  _escControl(
    'GS V',
    '直接切纸',
    [0x1d, 0x56],
    device: true,
    arguments: [_escChoice('切纸方式', _escBinary)],
  ),
  for (final (variant, label, modes) in const [
    ('B', '走纸后切纸', ['65', '66']),
    ('C', '预约切纸位置', ['97', '98']),
    ('D', '切纸后走纸', ['103', '104']),
  ])
    _escControl(
      'GS V <$variant>',
      label,
      [0x1d, 0x56],
      device: true,
      arguments: [_escChoice('切纸方式', modes), _escNumber('走纸距离', 0, 255, 0)],
    ),
  _escControl(
    'GS W',
    '设置打印宽度',
    [0x1d, 0x57],
    arguments: [_escWord('打印宽度', 0, 65535, 384)],
  ),
  _escControl(
    'GS ^',
    '执行已定义的宏',
    [0x1d, 0x5e],
    arguments: [
      _escNumber('执行次数', 1, 255, 1),
      _escNumber('等待时长（100 毫秒）', 0, 255, 0),
      _escChoice('执行模式', ['0', '1']),
    ],
  ),
  _escControl(
    'GS a',
    '设置自动状态回传',
    [0x1d, 0x61],
    device: true,
    arguments: [_escBits],
  ),
  _escControl('GS b', '设置字符边缘平滑', [0x1d, 0x62], arguments: [_escByte]),
  _escControl('GS c', '打印当前计数器（旧式）', [0x1d, 0x63]),
  _escControl(
    'GS f',
    '设置条码可读文字的字体',
    [0x1d, 0x66],
    arguments: [_escChoice('条码字体', _escFonts)],
  ),
  _escControl(
    'GS h',
    '设置条码高度',
    [0x1d, 0x68],
    arguments: [_escNumber('高度', 1, 255, 48)],
  ),
  _escControl(
    'GS j',
    '设置墨水状态自动回传',
    [0x1d, 0x6a],
    device: true,
    arguments: [_escBits],
  ),
  _escControl(
    'GS r',
    '查询纸张、钱箱或墨水状态',
    [0x1d, 0x72],
    device: true,
    reply: _fixedReply(KoiNativeReplyFormat.escPosStatus),
    arguments: [
      _escChoice('状态类别', ['1', '2', '4', '49', '50', '52']),
    ],
  ),
  for (final (id, prefix, width, height) in const [
    ('GS Q 0', [0x1d, 0x51, 0x30], 4256, 16),
    ('GS v 0', [0x1d, 0x76, 0x30], 65535, 65535),
  ])
    _escControl(
      id,
      '打印行格式位图（旧式）',
      prefix,
      arguments: [
        _escChoice('缩放模式', _escScale),
        _escWord('每行字节数', 1, width, 1),
        _escWord('行数', 1, height, 2),
        KoiNativeArgument._hex('位图数据', 'ff 81', (
          min: 1,
          max: width * height,
        )),
      ],
      validate: _validateEscRaster,
    ),
];
