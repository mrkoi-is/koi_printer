part of 'koi_native_commands.dart';

final _cpclLabelSession = KoiNativeCommand._(
  KoiCommandProtocol.cpcl,
  '!',
  '开始标签会话',
  const [
    KoiNativeArgument._decimal('横向偏移', 0, 65535, '0', 4),
    KoiNativeArgument._choice('水平分辨率', ['100', '200'], '200'),
    KoiNativeArgument._choice('垂直分辨率', ['100', '200'], '200'),
    KoiNativeArgument._decimal('标签高度', 0, 65535, '400', 4),
    KoiNativeArgument._integer('份数', 0, 1024, '1'),
  ],
  const [],
  cpclOpensSession: true,
  encodeCpclValues: (values, syntax) {
    var offset = values.first;
    if (offset.startsWith('-')) {
      throw const FormatException('标签会话的横向偏移不能以负号开头');
    }
    // The firmware recognizes a label session only if the offset starts
    // with a digit. Other unit-number fields do not have that restriction.
    if (offset.startsWith('+')) offset = offset.substring(1);
    if (offset.startsWith('.')) offset = '0$offset';
    return ascii.encode(
      '! $offset ${values.skip(1).join(' ')}${syntax._lineEnding}',
    );
  },
);

/// Decoders for CPCL printer status and utility replies.
abstract interface class KoiCpclStatusReply {
  /// Decodes the NUL-terminated `MM-DD-YYYY` date from GET-DATE.
  /// The returned UTC value represents the calendar date without a time zone.
  static DateTime? tryDecodeDate(List<int> reply) {
    final date = _cpclClockText(reply, 10);
    return date == null ? null : _parseCpclDate(date);
  }

  /// Decodes the NUL-terminated 24-hour `HH:MM:SS` time from GET-TIME.
  static ({int hour, int minute, int second})? tryDecodeTime(List<int> reply) {
    final time = _cpclClockText(reply, 8);
    return time == null ? null : _parseCpclTime(time);
  }

  /// Decodes the un-terminated `yes` or `no` reply from VCHECKSUM.
  static bool? tryDecodeFirmwareVerification(List<int> reply) =>
      switch (reply) {
        [0x79, 0x65, 0x73] => true,
        [0x6e, 0x6f] => false,
        _ => null,
      };

  /// Decodes the complete CRLF-terminated lines from MCR or MCR-QUERY.
  ///
  /// Track contents and configured prefixes remain byte-exact.
  static List<Uint8List>? tryDecodeMagneticReaderLines(List<int> reply) {
    if (reply.any((byte) => byte <= 0 || byte > 255)) return null;
    final lines = <Uint8List>[];
    var start = 0;
    for (var index = 0; index < reply.length; index++) {
      if (reply[index] == 10) return null;
      if (reply[index] != 13) continue;
      if (index + 1 == reply.length || reply[index + 1] != 10) return null;
      lines.add(Uint8List.fromList(reply.sublist(start, index)));
      start = ++index + 1;
    }
    return start == reply.length ? lines : null;
  }

  /// Decodes the one-byte reply to `ESC h`.
  static ({
    bool busy,
    bool paperOut,
    bool headOpen,
    bool batteryLow,
    bool resetPending,
    bool motorReversed,
    int contrast,
  })?
  tryDecodePrimary(List<int> reply) {
    if (reply.length != 1 || reply.single < 0 || reply.single > 255) {
      return null;
    }
    final status = reply.single;
    return (
      busy: status & 0x01 != 0,
      paperOut: status & 0x02 != 0,
      headOpen: status & 0x04 != 0,
      batteryLow: status & 0x08 != 0,
      resetPending: status & 0x10 != 0,
      motorReversed: status & 0x20 != 0,
      contrast: status >> 6,
    );
  }

  /// Decodes the single-byte `ESC i` reply including the raw ribbon flag.
  /// Direct thermal Link-OS models may always set that flag.
  static ({bool paperJammed, bool labelPresent, bool paperOut, bool noRibbon})?
  tryDecodeSecondary(List<int> reply) {
    if (reply.length != 1 || reply.single < 0 || reply.single > 255) {
      return null;
    }
    final status = reply.single;
    if (status & 0x0f != 0) return null;
    return (
      paperJammed: status & 0x10 != 0,
      labelPresent: status & 0x20 != 0,
      paperOut: status & 0x40 != 0,
      noRibbon: status & 0x80 != 0,
    );
  }

