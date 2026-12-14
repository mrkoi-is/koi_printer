part of 'koi_native_commands.dart';

const _tsplOnOff = KoiNativeArgument._choice('开关', ['ON', 'OFF'], 'OFF');
const _tsplLabelUnits = KoiNativeArgument._choice('尺寸单位', [
  'mm',
  'dot',
  'inch',
], 'mm');
const _tsplRotationBit = KoiNativeArgument._choice('方向', ['0', '1'], '0');
const _tsplPort = KoiNativeArgument._integer('端口号', 1, 65535, '9100');
final _tsplIpv4Octet = RegExp(r'^(0|[1-9][0-9]{0,2})$');
final _tsplDaylightRule = RegExp(
  '^(?:JAN(?:UARY)?|FEB(?:RUARY)?|MAR(?:CH)?|APR(?:IL)?|MAY|JUN(?:E)?|'
  'JUL(?:Y)?|AUG(?:UST)?|SEP(?:TEMBER)?|OCT(?:OBER)?|'
  'NOV(?:EMBER)?|DEC(?:EMBER)?) '
  '(?:(?:[1-9]|[12][0-9]|3[01])|'
  '(?:FIRST|SECOND|THIRD|FOURTH|LAST|1ST|2ND|3RD|4TH)'
  ' (?:SUN(?:DAY)?|MON(?:DAY)?|TUE(?:SDAY)?|WED(?:NESDAY)?|THU(?:RSDAY)?|'
  r'FRI(?:DAY)?|SAT(?:URDAY)?)) (?:[0-9]|[01][0-9]|2[0-3]):00$',
);

/// One print response emitted after enabling TSPL SET RESPONSE.
class KoiTsplJobStatus {
  const KoiTsplJobStatus._(this.status, this.printedLabels, this.jobId);

  /// The status byte represented by the response's two hexadecimal digits.
  final int status;

  /// The number of labels printed for this job.
  final int printedLabels;

  /// The optional job ID supplied with SET RESPONSE.
  final String? jobId;

  static final _frame = RegExp(
    r'^\{([0-9A-Fa-f]{2}),([0-9]{5})(?:,([^{}]*))?\}$',
  );

  /// Decodes exactly one complete response frame.
  static KoiTsplJobStatus? tryDecode(List<int> bytes) {
    if (bytes.any((byte) => byte < 32 || byte > 126)) return null;
    final text = String.fromCharCodes(bytes);
    final match = _frame.firstMatch(text);
    if (match == null || match.end != text.length) return null;
    final labels = int.parse(match[2]!);
    if (labels == 0) return null;
    return KoiTsplJobStatus._(
      int.parse(match[1]!, radix: 16),
      labels,
      match[3],
    );
  }

  /// Decodes one or more consecutive reports from `SET RESPONSE`.
  /// Returns null when any frame or trailing fragment is incomplete or invalid.
  static List<KoiTsplJobStatus>? tryDecodeSequence(List<int> bytes) {
    final reports = <KoiTsplJobStatus>[];
    for (var start = 0; start < bytes.length;) {
      final end = bytes.indexOf(0x7d, start);
      if (end < 0) return null;
      final report = tryDecode(bytes.sublist(start, end + 1));
      if (report == null) return null;
      reports.add(report);
      start = end + 1;
    }
    return reports.isEmpty ? null : List.unmodifiable(reports);
  }
}

KoiNativeArgument _tsplSelect(
  String label,
  List<String> values, [
  String? example,
]) => KoiNativeArgument._choice(label, values, example ?? values.first);

KoiNativeArgument _tsplInteger(String label, int min, int max, int example) =>
    KoiNativeArgument._integer(label, min, max, example.toString());

KoiNativeArgument _tsplQuoted(String label, String sample, [int? length]) =>
    KoiNativeArgument._text(label, sample, _ArgumentWire.quoted, length);

