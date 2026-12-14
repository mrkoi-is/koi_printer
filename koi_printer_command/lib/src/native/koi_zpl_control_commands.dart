part of 'koi_native_commands.dart';

const _zplYesNo = ['N', 'Y'];
const List<String> _zplOptionalYesNo = [..._zplYesNo, ''];
const _zplOrientation = KoiNativeArgument._choice(
  '方向（顺时针 N/R/I/B）',
  ['N', 'R', 'I', 'B', ''],
  'N',
);

final _zplControlCommands = <KoiNativeCommand>[
  for (final (id, label, reply) in const [
    ('^HH', '返回打印机配置（格式内）', KoiNativeReplyFormat.responseWindow),
    ('^HT', '查询链接字体清单（格式内）', KoiNativeReplyFormat.responseWindow),
    ('~HB', '查询便携式打印机电池状态', KoiNativeReplyFormat.zplBattery),
    ('~HD', '查询打印头诊断', KoiNativeReplyFormat.responseWindow),
    ('~HI', '查询机型、固件、分辨率和内存', KoiNativeReplyFormat.zplIdentification),
    ('~HM', '查询主机 RAM 容量', KoiNativeReplyFormat.zplRam),
    ('~HU', '查询 ZebraNet 告警设置', KoiNativeReplyFormat.responseWindow),
  ])
    KoiNativeCommandCatalog._line(
      KoiCommandProtocol.zpl,
      id,
      label,
      const [],
      true,
      _fixedReply(reply),
    ),
  for (final (id, label) in const [
    ('~DN', '取消图形下载模式'),
    ('~JA', '清除缓冲格式并取消打印批次'),
    ('~JD', '启用通信诊断'),
    ('~JE', '退出通信诊断'),
    ('~JG', '打印介质传感器校准图'),
    ('~JL', '自动测量标签长度'),
    ('~JN', '打印头自检失败时停止打印'),
    ('~JO', '打印头自检失败时允许继续'),
    ('~JP', '清除当前格式并暂停'),
    ('~JQ', '终止 Zebra BASIC 会话'),
    ('~JR', '执行上电重置'),
    ('~JX', '取消正在接收的格式'),
    ('~PR', '通过贴标机配置重印上一张'),
    ('~WC', '打印设备配置标签'),
  ])
    KoiNativeCommandCatalog._line(
      KoiCommandProtocol.zpl,
      id,
      label,
      const [],
      true,
    ),
  // P1134473-11EN p. 306 requires a separate transmission in ^MMD mode.
  KoiNativeCommand._(
    KoiCommandProtocol.zpl,
    '~JK',
    '延迟切纸（^MMD 模式，须单独发送）',
    const [],
    ascii.encode('~JK'),
    deviceOperation: true,
    requiresSeparateTransmission: true,
  ),
  for (final (id, label, argument, device) in const [
    (
      '^CN',
      '立即切纸（KR403）',
      KoiNativeArgument._choice('切纸模式', ['0', '1'], '0'),
      true,
    ),
    (
      '^CP',
      '移走出纸口标签（KR403）',
      KoiNativeArgument._choice('出纸动作', ['0', '1', '2'], '0'),
      true,
    ),
    (
      '^JB',
      '初始化闪存',
      KoiNativeArgument._choice('闪存位置', ['A', 'B', 'E'], 'E'),
      true,
    ),
    ('~JF', '设置低电压暂停', KoiNativeArgument._choice('暂停', _zplYesNo, 'Y'), true),
    (
      '^JU',
      '加载或保存设备配置',
      KoiNativeArgument._choice('操作（S 为保存）', ['A', 'F', 'N', 'R', 'S'], 'S'),
      true,
    ),
    (
      '^JZ',
      '故障解除后重印部分标签',
      KoiNativeArgument._choice('重印', _zplYesNo, 'Y'),
      true,
    ),
    (
      '^LR',
      '反转格式内后续字段的颜色',
      KoiNativeArgument._choice('反色', _zplYesNo, 'N'),
      false,
    ),
    (
      '^LS',
      '整体向左偏移',
      KoiNativeArgument._integer('偏移点数', -9999, 9999, '0'),
      false,
    ),
    (
      '^LT',
      '调整标签顶部位置',
      KoiNativeArgument._integer('偏移点数（扩展范围按机型）', -240, 240, '0'),
      false,
    ),
    ('^MC', '打印后清除位图', KoiNativeArgument._choice('清除', _zplYesNo, 'Y'), false),
    (
      '^MT',
      '选择热敏或热转印',
      KoiNativeArgument._choice('介质类型', ['T', 'D'], 'D'),
      true,
    ),
    (
      '^PF',
      '高速跳过标签底部空白',
      KoiNativeArgument._integer('点行数', 0, 32000, '0'),
      false,
    ),
    (
      '^PM',
      '镜像打印可打印区域',
      KoiNativeArgument._choice('镜像', _zplYesNo, 'N'),
      false,
    ),
    (
      '^PN',
      '立即送出标签（KR403）',
      KoiNativeArgument._integer('额外走纸毫米数', 0, 255, '0'),
      true,
    ),
    (
      '^PO',
      '设置标签打印方向',
      KoiNativeArgument._choice('方向（I 为旋转 180°）', ['N', 'I'], 'N'),
      false,
    ),
  ])
    KoiNativeCommandCatalog._line(KoiCommandProtocol.zpl, id, label, [
      argument,
    ], device),
  KoiNativeCommandCatalog._line(KoiCommandProtocol.zpl, '^FR', '反转单一字段颜色'),
  KoiNativeCommandCatalog._line(KoiCommandProtocol.zpl, '^XB', '抑制标签前送和回退'),
  KoiNativeCommandCatalog._line(
    KoiCommandProtocol.zpl,
    '^FW',
    '设置默认字段方向和对齐',
    const [
      _zplOrientation,
      KoiNativeArgument._choice('对齐（留空为原有方式）', ['', '0', '1', '2'], ''),
    ],
  ),
  KoiNativeCommandCatalog._line(
    KoiCommandProtocol.zpl,
    '^PQ',
    '设置总份数、暂停与复印',
    const [
      KoiNativeArgument._optionalInteger('总标签数', 1, 99999999, '1'),
      KoiNativeArgument._optionalInteger('每组暂停间隔（0 为不停）', 0, 99999999, '0'),
      KoiNativeArgument._optionalInteger('每个序列号复印数', 0, 99999999, '0'),
      KoiNativeArgument._choice('跳过暂停', _zplOptionalYesNo, 'N'),
      KoiNativeArgument._choice('RFID 作废标签时切纸', _zplOptionalYesNo, 'Y'),
    ],
  ),
  const KoiNativeCommand._(
    KoiCommandProtocol.zpl,
    '^FX',
    '添加非打印注释',
    [KoiNativeArgument._text('注释', 'SAMPLE NOTE', _ArgumentWire.text)],
    [0x5e, 0x46, 0x58],
    suffix: '^FS',
  ),
];