  /// Decodes the big-endian 16-bit user label count from `ESC JRU`.
  static int? tryDecodeLabelCount(List<int> reply) {
    if (reply.length != 2 || reply.any((byte) => byte < 0 || byte > 255)) {
      return null;
    }
    return reply[0] * 256 + reply[1];
  }
}

String? _cpclClockText(List<int> reply, int length) {
  if (reply.length != length + 1 ||
      reply.last != 0 ||
      reply.take(length).any((byte) => byte < 0x20 || byte > 0x7e)) {
    return null;
  }
  return String.fromCharCodes(reply, 0, length);
}

const _cpclDrawing = [
  KoiNativeArgument._decimal('起点 X', 0, 65535, '10', 4),
  KoiNativeArgument._decimal('起点 Y', 0, 65535, '10', 4),
  KoiNativeArgument._decimal('终点 X', 0, 65535, '80', 4),
  KoiNativeArgument._decimal('终点 Y', 0, 65535, '60', 4),
  KoiNativeArgument._decimal('线宽（0 时打印一条点线）', 0, 65535, '1', 4),
];
const _cpclPresentAt = [
  KoiNativeArgument._decimal('额外走纸量', 0, 20000, '24', 4),
  KoiNativeArgument._integer('延迟（每单位 0.125 秒）', 0, 240, '2'),
];