KoiNativeCommand _tsplSetup(
  String id,
  String label, {
  String? wire,
  List<KoiNativeArgument> arguments = const [],
  bool device = true,
  _ReplyBuilder? reply,
  void Function(List<String>)? validate,
  Uint8List Function(List<String>)? encode,
}) {
  final mnemonic = wire ?? id;
  return KoiNativeCommand._(
    KoiCommandProtocol.tspl,
    id,
    label,
    arguments,
    ascii.encode(arguments.isEmpty ? mnemonic : '$mnemonic '),
    separator: ',',
    suffix: '\r\n',
    deviceOperation: device,
    reply: reply,
    validateValues: validate,
    encodeValues: encode,
  );
}

KoiNativeCommand _tsplMeasure(
  String id,
  String mnemonic,
  String label,
  List<KoiNativeArgument> measurements, {
  bool device = false,
  void Function(String, List<double>)? validate,
}) => _tsplSetup(
  id,
  label,
  device: device,
  arguments: [_tsplLabelUnits, ...measurements],
  encode: (values) {
    final unit = values.first;
    final figures = values.skip(1);
    final numbers = figures.map(double.parse).toList();
    if (unit == 'dot' &&
        numbers.any((number) => number.truncateToDouble() != number)) {
      throw const FormatException('点数须为整数');
    }
    validate?.call(unit, numbers);
    final suffix = unit == 'inch' ? '' : ' $unit';
    final wireValues = unit == 'dot'
        ? numbers.map((value) => value.toInt().toString())
        : figures;
    final encoded = wireValues.map((value) => '$value$suffix').join(',');
    return Uint8List.fromList(ascii.encode('$mnemonic $encoded\r\n'));
  },
);

void _validateTsplMediaMark(String unit, List<double> figures) {
  final max = switch (unit) {
    'inch' => 5,
    'mm' => koiTsplMaxMediaMarkMm,
    _ => 3048,
  };
  if (figures[0] > max) {
    throw const FormatException('标记高度超出所选单位的范围');
  }
}

void _validateTsplOffset(String unit, List<double> figures) {
  final max = switch (unit) {
    'inch' => 1,
    'mm' => 25.4,
    _ => 600,
  };
  if (figures.single.abs() > max) {
    throw const FormatException('停纸偏移须在一英寸内');
  }
}

void _validateTsplCalibration(List<String> values) {
  if (int.parse(values[1]) >= int.parse(values[0])) {
    throw const FormatException('标记长度须小于整张标签的长度');
  }
}

bool _tsplIpv4(String value) {
  final octets = value.split('.');
  return octets.length == 4 &&
      octets.every(
        (part) => _tsplIpv4Octet.hasMatch(part) && int.parse(part) <= 255,
      );
}

void _validateTsplNetworkAddress(List<String> values) {
  if (!values.every(_tsplIpv4)) {
    throw const FormatException('网络地址须为点分十进制 IPv4');
  }
  if (values.length == 3) {
    final mask = values[1].split('.').map(int.parse);
    final bits = mask
        .map((byte) => byte.toRadixString(2).padLeft(8, '0'))
        .join();
    if (bits.contains('01')) {
      throw const FormatException('子网掩码的 1 位须连续');
    }
  }
}

void _validateTsplWpa(List<String> values) {
  final key = values.single;
  if (key.length >= 8 && key.length <= 63) return;
  if (key.length == 64 && KoiNativeArgument._hexDigits.hasMatch(key)) return;
  throw const FormatException('WPA 密钥须为 8–63 个字符或 64 位十六进制');
}

void _validateTsplWep(List<String> values) {
  final key = values.last;
  if (key.length == 5 || key.length == 13) return;
  if ((key.length == 10 || key.length == 26) &&
      KoiNativeArgument._hexDigits.hasMatch(key)) {
    return;
  }
  throw const FormatException('WEP 密钥须为 5 或 13 个字符，或 10 或 26 位十六进制');
}

void _validateTsplExport(String extension, List<String> values) {
  final name = values.last;
  _tsplCheckFilename(name, _tsplFilename);
  if (!name.toUpperCase().endsWith(extension) ||
      name.length <= extension.length) {
    throw FormatException('导出文件名须使用 $extension 扩展名');
  }
}

void _validateTsplLabelSize(String _, List<double> figures) {
  if (figures.first <= 0) {
    throw const FormatException('标签宽度须大于零');
  }
}

