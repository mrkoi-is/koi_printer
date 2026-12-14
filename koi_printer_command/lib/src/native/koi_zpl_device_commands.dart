part of 'koi_native_commands.dart';

final _zplOmittedDescriptionName = RegExp(r'^([REBA]:)?(?=\.)');

const _zplEnableDisable = ['D', 'E'];
const _zplMemoryAliases = ['B', 'E', 'R', 'A', 'NONE'];
const _zplHostQueries = [
  'ES',
  'HA',
  'JT',
  'MA',
  'MI',
  'OD',
  'PH',
  'PP',
  'SN',
  'UI',
];
const _zplIpModes = ['A', 'B', 'C', 'D', 'G', 'R', 'P'];
const _zplEndPrintModes = ['0', '1', '2', '3', '4'];
const _zplJtCount = KoiNativeArgument._integer(
  '打印多少张后检测',
  0,
  9999,
  '0100',
  _ArgumentWire.decimal4,
);
const _zplPanelPin = KoiNativeArgument._integer(
  '四位面板密码',
  0,
  9999,
  '5678',
  _ArgumentWire.decimal4,
);
const _zplNetworkId = KoiNativeArgument._integer(
  '三位网络编号',
  1,
  999,
  '001',
  _ArgumentWire.decimal3,
);
const _zplIp = KoiNativeArgument._text(
  'IPv4 地址',
  '192.0.2.20',
  _ArgumentWire.text,
  15,
);
const _zplMask = KoiNativeArgument._text(
  '子网掩码',
  '255.255.255.0',
  _ArgumentWire.text,
  15,
);
const _zplGateway = KoiNativeArgument._text(
  '默认网关',
  '192.0.2.1',
  _ArgumentWire.text,
  15,
);
const _zplWins = KoiNativeArgument._text(
  'WINS 服务器',
  '0.0.0.0',
  _ArgumentWire.text,
  15,
);
const List<KoiNativeArgument> _zplIpPrefix = [
  _zplIp,
  _zplMask,
  _zplGateway,
  _zplWins,
];
const List<KoiNativeArgument> _zplNetworkOptions = [
  KoiNativeArgument._choice('检查连接超时', _zplYesNo, 'Y'),
  KoiNativeArgument._integer('超时秒数', 0, 9999, '300'),
  KoiNativeArgument._integer('ARP 广播间隔（分钟）', 0, 30, '0'),
  KoiNativeArgument._integer('RAW 打印端口', 1, 65535, '9100'),
];
const _zplAlerts = 'ABCDEFGHIJKLMNOPQRSTUV';
final _zplAlphanumeric = RegExp(r'^[a-zA-Z0-9]+$');
final _zplDomainLabel = RegExp(
  r'^[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?$',
);

void _validateZplIpFields(List<String> values, int start) {
  if (!values.skip(start).take(4).every(_sgdIsIpv4) ||
      !_sgdIsContiguousMask(values[start + 1])) {
    throw const FormatException('IPv4 地址或子网掩码无效');
  }
}

KoiNativeArgument _zplSensor(String label, int max, int example) =>
    KoiNativeArgument._integer(
      label,
      0,
      max,
      example.toString(),
      _ArgumentWire.decimal3,
    );

Uint8List _encodeZplVariableReturn(
  List<String> values,
  KoiZplSyntax syntax, {
  bool binary = false,
}) {
  final field = values[0];
  final count = values[1];
  final header = values[2];
  final trailer = values[3];
  final mode = values[4];
  String encode(String value) => binary
      ? syntax._fieldHex(_decodeHex(value))
      : syntax._escapeField(value, escapeDelimiter: true);
  final encodedHeader = encode(header);
  final encodedTrailer = encode(trailer);
  final fields = syntax._parameters(
    [field, count, encodedHeader, encodedTrailer, mode],
    trimTrailingEmpty: true,
  );
  final fieldHex = encodedHeader == header && encodedTrailer == trailer
      ? ''
      : syntax._enableFieldHex;
  return Uint8List.fromList(
    ascii.encode('$fieldHex${syntax._format}HV$fields'),
  );
}