final _cpclControlCommands = <KoiNativeCommand>[
  for (final id in const ['AUTO-PACE', '! U1 AUTO-PACE']) ...[
    KoiNativeCommandCatalog._line(
      KoiCommandProtocol.cpcl,
      id,
      '等待取走标签后再打印',
      const [KoiNativeArgument._decimal('延时（每单位 0.125 秒）', 0, 65535, '4', 4)],
      true,
    ),
    KoiNativeCommand._(
      KoiCommandProtocol.cpcl,
      '$id <default>',
      '使用默认等待取标延时',
      const [],
      ascii.encode(id),
      deviceOperation: true,
      suffix: '\r\n',
    ),
  ],
  for (final (suffix, label, reply) in const [
    ('h', '查询打印机状态位', KoiNativeReplyFormat.singleByteStatus),
    ('i', '查询扩展状态位', KoiNativeReplyFormat.cpclExtendedStatus),
    ('v', '查询产品和固件信息', KoiNativeReplyFormat.cpclVersionInformation),
    ('I', '返回双键诊断报告', KoiNativeReplyFormat.responseWindow),
    ('JRU', '读取用户标签计数', KoiNativeReplyFormat.cpclLabelCount),
    ('N', '清除未确认重置状态', null),
    ('p', '关闭打印机电源', null),
    ('V', '打印双键诊断报告', null),
  ])
    KoiNativeCommand._(
      KoiCommandProtocol.cpcl,
      '<ESC>$suffix',
      label,
      const [],
      [0x1b, ...ascii.encode(suffix)],
      deviceOperation: true,
      reply: reply == null ? null : _fixedReply(reply),
    ),
  for (final (id, label, reply) in const [
    ('AUTOCAL', '校准当前间隙或黑标传感器', KoiNativeReplyFormat.cpclCalibration),
    ('NAME', '查询当前应用名称', KoiNativeReplyFormat.cpclVersionInformation),
    ('VERSION', '查询简短版本号', KoiNativeReplyFormat.cpclVersion),
    (
      'MAX-LABEL-HEIGHT',
      '查询最大标签高度',
      KoiNativeReplyFormat.cpclMaximumLabelHeight,
    ),
  ]) ...[
    KoiNativeCommandCatalog._line(
      KoiCommandProtocol.cpcl,
      id,
      label,
      const [],
      true,
      _fixedReply(reply),
    ),
    KoiNativeCommandCatalog._line(
      KoiCommandProtocol.cpcl,
      '! U1 $id',
      '$label（单行工具会话）',
      const [],
      true,
      _fixedReply(reply),
    ),
  ],
  for (final (id, label, device) in const [
    ('ABORT', '放弃当前标签会话', false),
    ('IN-CENTIMETERS', '选择厘米单位', false),
    ('IN-INCHES', '选择英寸单位', false),
    ('JOURNAL', '使用连续介质模式', true),
    ('LABEL', '使用标签介质模式', true),
    ('PACE', '暂停等候按键后打印下一张', true),
    ('NO-PACE', '取消逐张等待', true),
  ])
    KoiNativeCommandCatalog._line(
      KoiCommandProtocol.cpcl,
      id,
      label,
      const [],
      device,
    ),
  for (final (id, label, argument, device) in const [
    (
      'BEEP',
      '蜂鸣',
      KoiNativeArgument._integer('持续时间（每单位 0.125 秒）', 0, 65535, '8'),
      true,
    ),
    ('CONTRAST', '粗调打印浓度', KoiNativeArgument._integer('浓度等级', 0, 3, '0'), true),
    (
      'PREFEED',
      '设置打印前走纸量',
      KoiNativeArgument._decimal('走纸量', -4000, 4000, '24', 4),
      true,
    ),
    ('SPEED', '设置打印限速', KoiNativeArgument._integer('速度等级', 0, 5, '3'), true),
    (
      'TONE',
      '精调打印浓度',
      KoiNativeArgument._integer('浓度调整值', -100, 200, '0'),
      true,
    ),
    (
      'WAIT',
      '打印后等待',
      KoiNativeArgument._integer('等待时间（每单位 0.125 秒）', 0, 65535, '8'),
      false,
    ),
    (
      'SETBOLD',
      '设置预缩放字体加粗',
      KoiNativeArgument._decimal('加粗次数', 0, 999, '1', 4),
      false,
    ),
    ('SETSP', '设置字间距', KoiNativeArgument._decimal('间距', 0, 999, '0', 4), false),
    (
      'ROTATE',
      '设置可缩放字体逆时针角度',
      KoiNativeArgument._integer('逆时针角度', 0, 65535, '90'),
      false,
    ),
    (
      'R',
      '设置可缩放字体逆时针角度',
      KoiNativeArgument._integer('逆时针角度', 0, 65535, '90'),
      false,
    ),
  ])
    KoiNativeCommandCatalog._line(KoiCommandProtocol.cpcl, id, label, [
      argument,
    ], device),
  for (final id in const ['PRESENT-AT', 'PA'])
    KoiNativeCommandCatalog._line(
      KoiCommandProtocol.cpcl,
      id,
      '设置额外出纸并在下次走纸前收回',
      _cpclPresentAt,
      true,
    ),
  for (final id in const ['PAGE-WIDTH', 'PW'])
    KoiNativeCommandCatalog._line(KoiCommandProtocol.cpcl, id, '设置标签宽度', const [
      KoiNativeArgument._decimal('宽度（0 为自动）', 0, 65535, '576', 4),
    ]),
  for (final (id, label) in const [
    ('LEFT', '左对齐后续字段'),
    ('CENTER', '居中后续字段'),
    ('RIGHT', '右对齐后续字段'),
  ])
    KoiNativeCommand._(
      KoiCommandProtocol.cpcl,
      id,
      label,
      const [
        KoiNativeArgument._decimal(
          '对齐范围（0 为默认）',
          0,
          65535,
          '0',
          4,
          _ArgumentWire.optionalNumber,
        ),
      ],
      ascii.encode(id),
      encodeCpclValues: (values, syntax) {
        final range = values.single;
        final command = range.isEmpty ? id : '$id $range';
        return ascii.encode('$command${syntax._lineEnding}');
      },
    ),
  for (final (id, label) in const [
    ('BOX', '绘制矩形边框'),
    ('VBOX', '绘制纵向矩形边框'),
    ('LINE', '绘制直线'),
    ('L', '绘制直线'),
    ('INVERSE-LINE', '绘制反色线'),
    ('IL', '绘制反色线'),
    ('REVERSE-LINE', '绘制反色线'),
    ('RL', '绘制反色线'),
  ])
    KoiNativeCommandCatalog._line(
      KoiCommandProtocol.cpcl,
      id,
      label,
      _cpclDrawing,
    ),
  KoiNativeCommandCatalog._line(
    KoiCommandProtocol.cpcl,
    'SETMAG',
    '设置预缩放字体倍数',
    const [
      KoiNativeArgument._integer('横向倍数', 0, 16, '0'),
      KoiNativeArgument._integer('纵向倍数', 0, 127, '0'),
    ],
  ),
  KoiNativeCommandCatalog._line(
    KoiCommandProtocol.cpcl,
    'BAUD',
    '设置串口波特率（即时生效）',
    const [
      KoiNativeArgument._choice('波特率', [
        '115200',
        '57600',
        '38400',
        '19200',
        '4800',
        '2400',
        '1200',
      ], '19200'),
    ],
    true,
  ),
];
