part of 'koi_native_commands.dart';

const _cpclDeviceToggle = ['0', '1'];

void _writeCpclQuoted(BytesBuilder bytes, List<int> value) {
  if (value.contains(0) || value.lastOrNull == 0x5c) {
    throw const FormatException('引号参数不能包含空字节或以反斜线结尾');
  }
  bytes.addByte(0x22);
  for (final byte in value) {
    if (byte == 0x22) bytes.addByte(0x5c);
    bytes.addByte(byte);
  }
  bytes.addByte(0x22);
}

KoiNativeCommand _cpclSetMacro(
  String verb, {
  bool binary = false,
}) => KoiNativeCommand._(
  KoiCommandProtocol.cpcl,
  '$verb${binary ? ' <bytes>' : ''}',
  '定义在线替换宏或清除宏列表',
  binary
      ? const [
          KoiNativeArgument._hex('匹配字节', '53 41 4D 50 4C 45', (
            min: 0,
            max: 4091,
          )),
          KoiNativeArgument._hex('替换字节', '4C 41 42 45 4C', (min: 0, max: 4091)),
        ]
      : const [
          KoiNativeArgument._lines('匹配内容', 'SAMPLE', 4091),
          KoiNativeArgument._lines('替换内容', 'LABEL', 4091),
        ],
  const [],
  deviceOperation: true,
  cpclOpensSession: verb.startsWith('! '),
  encodeValues: (values) {
    final find = binary
        ? _decodeHex(values.first)
        : _cpclMultilineBytes(values.first);
    final replacement = binary
        ? _decodeHex(values.last)
        : _cpclMultilineBytes(values.last);
    if (find.isEmpty && replacement.isNotEmpty) {
      throw const FormatException('清除宏列表时两个参数都须留空');
    }
    if (find.length + replacement.length + 5 > 4096) {
      throw const FormatException('匹配与替换内容合计最多 4091 字节');
    }
    final command = BytesBuilder(copy: false)..add(ascii.encode('$verb '));
    _writeCpclQuoted(command, find);
    command.addByte(0x3d);
    _writeCpclQuoted(command, replacement);
    return command.takeBytes();
  },
);

KoiNativeCommand _cpclLowBattery(String verb) => KoiNativeCommand._(
  KoiCommandProtocol.cpcl,
  verb,
  '配置电池电量过低时的提醒',
  const [
    KoiNativeArgument._choice('是否设置提示文字', _cpclDeviceToggle, '1'),
    KoiNativeArgument._lines(
      '提示文字（留空关闭文字提醒）',
      'The battery is low',
      100,
    ),
    KoiNativeArgument._choice('是否设置警报声', _cpclDeviceToggle, '1'),
    KoiNativeArgument._integer('警报时长（0 为关闭，每单位 0.125 秒）', 0, 65535, '24'),
  ],
  const [],
  deviceOperation: true,
  cpclOpensSession: verb.startsWith('! '),
  encodeCpclValues: (values, syntax) {
    final setText = values[0];
    final text = values[1];
    final setAlarm = values[2];
    final alarm = values[3];
    final command = BytesBuilder(copy: false)..add(ascii.encode(verb));
    if (setAlarm == '1') command.add(ascii.encode(' ALARM $alarm'));
    if (setText == '1') {
      final data = _cpclMultilineBytes(text);
      if (data.length > 100) throw const FormatException('低电量提示最多 100 字节');
      command.add(ascii.encode(' ALERT '));
      _writeCpclQuoted(command, data);
    }
    return (command..add(ascii.encode(syntax._lineEnding))).takeBytes();
  },
);