final _tsplSetupCommands = <KoiNativeCommand>[
  _tsplMeasure('SIZE', 'SIZE', '设置标签宽度和长度', const [
    KoiNativeArgument._decimal('标签宽度', 0, 65535, '80', 4),
    KoiNativeArgument._decimal('标签长度', 0, 65535, '50', 4),
  ], validate: _validateTsplLabelSize),
  _tsplMeasure('SIZE <width>', 'SIZE', '仅设置标签宽度', const [
    KoiNativeArgument._decimal('标签宽度', 0, 65535, '80', 4),
  ], validate: _validateTsplLabelSize),
  for (final (id, label) in const [
    ('GAP', '设置标签间隙'),
    ('BLINE', '设置黑标及多送纸量'),
  ])
    _tsplMeasure(id, id, label, const [
      KoiNativeArgument._decimal('间隙或黑标高度', 0, 3048, '3', 4),
      KoiNativeArgument._decimal('补偿或偏移距离', 0, 65535, '0', 4),
    ], validate: _validateTsplMediaMark),
  _tsplMeasure('OFFSET', 'OFFSET', '设置停纸偏移', const [
    KoiNativeArgument._decimal('停纸偏移', -600, 600, '0', 4),
  ], validate: _validateTsplOffset),
  for (final id in const ['GAPDETECT', 'BLINEDETECT', 'AUTODETECT'])
    _tsplSetup(
      '$id <size>',
      '以标签尺寸为参考校准传感器',
      wire: id,
      arguments: [
        _tsplInteger('标签长度（点）', 1, 65535, 400),
        _tsplInteger('标记长度（点）', 0, 65535, 24),
      ],
      validate: _validateTsplCalibration,
    ),
  _tsplSetup(
    'DENSITY',
    '设置打印浓度',
    device: false,
    arguments: [_tsplInteger('浓度', 0, 15, 8)],
  ),
  _tsplSetup(
    'SPEED',
    '设置打印速度',
    device: false,
    arguments: [
      _tsplSelect('速度（英寸每秒）', koiTsplSpeedChoices, '4'),
    ],
  ),
  _tsplSetup('DIRECTION', '设置打印方向', arguments: [_tsplRotationBit]),
  _tsplSetup(
    'DIRECTION <mirror>',
    '设置打印方向和镜像',
    wire: 'DIRECTION',
    arguments: [
      _tsplRotationBit,
      _tsplSelect('镜像', ['0', '1']),
    ],
  ),
  _tsplSetup(
    'SHIFT',
    '纵向移动标签内容',
    device: false,
    arguments: [_tsplInteger('纵向偏移（点）', -300, 300, 0)],
  ),
  _tsplSetup(
    'SHIFT <xy>',
    '横向和纵向移动标签内容',
    wire: 'SHIFT',
    device: false,
    arguments: [
      _tsplInteger('横向偏移（点）', -300, 300, 0),
      _tsplInteger('纵向偏移（点）', -300, 300, 0),
    ],
  ),
  _tsplSetup(
    'COUNTRY',
    '选择手持键盘的地区',
    arguments: [
      _tsplSelect('地区编号', const [
        '001',
        '002',
        '003',
        '031',
        '032',
        '033',
        '034',
        '036',
        '038',
        '039',
        '041',
        '042',
        '044',
        '045',
        '046',
        '047',
        '048',
        '049',
        '055',
        '061',
        '351',
        '358',
      ]),
    ],
  ),
  _tsplSetup(
    'CODEPAGE',
    '选择字符代码页',
    arguments: [
      _tsplSelect('代码页', [
        'USA',
        'BRI',
        'GER',
        'FRE',
        'DAN',
        'ITA',
        'SPA',
        'SWE',
        'SWI',
        '437',
        '737',
        '850',
        '851',
        '852',
        '855',
        '857',
        '860',
        '861',
        '862',
        '863',
        '864',
        '865',
        '866',
        '869',
        '932',
        '936',
        '949',
        '950',
        'UTF-8',
        for (var n = 1250; n <= 1258; n++) '$n',
        for (var n = 1; n <= 10; n++) '8859-$n',
        '8859-15',
      ], 'UTF-8'),
    ],
  ),
  _tsplSetup(
    'PRINT <groups>',
    '打印标签（每组一份）',
    wire: 'PRINT',
    device: false,
    arguments: [_tsplInteger('组数', 1, 999999999, 1)],
  ),
  _tsplSetup(
    'SOUND',
    '播放提示音',
    arguments: [
      _tsplInteger('音级', 0, 9, 5),
      _tsplInteger('持续时间', 1, 4095, 200),
    ],
  ),
  _tsplSetup('CUT', '立即切纸'),
  _tsplMeasure('LIMITFEED', 'LIMITFEED', '限制检测标签时的走纸量', const [
    KoiNativeArgument._decimal('最大走纸量', 0, 65535, '250', 4),
  ], device: true),
  _tsplMeasure('LIMITFEED <paper>', 'LIMITFEED', '限制走纸并提供纸长与间隙阈值', const [
    KoiNativeArgument._decimal('最大走纸量', 0, 65535, '250', 4),
    KoiNativeArgument._decimal('最短纸长', 0, 65535, '60', 4),
    KoiNativeArgument._decimal('最大间隙', 0, 65535, '3', 4),
  ], device: true),
  _tsplSetup(
    'SELFTEST <page>',
    '打印指定自检页面',
    wire: 'SELFTEST',
    arguments: [
      _tsplSelect('页面', [
        'PATTERN',
        'ETHERNET',
        'WLAN',
        'RS232',
        'SYSTEM',
        'PRINTER',
        'Z',
        'BT',
      ]),
    ],
  ),
  _tsplSetup('EOJ', '等待此前的打印指令完成', device: false),
  _tsplSetup(
    'DELAY',
    '在继续执行前等待',
    device: false,
    arguments: [_tsplInteger('毫秒数', 0, 2147483647, 500)],
  ),
  _tsplSetup(
    'VERTICAL',
    '调节纵向打印比例',
    arguments: [
      const KoiNativeArgument._decimal('比例（百分数）', 90, 105, '100.0', 1),
    ],
  ),
  _tsplSetup('VERTICAL OFF', '关闭纵向尺寸调整'),
  for (final (kind, extension, label) in const [
    ('FIRMWARE', '.NEW', '备份固件'),
    ('CONFIG', '.CFG', '备份设备配置'),
  ]) ...[
    _tsplSetup(
      'EXPORT $kind',
      label,
      arguments: [_tsplQuoted('文件名', 'BACKUP$extension')],
      validate: (values) => _validateTsplExport(extension, values),
    ),
    _tsplSetup(
      'EXPORT $kind <device>',
      label,
      wire: 'EXPORT $kind',
      arguments: [
        _tsplSelect('存储设备', ['E', 'U', 'C']),
        _tsplQuoted('文件名', 'BACKUP$extension'),
      ],
      validate: (values) => _validateTsplExport(extension, values),
    ),
  ],
  for (final (id, label) in const [
    ('SET CUTTER', '设置自动全切'),
    ('SET PARTIAL_CUTTER', '设置自动半切'),
  ]) ...[
    _tsplSetup(
      id,
      label,
      arguments: [
        _tsplSelect('切纸模式', ['OFF', 'BATCH']),
      ],
    ),
    _tsplSetup(
      '$id <pieces>',
      label,
      wire: id,
      arguments: [_tsplInteger('每切一次的标签数', 0, 65535, 1)],
    ),
  ],
  _tsplSetup(
    'SET BACK',
    '设置切纸后的回退模式',
    arguments: [
      _tsplSelect('回退模式', ['ON', 'OFF', 'SUPRESS']),
    ],
  ),
  _tsplSetup(
    'SET REWIND',
    '设置回卷模式',
    arguments: [
      _tsplSelect('回卷模式', ['OFF', 'ON', 'RS232']),
    ],
  ),
  _tsplSetup(
    'SET GAP',
    '设置间隙传感器模式',
    arguments: [
      _tsplSelect('传感器模式', ['AUTO', 'OFF', '0,', 'REVERSE', 'OBVERSE']),
    ],
  ),
  _tsplSetup(
    'SET GAP <power>',
    '设置间隙传感器发光强度',
    wire: 'SET GAP',
    arguments: [_tsplInteger('强度', 0, 255, 1)],
  ),
  _tsplSetup(
    'SET BLINE',
    '设置黑标传感器模式',
    arguments: [
      _tsplSelect('检测模式', ['REVERSE', 'OBVERSE', 'PRINTSIDE', 'BACKSIDE']),
    ],
  ),
  _tsplSetup(
    'SET RIBBON',
    '设置碳带检测与卷绕方向',
    arguments: [
      _tsplSelect('碳带模式', ['OFF', 'ON', 'INSIDE', 'OUTSIDE']),
    ],
  ),
  for (final (mnemonic, label) in const [
    ('SET STRIPER', '设置剥离功能'),
    ('SET HEAD', '设置打印头打开检测'),
    ('SET ENCODER', '设置碳带编码器检测'),
    ('SET RIBBONEND', '设置碳带用尽检测'),
    ('SET REPRINT', '设置故障恢复后的补打'),
    ('SET APPLICATOR', '设置贴标机接口'),
    ('SET RIBBON_SAVER', '设置碳带节省'),
    ('SET SBPLIMCMD', '设置 SBPL 仿真'),
    ('SET DPLIMCMD', '设置 DPL 仿真'),
    ('SET ZPLIMCMD', '设置 ZPL 仿真'),
    ('SET COVER', '设置盖板打开检测'),
    ('SET DAYLIGHT_SAVE', '设置夏令时开关'),
    ('SET MENULOCK', '设置面板菜单锁'),
  ])
    _tsplSetup(mnemonic, label, arguments: [_tsplOnOff]),
  _tsplSetup(
    'SET MENULOCK <password>',
    '设置面板菜单锁的密码',
    arguments: const [
      KoiNativeArgument._text('四位密码（可加双引号）', '0000', _ArgumentWire.text),
    ],
    encode: (values) {
      // Page 321 gives a numeric parameter and a quoted four-digit example.
      // Keep the legacy numeric path, including zero padding for short PINs.
      final input = values.single;
      const number = KoiNativeArgument._integer('四位密码', 0, 9999, '0000');
      final pin = RegExp(r'^"[0-9]{4}"$').hasMatch(input)
          ? input
          : number.validate(input).padLeft(4, '0');
      return ascii.encode('SET MENULOCK $pin\r\n');
    },
  ),
  _tsplSetup(
    'SET COM1',
    '设置串口速率、校验、数据位和停止位',
    arguments: [
      _tsplSelect('波特率代码', ['24', '48', '96', '19', '38', '57', '115'], '96'),
      _tsplSelect('校验', ['N', 'E', 'O']),
      _tsplSelect('数据位', ['8', '7']),
      _tsplSelect('停止位', ['1', '2']),
    ],
  ),
  _tsplSetup(
    'SET PRINTKEY',
    '设置按键打印模式',
    arguments: [
      _tsplSelect('模式', ['OFF', 'ON', 'AUTO']),
    ],
  ),
  _tsplSetup(
    'SET PRINTKEY <copies>',
    '设置每次按键打印份数',
    wire: 'SET PRINTKEY',
    arguments: [_tsplInteger('标签数', 1, 65535, 1)],
  ),
  _tsplSetup(
    'SET FEED_LEN',
    '设置走纸键的走纸长度',
    arguments: [_tsplInteger('走纸长度（点）', 1, 65535, 100)],
  ),
  _tsplSetup(
    'SET USBHOST',
    '设置 USB 主机输入设备',
    arguments: [
      _tsplSelect('设备', ['KEYBOARD', 'SCANNER']),
    ],
  ),
  _tsplSetup(
    'SET RESPONSE',
    '设置打印状态回传',
    arguments: [
      _tsplSelect('回传模式', ['OFF', 'ON', 'BATCH']),
    ],
  ),
  _tsplSetup(
    'SET RESPONSE <job>',
    '设置带作业标识的打印状态回传',
    wire: 'SET RESPONSE',
    arguments: [
      _tsplQuoted('作业标识', 'JOB1'),
      _tsplSelect('回传模式', ['ON', 'OFF', 'BATCH']),
    ],
  ),
  _tsplSetup(
    'SET REGISTRATION',
    '选择混合长度标签的定位模式',
    arguments: [
      _tsplSelect('定位模式', ['BYSIZE', 'ACTUAL']),
    ],
  ),
  _tsplSetup(
    'SET SENSOR_REF',
    '设置传感器参考模式',
    arguments: [
      _tsplSelect('参考模式', ['AUTO', 'MANUAL']),
    ],
  ),
  _tsplSetup(
    'SET PRINTQUALITY',
    '设置打印质量',
    arguments: [
      _tsplSelect('打印质量', ['STANDARD', 'DRAFT', 'OPTIMUM']),
    ],
  ),
  for (final (id, label, unit, standard) in const [
    ('SET STANDBYTIME', '设置待机计时', '秒', 120),
    ('SET SLEEPTIME', '设置休眠计时', '分钟', 30),
  ]) ...[
    _tsplSetup(id, label, arguments: [_tsplInteger(unit, 0, 65534, standard)]),
    _tsplSetup('$id OFF', '关闭计时'),
  ],
  for (var n = 1; n <= 3; n++)
    _tsplSetup('SET LED$n', '设置面板指示灯的默认功能', arguments: [_tsplOnOff]),
  for (var n = 0; n <= 6; n++) ...[
    _tsplSetup(
      'SET KEY$n',
      '选择面板按键功能',
      arguments: [
        _tsplSelect('按键功能', [
          'DEFAULT',
          'ON',
          'OFF',
          'MENU',
          'PAUSE',
          'FEED',
          'BACKFEED',
          'FORMFEED',
          'CUT',
        ]),
      ],
    ),
    _tsplSetup(
      'SET KEY$n PRINT',
      '把面板按键设为打印指定份数',
      arguments: [_tsplInteger('份数', 1, 31999, 1)],
    ),
    _tsplSetup(
      'SET KEY$n INPUT',
      '把面板按键设为输出指定文本',
      arguments: [_tsplQuoted('输出文本', 'ABC')],
    ),
  ],
  _tsplSetup(
    'BT NAME',
    '设置蓝牙设备名称',
    arguments: [_tsplQuoted('蓝牙名称', 'TSC001', 15)],
  ),
  _tsplSetup(
    'BT PINCODE',
    '设置蓝牙配对 PIN',
    arguments: [_tsplQuoted('配对 PIN', '1234', 15)],
  ),
  for (final quoted in const [true, false])
    _tsplSetup(
      quoted ? 'BT PAIRMODE' : 'BT PAIRMODE <unquoted>',
      '选择蓝牙配对方式',
      wire: 'BT PAIRMODE',
      arguments: [
        KoiNativeArgument._choice(
          '配对方式',
          const ['SSP_JUSTWORK', 'LEGACY', 'SSP_USERCONFIRM'],
          'SSP_JUSTWORK',
          quoted ? _ArgumentWire.quoted : _ArgumentWire.text,
        ),
      ],
    ),
  _tsplSetup(
    'BT MODE',
    '选择 MFi 蓝牙模块模式',
    arguments: [
      _tsplSelect('蓝牙模式', ['BT3.0', 'BT4.0', 'DUAL']),
    ],
  ),
  _tsplSetup(
    'BT MODE <wlan>',
    '选择 Wi-Fi 模块的蓝牙模式',
    wire: 'BT MODE',
    arguments: [
      const KoiNativeArgument._choice(
        '蓝牙模式',
        ['BT2.1', 'BT4.0'],
        'BT2.1',
        _ArgumentWire.quoted,
      ),
    ],
  ),
  _tsplSetup(
    'WLAN SSID',
    '设置 Wi-Fi 网络名称',
    arguments: [_tsplQuoted('SSID', 'WORKSHOP', 32)],
  ),
  _tsplSetup('WLAN MODULE SAVECFG', '保存无线模块设置'),
  _tsplSetup(
    'WLAN WPA',
    '设置 WPA 密钥',
    arguments: [_tsplQuoted('WPA 密钥', 'example1', 64)],
    validate: _validateTsplWpa,
  ),
  _tsplSetup('WLAN WPA OFF', '关闭 WPA 模式'),
  _tsplSetup(
    'WLAN WEP',
    '设置 WEP 密钥',
    arguments: [
      _tsplInteger('密钥位置', 1, 4, 1),
      _tsplQuoted('WEP 密钥', 'ABCDE', 26),
    ],
    validate: _validateTsplWep,
  ),
  _tsplSetup('WLAN WEP OFF', '关闭 WEP 模式'),
  for (final interface in const ['WLAN', 'NET']) ...[
    _tsplSetup('$interface DHCP', '启用 DHCP 自动获取地址'),
    _tsplSetup(
      '$interface IP',
      '设置静态 IPv4 地址',
      arguments: [
        _tsplQuoted('IPv4 地址', '192.168.10.40', 15),
        _tsplQuoted('子网掩码', '255.255.255.0', 15),
        _tsplQuoted('网关', '192.168.10.1', 15),
      ],
      validate: _validateTsplNetworkAddress,
    ),
    _tsplSetup('$interface PORT', '设置打印端口', arguments: [_tsplPort]),
  ],
  _tsplSetup('NET NAME', '设置打印服务器名称', arguments: [_tsplQuoted('服务器名称', 'TSC')]),
  _tsplSetup(
    'NET DNS',
    '设置静态地址模式的 DNS 服务器',
    arguments: [
      _tsplQuoted('主 DNS', '192.168.10.1', 15),
      _tsplQuoted('备用 DNS', '192.168.10.2', 15),
    ],
    validate: _validateTsplNetworkAddress,
  ),
  _tsplSetup(
    'NET SNMP',
    '设置 SNMP 版本（通过 USB）',
    arguments: [
      _tsplSelect('SNMP 模式', ['OFF', 'V1', 'V2C', 'V3']),
    ],
  ),
  _tsplSetup('INITIALPRINTER', '恢复打印机出厂设置'),
  _tsplSetup(
    'SET COUNTER',
    '设置计数器步长',
    arguments: [
      _tsplInteger('计数器编号', 0, 60, 0),
      _tsplInteger('步长', -999999999, 999999999, 1),
    ],
    encode: (values) => Uint8List.fromList(
      ascii.encode('SET COUNTER @${values.join(' ')}\r\n'),
    ),
  ),
  _tsplSetup(
    '@n=',
    '设置计数器的初始值',
    arguments: [
      _tsplInteger('计数器编号', 0, 60, 0),
      _tsplQuoted('初始值', '0001', 101),
    ],
    encode: (values) {
      final counter = values[0];
      final value = values[1];
      final escaped = value.replaceAll('"', r'\"');
      return Uint8List.fromList(ascii.encode('@$counter="$escaped"\r\n'));
    },
  ),
  _tsplSetup(
    'SET AUTORUN',
    '设置开机自动运行的 BAS 文件',
    arguments: [_tsplQuoted('BAS 文件名', 'AUTO.BAS')],
    validate: (values) {
      final filename = values.single;
      _tsplCheckFilename(filename, _tsplFilename);
      if (filename.length <= 4 || !filename.toUpperCase().endsWith('.BAS')) {
        throw const FormatException('自动运行文件须使用 .BAS 扩展名');
      }
    },
  ),
  _tsplSetup(
    'SET DAYLIGHT_SAVE <schedule>',
    '设置夏令时的开始和结束时间',
    wire: 'SET DAYLIGHT_SAVE',
    arguments: [
      _tsplQuoted('开始时间', 'MAR SECOND SUN 2:00', 40),
      _tsplQuoted('结束时间', 'NOV FIRST SUN 3:00', 40),
    ],
    validate: (values) {
      if (!values.every(_tsplDaylightRule.hasMatch)) {
        throw const FormatException('夏令时须指定月份、日期或星期规则及整点时刻');
      }
    },
  ),
  for (final (argument, label) in const [
    ('IMAGE', '在液晶屏显示图像缓冲'),
    ('OFF', '关闭液晶屏图像模式'),
    ('CLS', '清空液晶屏图像缓冲'),
  ])
    _tsplSetup('DISPLAY $argument', label),
  _tsplSetup(
    'DISPLAY <colors>',
    '设置液晶屏前景和背景色',
    wire: 'DISPLAY',
    arguments: [
      _tsplInteger('前景色（十进制 RGB）', 0, 0xffffff, 0),
      _tsplInteger('背景色（十进制 RGB）', 0, 0xffffff, 0xffffff),
    ],
  ),
  for (final (variant, thickness, corner) in const [
    ('bar', false, false),
    ('frame', true, false),
    ('rounded', true, true),
  ])
    _tsplSetup(
      'DISPLAY <$variant>',
      '在液晶屏绘制矩形',
      wire: 'DISPLAY',
      arguments: [
        _tsplInteger('X', 0, 65535, 10),
        _tsplInteger('Y', 0, 65535, 10),
        _tsplInteger('宽度', 1, 65535, 80),
        _tsplInteger('高度', 1, 65535, 40),
        if (thickness) _tsplInteger('边框厚度', 1, 65535, 1),
        if (corner) _tsplInteger('圆角半径', 0, 32767, 4),
      ],
      validate: (values) {
        final width = int.parse(values[2]);
        final height = int.parse(values[3]);
        final side = width < height ? width : height;
        if ((thickness && int.parse(values[4]) > side) ||
            (corner && int.parse(values[5]) * 2 > side)) {
          throw const FormatException('液晶屏矩形的边框厚度或圆角半径超出尺寸');
        }
      },
    ),
  _tsplSetup(
    'DISPLAY <bmp>',
    '在液晶屏显示 BMP',
    wire: 'DISPLAY',
    arguments: [
      _tsplInteger('X', 0, 65535, 10),
      _tsplInteger('Y', 0, 65535, 10),
      _tsplQuoted('BMP 文件名', 'ICON.BMP'),
    ],
    validate: (values) => _validateTsplExport('.BMP', values),
  ),
  for (final (variant, argumentCount) in const [
    ('text', 0),
    ('rotate', 1),
    ('scale', 2),
    ('scale-xy', 3),
    ('align', 4),
  ])
    _tsplSetup(
      'DISPLAY <$variant>',
      '在液晶屏显示文字',
      wire: 'DISPLAY',
      arguments: [
        _tsplInteger('X', 0, 65535, 10),
        _tsplInteger('Y', 0, 65535, 10),
        _tsplQuoted('字体', '1'),
        if (argumentCount >= 1) _tsplSelect('旋转角度', ['0', '90', '180', '270']),
        if (argumentCount == 2) _tsplInteger('缩放倍数', 1, 255, 1),
        if (argumentCount >= 3) ...[
          _tsplInteger('横向倍数', 1, 255, 1),
          _tsplInteger('纵向倍数', 1, 255, 1),
        ],
        if (argumentCount == 4) _tsplSelect('对齐方式', ['1', '2', '3']),
        _tsplQuoted('内容', 'SAMPLE'),
      ],
    ),
  for (final (mnemonic, min, max, sample) in const [
    ('YEAR', 0, 99, 26),
    ('MONTH', 1, 12, 1),
    ('DATE', 1, 31, 1),
    ('HOUR', 0, 23, 12),
    ('MINUTE', 0, 59, 0),
    ('SECOND', 0, 59, 0),
  ]) ...[
    for (final quoted in const [false, true])
      _tsplSetup(
        quoted ? '@$mnemonic' : mnemonic,
        '写入打印机实时时钟的 $mnemonic 字段',
        arguments: [_tsplInteger('数值', min, max, sample)],
        encode: (values) {
          final number = values.single.padLeft(2, '0');
          final command = quoted
              ? '@$mnemonic = "$number"'
              : '$mnemonic = $number';
          return Uint8List.fromList(ascii.encode('$command\r\n'));
        },
      ),
  ],
  _tsplSetup(
    '@LABEL',
    '设置已打印标签计数器',
    arguments: [_tsplInteger('已打印标签数', 0, 999999999, 0)],
    wire: '@LABEL=',
  ),
  _tsplSetup(
    '@LABEL <quoted>',
    '以引号数值设置已打印标签计数器',
    arguments: [_tsplInteger('已打印标签数', 0, 999999999, 0)],
    encode: (values) => _tsplBasicLine('@LABEL="${values.single}"'),
  ),
];