const _zplVariableReturnField = KoiNativeArgument._optionalInteger(
  '字段编号',
  0,
  9999,
  '1',
);
const _zplVariableReturnCount = KoiNativeArgument._optionalInteger(
  '读取字节数',
  1,
  256,
  '64',
);
const _zplVariableReturnMode = KoiNativeArgument._choice(
  '响应时机',
  ['F', 'L', ''],
  'F',
);

final _zplDeviceCommands = <KoiNativeCommand>[
  for (final (id, label) in const [
    ('^LF', '打印字体链接清单'),
    ('^PP', '打印当前标签后暂停'),
    ('~EG', '擦除图像存储设备的图像'),
    ('~JB', '重置电池供电记忆卡'),
    ('~KB', '启动电池放电模式'),
    ('~NR', '将串行网络打印机恢复为透明模式'),
    ('~NT', '在串行网络打印机上进入透明模式'),
    ('~WL', '打印无线网络配置标签'),
    ('~WR', '重启无线电模块'),
  ])
    _zplForm(id, label, device: true),
  _zplForm(
    '^HV',
    '读取编号字段的内容',
    device: true,
    reply: _zplVerificationReply(binary: false),
    arguments: [
      _zplVariableReturnField,
      _zplVariableReturnCount,
      const KoiNativeArgument._text(
        '回复开头',
        '',
        _ArgumentWire.zplOptionalText,
        3072,
      ),
      const KoiNativeArgument._text(
        '回复结尾',
        '',
        _ArgumentWire.zplOptionalText,
        3072,
      ),
      _zplVariableReturnMode,
    ],
    encode: _encodeZplVariableReturn,
  ),
  _zplForm(
    '^HV <binary>',
    '读取编号字段并添加二进制回复边界',
    device: true,
    reply: _zplVerificationReply(binary: true),
    arguments: [
      _zplVariableReturnField,
      _zplVariableReturnCount,
      const KoiNativeArgument._hex('回复开头', '45 50 43 5B', (min: 0, max: 3072)),
      const KoiNativeArgument._hex('回复结尾', '5D 0D 0A', (min: 0, max: 3072)),
      _zplVariableReturnMode,
    ],
    encode: (values, syntax) =>
        _encodeZplVariableReturn(values, syntax, binary: true),
  ),
  _zplForm(
    '^HZ',
    '查询设备状态、格式设置或文件目录',
    device: true,
    reply: _fixedReply(KoiNativeReplyFormat.responseWindow),
    arguments: [
      _zplSelect('查询类型', ['A', 'F', 'L', 'R']),
    ],
  ),
  _zplForm(
    '^HZ <object>',
    '读取单个对象及其元数据',
    wire: '^HZO,',
    device: true,
    reply: _fixedReply(KoiNativeReplyFormat.responseWindow),
    allowTrailingExample: true,
    arguments: [
      const KoiNativeArgument._text(
        '存储设备、文件名（可省略）和扩展名',
        'R:SAMPLE.GRF',
        _ArgumentWire.text,
        22,
      ),
      _zplSelect('长文件名（可省略）', const ['', 'N', 'Y']),
    ],
    validate: (values) => _validateZplObject(
      values[0].replaceFirstMapped(
        _zplOmittedDescriptionName,
        (match) => '${match[1] ?? ''}UNKNOWN',
      ),
      extensions: const ['FNT', 'GRF', 'PNG', 'ZPL', 'DAT', 'ZOB', 'STO'],
      maxName: values[1] == 'Y' ? 16 : 8,
    ),
  ),
  _zplForm(
    '~WQ',
    '打印设备维护与状态信息标签',
    device: true,
    arguments: [_zplSelect('信息类型', _zplHostQueries)],
  ),
  _zplForm(
    '^CM',
    '映射字母对应的存储设备',
    device: true,
    arguments: [
      for (final slot in const ['B', 'E', 'R', 'A'])
        _zplSelect('$slot: 的存储设备', _zplMemoryAliases, slot),
      _zplSelect('允许同一设备多个别名', ['', 'M']),
    ],
    validate: (values) {
      final drives = values.take(4).where((drive) => drive != 'NONE').toList();
      // P1134473-11EN p. 161 explicitly limits M to these three mappings.
      if (values.last == 'M' &&
          !const {'EERA', 'BERE', 'EERE'}.contains(values.take(4).join())) {
        throw const FormatException('多别名仅支持 E,E,R,A、B,E,R,E 或 E,E,R,E');
      }
      if (values.last != 'M' && drives.toSet().length != drives.length) {
        throw const FormatException('启用多别名后才可重复使用存储设备');
      }
    },
  ),
  _zplForm(
    '^CO',
    '调整字体缓存',
    device: true,
    arguments: const [
      KoiNativeArgument._choice('启用缓存', ['', 'Y', 'N'], 'Y'),
      KoiNativeArgument._optionalInteger('增加空间（KB）', 1, 9999, '40'),
      KoiNativeArgument._choice('缓存类型', ['', '0', '1'], '0'),
    ],
    encode: (values, syntax) {
      final fields = syntax._parameters(values, trimTrailingEmpty: true);
      return Uint8List.fromList(ascii.encode('${syntax._format}CO$fields'));
    },
  ),
  _zplForm(
    '^JH',
    '设置耗材和打印头的预警条件',
    device: true,
    arguments: [
      _zplSelect('耗材预警', _zplEnableDisable),
      _zplInteger('每卷标签数', 100, 9999, 900),
      _zplSelect('已更换介质', _zplYesNo),
      _zplSelect('碳带长度编号', [
        'N',
        for (var n = 0; n <= 7; n++) '$n',
        for (var n = 10; n <= 16; n++) '$n',
      ], '7'),
      _zplSelect('已更换碳带', _zplYesNo),
      _zplSelect('维护预警', _zplEnableDisable),
      _zplInteger('清洁间隔编号', 0, 16, 7),
      _zplSelect('打印头已清洁', _zplYesNo),
      _zplInteger('打印头寿命阈值（英寸）', 0, 3500000, 1000000),
      _zplSelect('已更换打印头', _zplYesNo),
    ],
    validate: (values) {
      final life = int.parse(values[8]);
      if (life > 0 && life < 100) {
        throw const FormatException('寿命阈值须为 0 或至少 100 英寸');
      }
    },
  ),
  _zplForm(
    '~JI',
    '启动 ZBI 解释器',
    device: true,
    reply: _fixedReply(KoiNativeReplyFormat.responseWindow),
  ),
  _zplForm(
    '^JI',
    '启动 ZBI 并运行存储程序',
    device: true,
    // P1134473-11EN pp. 263–265. Echo does not select the console.
    reply: _fixedReply(KoiNativeReplyFormat.responseWindow),
    expectsReplyWhen: (values) => values.length > 1 && values[1] == 'Y',
    arguments: [
      _zplObject('E:START.BAS'),
      _zplSelect('启用控制台', _zplYesNo, 'Y'),
      _zplSelect('启用输入回显', _zplYesNo, 'Y'),
      _zplInteger('ZBI 内存（KB）', 20, 1024, 50),
    ],
    validate: (values) {
      _validateZplObject(values.first, extensions: const ['BAS', 'BAE']);
      if (!values.first.contains(':')) {
        throw const FormatException('ZBI 程序必须指定存储设备');
      }
    },
  ),
  _zplForm(
    '^JJ',
    '配置贴标设备的信号和重印',
    device: true,
    arguments: [
      _zplSelect('辅助接口模式', ['0', '1', '2']),
      _zplSelect('打印结束信号', _zplEndPrintModes),
      _zplSelect('打印开始信号', ['p', 'l']),
      _zplSelect('标签出错方式', ['f', 'e']),
      _zplSelect('允许重印信号', ['d', 'e']),
      _zplSelect('碳带低量信号', ['d', 'e'], 'e'),
    ],
  ),
  _zplForm(
    '^JM',
    '设置本机或减半的每毫米点数',
    device: true,
    arguments: [
      _zplSelect('分辨率模式', ['A', 'B']),
    ],
  ),
  _zplForm(
    '^JS',
    '选择介质传感器',
    device: true,
    arguments: [
      _zplSelect('传感器', ['A', 'R', 'T']),
    ],
  ),
  _zplForm(
    '~JS',
    '设置切纸后的回送比例',
    device: true,
    arguments: [
      _zplSelect('回送顺序与比例（设备按 10% 取整）', [
        'N',
        'A',
        'B',
        'O',
        // The printer accepts ~JS55 and rounds to 60% (p. 276).
        for (var n = 10; n <= 90; n++) '$n',
      ]),
    ],
  ),
  _zplForm('^JT', '设置打印头检测周期', device: true, arguments: [_zplJtCount]),
  _zplForm(
    '^JT <range>',
    '设置打印头检测周期及检测区间',
    wire: '^JT',
    device: true,
    arguments: [
      _zplJtCount,
      _zplSelect('手动指定区间', ['Y']),
      _zplInteger('起始点', 0, 9999, 0),
      _zplInteger('终止点', 0, 9999, 383),
    ],
    validate: (values) {
      if (int.parse(values[2]) > int.parse(values[3])) {
        throw const FormatException('起始点不能超过终止点');
      }
    },
  ),
  _zplForm(
    '^JW',
    '设置碳带张力',
    device: true,
    arguments: [
      _zplSelect('碳带张力', ['M', 'L', 'H']),
    ],
  ),
  _zplForm(
    '^KD',
    '设置面板显示的日期和时钟格式',
    device: true,
    arguments: [_zplInteger('格式编号', 0, 4, 0)],
  ),
  _zplForm(
    '^KL',
    '设置打印机面板语言',
    device: true,
    arguments: [_zplInteger('语言编号', 1, 20, 1)],
  ),
  _zplForm(
    '^KN',
    '设置打印机名称和说明',
    device: true,
    arguments: const [
      KoiNativeArgument._text('打印机名称', 'PRINTER1', _ArgumentWire.text, 16),
      KoiNativeArgument._text('打印机说明', 'DESK_PRINTER', _ArgumentWire.text, 35),
    ],
  ),
  _zplForm('^KP', '设置打印机面板密码', device: true, arguments: [_zplPanelPin]),
  _zplForm(
    '^MA',
    '设置打印头清洁和更换提醒',
    device: true,
    arguments: [
      _zplSelect('维护提醒类型', ['R', 'C', '']),
      _zplOptionalSelect('打印提醒标签', _zplYesNo),
      _zplOptionalInteger('首次提醒距离（更换用千米，清洁用米）', 0, 2000, 50),
      _zplOptionalInteger('重复提醒间隔（米）', 0, 2000, 0),
      _zplOptionalSelect('计数器单位', ['I', 'C', 'M']),
    ],
    validate: (values) {
      if (values[0] == 'R' &&
          values[2].isNotEmpty &&
          int.parse(values[2]) > 150) {
        throw const FormatException('打印头更换间隔须在 0–150 千米内');
      }
    },
  ),
  _zplForm(
    '^MI',
    '设置打印头维护提醒文案',
    device: true,
    arguments: [
      _zplSelect('维护提醒类型', ['R', 'C']),
      const KoiNativeArgument._text(
        '提示文字',
        'PLEASE REPLACE PRINTHEAD',
        _ArgumentWire.text,
        63,
      ),
    ],
  ),
  _zplForm(
    '^KP <level>',
    '设置面板密码及 S4M 密码等级',
    wire: '^KP',
    device: true,
    arguments: [_zplPanelPin, _zplInteger('S4M 密码等级', 1, 4, 3)],
  ),
  _zplForm(
    '^KV',
    '设置自助终端的切纸及出纸动作',
    device: true,
    arguments: [
      _zplInteger('部分切纸所留宽度（毫米）', 0, 60, 0),
      _zplInteger('切纸边距（毫米）', 2, 9, 9),
      _zplInteger('下一单到来时的动作', 0, 2, 0),
      _zplInteger('出纸等待秒数', 0, 300, 0),
      _zplInteger('出纸环长（毫米）', 0, 1023, 400),
    ],
    validate: (values) {
      final cut = int.parse(values[0]);
      final loop = int.parse(values[4]);
      if ((cut > 0 && cut < 10) || (loop > 0 && loop < 3)) {
        throw const FormatException('留纸宽度须至少 10 毫米，出纸环须至少 3 毫米，0 表示关闭');
      }
    },
  ),
  _zplForm(
    '^ML',
    '设置校准时允许的最大标签长度',
    device: true,
    arguments: [_zplInteger('点行数', 300, 32000, 4060)],
  ),
  _zplForm(
    '^MF',
    '设置开机和关闭打印头后的走纸动作',
    device: true,
    arguments: [
      _zplOptionalSelect('开机动作', ['N', 'F', 'C', 'L', 'S']),
      _zplOptionalSelect('关闭打印头后动作', ['N', 'F', 'C', 'L', 'S']),
    ],
  ),
  _zplForm(
    '^MM',
    '选择打印或贴标模式',
    device: true,
    arguments: [
      _zplSelect('打印模式', ['T', 'P', 'R', 'A', 'C', 'D', 'F', 'K']),
      _zplOptionalSelect('提前剥离', _zplYesNo),
    ],
  ),
  _zplForm(
    '^MN',
    '选择连续纸、间隙或黑标检测',
    device: true,
    arguments: [
      _zplSelect('介质类型', ['N', 'Y', 'W', 'M', 'A', 'V']),
    ],
  ),
  _zplForm(
    '^MN <mark>',
    '选择黑标介质并设置检测偏移',
    wire: '^MNM,',
    device: true,
    arguments: [_zplInteger('黑标偏移（点）', -240, 566, 0)],
  ),
  _zplForm(
    '^MP',
    '保护面板按键或设定项',
    device: true,
    arguments: [
      _zplSelect('保护方式', ['E', 'D', 'P', 'C', 'S', 'W', 'F', 'X', 'M']),
    ],
  ),
  _zplForm(
    '^MW',
    '设置打印头温度过低提示',
    device: true,
    arguments: [_zplSelect('低温提示', _zplYesNo)],
  ),
  _zplForm(
    '~PL',
    '设置自助终端的额外送出长度',
    device: true,
    arguments: const [
      KoiNativeArgument._integer(
        '额外出纸长度（毫米）',
        0,
        255,
        '000',
        _ArgumentWire.decimal3,
      ),
    ],
  ),
  _zplForm(
    '~PM',
    '配置退出保护模式和闪存擦除',
    device: true,
    arguments: [
      const KoiNativeArgument._text('打印机序列号', 'EXAMPLE01', _ArgumentWire.text),
      _zplOptionalInteger('闪存擦除次数', 0, 3, 0),
    ],
    validate: (values) {
      if (!_zplAlphanumeric.hasMatch(values.first)) {
        throw const FormatException('序列号须由字母和数字组成');
      }
    },
  ),
  _zplForm(
    '^PR',
    '设置打印、空白走纸和回送速度',
    arguments: [
      _zplOptionalSelect('打印速度', koiZplPrintSpeeds, '2'),
      _zplOptionalSelect('空白走纸速度', koiZplFeedSpeeds, '6'),
      _zplOptionalSelect('回送速度', koiZplFeedSpeeds),
    ],
  ),
  _zplForm(
    '~RO',
    '重置维护或 RFID 计数器',
    device: true,
    arguments: [
      _zplSelect('计数器', ['1', '2', '3', '4', 'C', 'R']),
    ],
  ),
  _zplForm(
    '^SC',
    '配置串行端口通信',
    device: true,
    arguments: [
      _zplSelect('波特率', [
        '110',
        '300',
        '600',
        '1200',
        '2400',
        '4800',
        '9600',
        '14400',
        '19200',
        '28800',
        '38400',
        '57600',
        '115200',
      ], '9600'),
      _zplSelect('数据位', ['8', '7']),
      _zplSelect('校验', ['N', 'E', 'O']),
      _zplSelect('停止位', ['1', '2']),
      _zplSelect('流控制', ['X', 'D', 'R', 'M']),
      _zplSelect('Zebra 协议', ['N', 'A', 'Z']),
    ],
  ),
  _zplForm(
    '^SI',
    '调整透射传感器的亮度或基准值',
    device: true,
    arguments: [
      _zplSelect('设置项', ['1', '2']),
      _zplInteger('传感器读数', 0, 196, 100),
    ],
  ),
  _zplForm(
    '^SR',
    '设置打印头电阻',
    device: true,
    arguments: const [
      KoiNativeArgument._integer(
        '打印头标示的阻值',
        488,
        1175,
        '0488',
        _ArgumentWire.decimal4,
      ),
    ],
  ),
  _zplForm(
    '^SS',
    '设置介质和碳带传感器参数',
    device: true,
    arguments: [
      _zplSensor('间隙传感器读数', 100, 0),
      _zplSensor('介质读数', 100, 0),
      _zplSensor('碳带读数', 100, 0),
      const KoiNativeArgument._integer(
        '标签点行数',
        1,
        32000,
        '1000',
        _ArgumentWire.decimal4,
      ),
      _zplSensor('介质 LED 强度', 255, 0),
      _zplSensor('碳带 LED 强度', 255, 0),
      _zplSensor('黑标读数', 100, 0),
      _zplSensor('黑标介质读数', 100, 0),
      _zplSensor('黑标 LED 强度', 255, 0),
    ],
  ),
  _zplForm(
    '^SZ',
    '选择 ZPL 语言版本',
    device: true,
    arguments: [
      _zplSelect('语言版本', ['2', '1']),
    ],
  ),
  _zplForm(
    '^ZZ',
    '配置空闲后自动关机',
    device: true,
    arguments: [
      _zplInteger('空闲秒数（0 为关闭）', 0, 999999, 0),
      _zplSelect('有待打印标签时也关机', _zplYesNo),
    ],
  ),
  _zplForm(
    '^NC',
    '选择有线或无线为主打印服务',
    device: true,
    arguments: [
      _zplSelect('主打印服务', ['1', '2']),
    ],
  ),
  _zplForm('~NC', '唤醒指定串行网络打印机', device: true, arguments: [_zplNetworkId]),
  _zplForm(
    '^KC',
    '设置打印服务器的 DHCP 客户端标识',
    device: true,
    arguments: [
      _zplSelect('标识来源', ['0', '1', '2', '3', '']),
      _zplSelect('生效接口', ['0', '1', '2', '3', '']),
      const KoiNativeArgument._text(
        '标识前缀（可留空）',
        '',
        _ArgumentWire.zplOptionalText,
        22,
      ),
      const KoiNativeArgument._text(
        '自定义标识',
        '',
        _ArgumentWire.zplOptionalText,
        120,
      ),
    ],
    encode: _encodeZplDhcpClientId,
  ),
  _zplForm(
    '^NB',
    '设置启动时是否检查有线打印服务器',
    device: true,
    arguments: [
      _zplSelect('检查方式', ['C', 'S']),
    ],
  ),
  _zplForm('^NI', '设置串行网络打印机的编号', device: true, arguments: [_zplNetworkId]),
  for (final id in const ['^ND', '^NS'])
    _zplForm(
      id,
      '设置打印服务的网络地址及 RAW 端口',
      device: true,
      arguments: [
        if (id == '^ND') _zplSelect('打印服务设备', ['1', '2', '3']),
        _zplSelect('地址分配方式', _zplIpModes),
        ..._zplIpPrefix,
        ..._zplNetworkOptions,
      ],
      validate: (values) => _validateZplIpFields(values, id == '^ND' ? 2 : 1),
    ),
  _zplForm(
    '^NN',
    '设置 SNMP 系统信息及团体名称',
    device: true,
    arguments: const [
      KoiNativeArgument._text('系统名', 'PRINTER1', _ArgumentWire.text, 17),
      KoiNativeArgument._text('联系人', 'OPERATOR', _ArgumentWire.text, 50),
      KoiNativeArgument._text('位置', 'DESK', _ArgumentWire.text, 50),
      KoiNativeArgument._text(
        'GET 团体',
        'public',
        _ArgumentWire.zplOptionalText,
        19,
      ),
      KoiNativeArgument._text(
        'SET 团体',
        'private',
        _ArgumentWire.zplOptionalText,
        19,
      ),
      KoiNativeArgument._text(
        'TRAP 团体',
        'public',
        _ArgumentWire.zplOptionalText,
        20,
      ),
    ],
    validate: (values) {
      if (values
          .skip(3)
          .any(
            (value) => value.isNotEmpty && !_zplAlphanumeric.hasMatch(value),
          )) {
        throw const FormatException('SNMP 团体名称只允许字母和数字');
      }
    },
  ),
  _zplForm(
    '^NP',
    '选择 IP 分配时使用的设备标识',
    device: true,
    arguments: [
      _zplSelect('设备标识', ['P', 'M']),
    ],
  ),
  _zplForm(
    '^NT',
    '设置 SMTP 服务器和打印服务域名',
    device: true,
    arguments: const [
      KoiNativeArgument._text(
        'SMTP IPv4 地址',
        '192.0.2.10',
        _ArgumentWire.text,
        15,
      ),
      KoiNativeArgument._text(
        '打印服务域名',
        'example.test',
        _ArgumentWire.text,
        253,
      ),
    ],
    validate: (values) {
      if (!_sgdIsIpv4(values.first) ||
          !values.last.split('.').every(_zplDomainLabel.hasMatch)) {
        throw const FormatException('SMTP IPv4 地址或域名无效');
      }
    },
  ),
  _zplForm(
    '^NW',
    '设置管理网页的登录认证时效',
    device: true,
    arguments: [_zplInteger('认证时效（分钟）', 0, 255, 5)],
  ),
  _zplForm(
    '^SQ',
    '开始或暂停告警消息',
    device: true,
    arguments: [
      _zplSelect('告警类型', [
        ..._zplAlerts.split('').where((id) => id != 'P'),
        'W',
        '*',
      ]),
      _zplSelect('目的途径', ['A', 'B', 'C', 'D', 'E', 'F', '*']),
      _zplOptionalSelect('暂停消息', _zplYesNo),
    ],
  ),
  _zplForm(
    '^SX',
    '设置 ZebraNet 告警路由',
    device: true,
    arguments: [
      _zplSelect('告警类型', [..._zplAlerts.split(''), '*']),
      _zplSelect('目的途径', ['D', 'A', 'B', 'C', 'E', 'F']),
      _zplOptionalSelect('事件出现时告警', _zplYesNo),
      _zplOptionalSelect('事件解除时告警', _zplYesNo),
      const KoiNativeArgument._text(
        '告警目的地址',
        '192.0.2.10',
        _ArgumentWire.zplOptionalText,
      ),
      _zplOptionalInteger('目的端口', 0, 65535, 9100),
    ],
  ),
];

Uint8List _encodeZplDhcpClientId(List<String> values, KoiZplSyntax syntax) {
  final mode = values[0];
  final device = values[1];
  final prefix = values[2];
  final identifier = values[3];
  final hex = mode == '3';
  if (hex &&
      [prefix, identifier].any(
        (value) =>
            value.length.isOdd || !KoiNativeArgument._hexDigits.hasMatch(value),
      )) {
    throw const FormatException('十六进制标识的每个字节须使用两位');
  }
  if (prefix.length > (hex ? 22 : 11)) {
    throw const FormatException('标识前缀超出 11 字节');
  }
  final custom = mode == '2' || hex;
  if (custom &&
      (identifier.length < (hex ? 4 : 2) ||
          identifier.length > (hex ? 120 : 60))) {
    throw const FormatException('自定义标识须为 2–60 字节');
  }
  if (!custom && identifier.isNotEmpty) {
    throw const FormatException('只有自定义模式可指定标识');
  }
  final fields = syntax._parameters(
    [mode, device, prefix, identifier],
    trimTrailingEmpty: true,
  );
  return Uint8List.fromList(ascii.encode('${syntax._format}KC$fields'));
}