KoiNativeCommand _cpclMagneticReader(String verb) => KoiNativeCommand._(
  KoiCommandProtocol.cpcl,
  verb,
  '配置磁条读取器',
  [
    const KoiNativeArgument._integer('超时（0 为不限时，每单位 0.125 秒）', 0, 65535, '80'),
    for (final track in [1, 2, 3])
      KoiNativeArgument._choice(
        '读取磁道 $track',
        _cpclDeviceToggle,
        track == 1 ? '1' : '0',
      ),
    const KoiNativeArgument._choice('返回方式', ['', 'QUERY'], 'QUERY'),
    const KoiNativeArgument._choice('读取次数模式', ['SINGLE', 'MULTIPLE'], 'SINGLE'),
    const KoiNativeArgument._choice('读取成功时鸣响', ['', 'BELL'], ''),
    const KoiNativeArgument._choice('返回错误', ['', 'ERRORS'], ''),
    const KoiNativeArgument._choice('返回磁道编号', ['TN', 'NTN'], 'TN'),
    const KoiNativeArgument._text(
      '磁道编号分隔符（空值使用默认值）',
      '',
      _ArgumentWire.text,
      2,
    ),
    const KoiNativeArgument._text('出错时的前缀', '', _ArgumentWire.text, 11),
    const KoiNativeArgument._text('成功时的前缀', '', _ArgumentWire.text, 11),
    const KoiNativeArgument._text('成功时的后缀', '', _ArgumentWire.text, 11),
    const KoiNativeArgument._choice('回传接口选项', ['', 'TCP', 'SRF', 'SER'], ''),
  ],
  const [],
  deviceOperation: true,
  reply: _fixedReply(KoiNativeReplyFormat.cpclMagneticReader),
  expectsReplyWhen: (values) => values.length == 14 && values[4].isEmpty,
  cpclOpensSession: verb.startsWith('! '),
  encodeCpclValues: (values, syntax) {
    final timeout = values[0];
    final track1 = values[1];
    final track2 = values[2];
    final track3 = values[3];
    final query = values[4];
    final count = values[5];
    final bell = values[6];
    final errors = values[7];
    final trackName = values[8];
    final delimiter = values[9];
    final errorPrefix = values[10];
    final prefix = values[11];
    final postfix = values[12];
    final port = values[13];
    if ([track1, track2, track3].every((enabled) => enabled == '0')) {
      throw const FormatException('至少选择一条磁道');
    }
    if (delimiter.isNotEmpty && delimiter.length != 2) {
      throw const FormatException('磁道分隔符须为两个字符');
    }
    if ([
      delimiter,
      errorPrefix,
      prefix,
      postfix,
    ].any((value) => value.contains(' '))) {
      throw const FormatException('磁条读取器的分隔符及前后缀不能包含空格');
    }
    final fields = [
      verb,
      timeout,
      if (track1 == '1') 'T1',
      if (track2 == '1') 'T2',
      if (track3 == '1') 'T3',
      if (query.isNotEmpty) query,
      count,
      if (bell.isNotEmpty) bell,
      if (errors.isNotEmpty) errors,
      trackName,
      if (delimiter.isNotEmpty) 'DEL $delimiter',
      if (errorPrefix.isNotEmpty) 'EPREFIX $errorPrefix',
      if (prefix.isNotEmpty) 'PREFIX $prefix',
      if (postfix.isNotEmpty) 'POSTFIX $postfix',
      if (port.isNotEmpty) port,
    ];
    return ascii.encode('${fields.join(' ')}${syntax._lineEnding}');
  },
);

final _cpclDeviceCommands = <KoiNativeCommand>[
  for (final verb in const ['SET', '! U1 SET']) ...[
    _cpclSetMacro(verb),
    _cpclSetMacro(verb, binary: true),
  ],
  for (final verb in const [
    'ON-LOW-BATTERY',
    'OLB',
    '! U1 ON-LOW-BATTERY',
    '! U1 OLB',
  ]) ...[
    _cpclLowBattery(verb),
    if (verb.startsWith('!'))
      KoiNativeCommandCatalog._line(
        KoiCommandProtocol.cpcl,
        '$verb NONE',
        '关闭低电量提醒',
        const [],
        true,
      ),
  ],
  for (final prefix in const ['', '! U1 ']) ...[
    _cpclMagneticReader('${prefix}MCR'),
    KoiNativeCommandCatalog._line(
      KoiCommandProtocol.cpcl,
      '${prefix}MCR-CAN',
      '取消磁条读取',
      const [],
      true,
    ),
    KoiNativeCommandCatalog._line(
      KoiCommandProtocol.cpcl,
      '${prefix}MCR-QUERY',
      '读取磁条结果',
      const [],
      true,
      _fixedReply(KoiNativeReplyFormat.cpclMagneticReader),
    ),
    KoiNativeCommandCatalog._line(
      KoiCommandProtocol.cpcl,
      '${prefix}VCHECKSUM',
      '验证打印机固件校验和',
      const [],
      true,
      _fixedReply(KoiNativeReplyFormat.cpclFirmwareVerification),
    ),
  ],
];
