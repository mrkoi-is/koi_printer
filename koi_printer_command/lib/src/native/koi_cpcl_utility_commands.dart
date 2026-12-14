part of 'koi_native_commands.dart';

const _cpclOnOff = KoiNativeArgument._choice('开关', ['OFF', 'ON'], 'OFF');
const _cpclLineX = KoiNativeArgument._integer('X', -32767, 32767, '0');
const _cpclLineY = KoiNativeArgument._integer('Y', -32767, 32767, '0');
const _cpclLabelX = KoiNativeArgument._integer('X（-1 取消省略）', -1, 65535, '0');
const _cpclLabelY = KoiNativeArgument._integer('Y（-1 取消省略）', -1, 65535, '0');
const _cpclFile = KoiNativeArgument._text(
  '文件名',
  'E:LABEL.FMT',
  _ArgumentWire.text,
  46,
);
const _cpclUtilityTime = KoiNativeArgument._integer(
  '时间（每单位 0.125 秒）',
  0,
  65535,
  '8',
);

final _cpclFilename = RegExp(
  r'^(?:[ERZ]:)?[A-Z0-9_+\-]{1,38}(?:\.[A-Z0-9_+\-]{1,5})?$',
  caseSensitive: false,
);
final _cpclFilePattern = RegExp(
  r'^(?:[ER]:)?[A-Z0-9_?*\[\]!+\-]{1,38}(?:\.[A-Z0-9_?*\-]{1,5})?$',
  caseSensitive: false,
);
final _cpclDateSyntax = RegExp(r'^([0-9]{2})-([0-9]{2})-([0-9]{4})$');
final _cpclTimeSyntax = RegExp(r'^([0-9]{2}):([0-9]{2}):([0-9]{2})$');
final _cpclFontName = RegExp(
  r'^(?:[0-9]{1,3}|[A-Za-z0-9_+\-]{1,38}(?:\.[A-Za-z0-9]{1,5})?)$',
);
const _cpclProtectedExtensions = {
  'CPF',
  'CSF',
  'FNT',
  'BAZ',
  'NRD',
  'PAC',
  'TTF',
  'TTE',
  'BAE',
  'PRF',
  'WKF',
};

/// Decodes utility replies for CPCL file operations.
abstract interface class KoiCpclFileReply {
  static final List<int> _fileNotFound = ascii.encode('File Not Found\r\n');

  /// Whether FILE reported that the requested source does not exist.
  static bool isFileNotFound(List<int> reply) =>
      reply.length == _fileNotFound.length &&
      _fileNotFound.indexed.every((entry) => reply[entry.$1] == entry.$2);

  /// The four hexadecimal digits and NUL returned by FILE CRC16.
  static int? tryDecodeCrc16(List<int> reply) {
    if (reply.length != 5 ||
        reply.last != 0 ||
        reply.take(4).any((byte) => byte < 0 || byte > 127)) {
      return null;
    }
    final text = String.fromCharCodes(reply, 0, 4);
    return KoiNativeArgument._hexDigits.hasMatch(text)
        ? int.parse(text, radix: 16)
        : null;
  }
}

KoiNativeArgument _cpclChoice(String label, List<String> choices) =>
    KoiNativeArgument._choice(label, choices, choices.first);

KoiNativeArgument _cpclNumber(String label, int min, int max, int example) =>
    KoiNativeArgument._integer(label, min, max, example.toString());

KoiNativeReply _cpclKeyReply(List<String> _) => KoiNativeReplyFormat.singleByte;

KoiNativeCommand _cpclForm(
  String id,
  String label, {
  String? wire,
  bool singleUtility = false,
  bool device = true,
  _ReplyBuilder? reply,
  bool changesLineMode = false,
  List<KoiNativeArgument> arguments = const [],
  String suffix = '\r\n',
  void Function(List<String>)? validate,
}) {
  final mnemonic = wire ?? id;
  final prefix = singleUtility ? '! U1 $mnemonic' : mnemonic;
  return KoiNativeCommand._(
    KoiCommandProtocol.cpcl,
    id,
    label,
    arguments,
    ascii.encode(arguments.isEmpty ? prefix : '$prefix '),
    separator: ' ',
    suffix: suffix,
    deviceOperation: device,
    reply: reply,
    cpclChangesLineMode: changesLineMode,
    validateValues: validate,
  );
}

// These commands are also valid in a one-command utilities session. Use the
// same operands and validation as their in-session forms.
Iterable<KoiNativeCommand> _cpclSingleUtilityForms(
  Iterable<KoiNativeCommand> commands,
) sync* {
  const commandsWithUtilityForm = {
    'BEEP',
    'CENTER',
    'CONTRAST',
    'JOURNAL',
    'LABEL',
    'MULTI',
    'NO-PACE',
    'ON-FEED',
    'ON-OUT-OF-PAPER',
    'OOP',
    'PACE',
    'PAPER-JAM',
    'PJ',
    'ON-INDEX-MARK-ERROR',
    'PERSIST',
    'POSTFEED',
    'PREFEED',
    'PRESENT-AT',
    'PA',
    'SETFF',
    'SETSP',
    'SET-TOF',
    'SPEED',
    'TONE',
    'TURN',
  };
  for (final command in commands) {
    if (!commandsWithUtilityForm.contains(command.id.split(' ').first)) {
      continue;
    }
    yield KoiNativeCommand._(
      KoiCommandProtocol.cpcl,
      '! U1 ${command.id}',
      '${command.label}（单指令工具会话）',
      command.arguments,
      const [],
      deviceOperation: true,
      reply: command._reply,
      cpclOpensSession: true,
      validateValues: command._validateValues,
      encodeCpclValues: (values, syntax) =>
          (BytesBuilder(copy: false)
                ..add(const [0x21, 0x20, 0x55, 0x31, 0x20])
                ..add(
                  command._encodeNormalized(
                    values,
                    const KoiZplSyntax.standard(),
                    cpclSyntax: syntax,
                  ),
                ))
              .takeBytes(),
    );
  }
}

void _validateCpclFilename(
  String filename, {
  bool mutable = false,
  bool glob = false,
}) {
  final pattern = glob ? _cpclFilePattern : _cpclFilename;
  if (!pattern.hasMatch(filename) ||
      (mutable && filename.toUpperCase().startsWith('Z:'))) {
    throw const FormatException('文件名或存储设备无效');
  }
}

DateTime? _parseCpclDate(String value) {
  final match = _cpclDateSyntax.firstMatch(value);
  if (match == null) return null;
  final month = int.parse(match[1]!);
  final day = int.parse(match[2]!);
  final year = int.parse(match[3]!);
  final date = DateTime.utc(year, month, day);
  return year > 0 && date.month == month && date.day == day ? date : null;
}

void _validateCpclDate(List<String> values) {
  final date = _parseCpclDate(values.single);
  if (date != null && date.year >= 1990 && date.year <= 2089) return;
  throw const FormatException('日期须为有效的 MM-DD-YYYY 且年份在 1990–2089 内');
}

({int hour, int minute, int second})? _parseCpclTime(String value) {
  final match = _cpclTimeSyntax.firstMatch(value);
  if (match == null) return null;
  final hour = int.parse(match[1]!);
  final minute = int.parse(match[2]!);
  final second = int.parse(match[3]!);
  return hour < 24 && minute < 60 && second < 60
      ? (hour: hour, minute: minute, second: second)
      : null;
}

void _validateCpclTime(List<String> values) {
  if (_parseCpclTime(values.single) != null) return;
  throw const FormatException('时间须为 24 小时制的 HH:MM:SS');
}

void _validateCpclSetLp(List<String> values, {required bool trueType}) {
  final font = values.first;
  if (!_cpclFontName.hasMatch(font) ||
      trueType != font.toUpperCase().endsWith('.TTF')) {
    throw const FormatException('字体须与位图或 TrueType 形式一致');
  }
}

bool _isCpclProtectedFile(String name) =>
    name.contains('.') &&
    _cpclProtectedExtensions.contains(name.split('.').last.toUpperCase());

void _validateCpclRename(List<String> values) {
  final source = values.first;
  final destination = values.last;
  for (final filename in [source, destination]) {
    _validateCpclFilename(filename, mutable: true);
    if (filename.toUpperCase().startsWith('R:')) {
      throw const FormatException('只能重命名 E 盘上的文件');
    }
  }
  if (_isCpclProtectedFile(source)) {
    throw const FormatException('该类型的文件不能重命名');
  }
}

final _cpclUtilityCommands = <KoiNativeCommand>[
  const KoiNativeCommand._(
    KoiCommandProtocol.cpcl,
    '! U1',
    '开启单指令工具会话',
    [],
    [0x21, 0x20, 0x55, 0x31, 0x20],
    deviceOperation: true,
    cpclOpensSession: true,
  ),
  for (final verb in const ['GETVAR', 'getvar', 'SETVAR', 'setvar', 'DO', 'do'])
    for (final standalone in const [true, false])
      _cpclSgdForm(verb, standalone: standalone),
  for (final (id, byte, label) in const [
    ('<BEL>', 0x07, '播放打印机提示音'),
    ('<BS>', 0x08, '将行打印光标退后一字'),
    ('<LF>', 0x0a, '行打印换行并保留横向位置'),
    ('<FF>', 0x0c, '立即走纸到下一个标记'),
    ('<CR>', 0x0d, '行打印换行并回到行首'),
  ])
    KoiNativeCommand._(KoiCommandProtocol.cpcl, id, label, const [], [
      byte,
    ], deviceOperation: byte == 0x07 || byte == 0x0c),
  KoiNativeCommand._(
    KoiCommandProtocol.cpcl,
    '<ESC>g',
    '打印位图的一行',
    const [KoiNativeArgument._hex('一行位图数据', 'ff 81', (min: 0, max: 104))],
    const [0x1b, 0x67],
    encodeValues: (values) {
      final row = _decodeHex(values.single);
      return Uint8List.fromList([0x1b, 0x67, 0, row.length, ...row]);
    },
  ),
  const KoiNativeCommand._(
    KoiCommandProtocol.cpcl,
    '<ESC>}R1',
    '读取 CPCL 会话起始字节',
    [],
    [0x1b, 0x7d, 0x52, 0x31],
    deviceOperation: true,
    reply: _cpclKeyReply,
  ),
  const KoiNativeCommand._(
    KoiCommandProtocol.cpcl,
    '<ESC>}W1',
    '设置 CPCL 会话起始字节',
    [KoiNativeArgument._integer('会话起始字节', 0, 255, '33', _ArgumentWire.byte)],
    [0x1b, 0x7d, 0x57, 0x31],
    deviceOperation: true,
    cpclChangesKey: true,
  ),
  const KoiNativeCommand._(
    KoiCommandProtocol.cpcl,
    'LINE PRINT TEXT',
    '添加行打印文字',
    [
      KoiNativeArgument._text('内容', 'SAMPLE', _ArgumentWire.text),
    ],
    [],
    suffix: '\r\n',
    cpclFixedLineEnd: true,
  ),
  _cpclForm(
    'LMARGIN',
    '设置行打印左边距',
    singleUtility: true,
    arguments: [const KoiNativeArgument._decimal('左边距', 0, 999, '0', 4)],
  ),
  _cpclForm(
    'LP-LF-EQUALS-CRLF',
    '将行打印 LF 解释为 CR 和 LF',
    singleUtility: true,
    arguments: [_cpclOnOff],
  ),
  _cpclForm(
    'LP-ORIENT',
    '设置行打印文字旋转',
    singleUtility: true,
    arguments: [
      _cpclChoice('旋转角度', ['0', '270']),
    ],
  ),
  _cpclForm(
    'SETLF',
    '设置行打印换行高度',
    singleUtility: true,
    arguments: [const KoiNativeArgument._decimal('换行高度', 0, 32767, '24', 4)],
  ),
  _cpclForm(
    'SETLP',
    '设置行打印位图字体',
    singleUtility: true,
    arguments: [
      const KoiNativeArgument._text('字体编号或文件名', '7', _ArgumentWire.text, 44),
      _cpclNumber('字号', 0, 65535, 0),
      const KoiNativeArgument._decimal('行高', 0, 65535, '24', 4),
    ],
    validate: (values) => _validateCpclSetLp(values, trueType: false),
  ),
  _cpclForm(
    'SETLP <truetype>',
    '设置行打印 TrueType 字体',
    wire: 'SETLP',
    singleUtility: true,
    arguments: const [
      KoiNativeArgument._text(
        'TrueType 字体文件名',
        'VERAMONO.TTF',
        _ArgumentWire.text,
        44,
      ),
      KoiNativeArgument._decimal('横向字号', 10, 1450, '24', 4),
      KoiNativeArgument._decimal('纵向字号', 10, 1450, '24', 4),
      KoiNativeArgument._decimal('行高', 0, 65535, '24', 4),
    ],
    validate: (values) => _validateCpclSetLp(values, trueType: true),
  ),
  _cpclForm(
    'SETLP-BUFFER',
    '设置行打印缓冲高度',
    singleUtility: true,
    arguments: [const KoiNativeArgument._decimal('高度', 0, 2400, '2400', 4)],
  ),
  _cpclForm(
    'SETLP-TIMEOUT',
    '设置行打印收字等待时间',
    singleUtility: true,
    arguments: [_cpclNumber('等待（每单位 0.125 秒）', 0, 99999, 4)],
  ),
  for (final id in const ['X', 'Y', 'XY']) ...[
    _cpclForm(
      id,
      '指定标签坐标，后续指令可省略对应坐标',
      device: false,
      arguments: [
        if (id.contains('X')) _cpclLabelX,
        if (id.contains('Y')) _cpclLabelY,
      ],
    ),
    _cpclForm(
      '$id (Line Print)',
      '设置行打印光标绝对位置',
      wire: id,
      singleUtility: true,
      arguments: [
        if (id.contains('X')) _cpclLineX,
        if (id.contains('Y')) _cpclLineY,
      ],
    ),
    _cpclForm(
      'R$id',
      '移动行打印光标相对位置',
      singleUtility: true,
      arguments: [
        if (id.contains('X')) _cpclLineX,
        if (id.contains('Y')) _cpclLineY,
      ],
    ),
  ],
  for (final (id, label, threshold) in const [
    ('GAP-SENSE', '选择透射式间隙传感器', 50),
    ('BAR-SENSE', '选择反射式黑标传感器', 70),
  ]) ...[
    _cpclForm(id, label),
    _cpclForm(
      '$id <threshold>',
      label,
      wire: id,
      arguments: [_cpclNumber('检测阈值', 0, 255, threshold)],
    ),
    _cpclForm('! U1 $id', '$label（工具会话）', wire: id, singleUtility: true),
    _cpclForm(
      '! U1 $id <threshold>',
      '$label（工具会话）',
      wire: id,
      singleUtility: true,
      arguments: [_cpclNumber('检测阈值', 0, 255, threshold)],
    ),
  ],
  _cpclForm(
    'FEED',
    '立即向前或向后走纸',
    singleUtility: true,
    arguments: const [
      KoiNativeArgument._decimal('走纸量', -4000, 4000, '24', 4),
    ],
  ),
  _cpclForm(
    'FORM (Utilities Command)',
    '立即走纸到下一个标记',
    wire: 'FORM',
    singleUtility: true,
  ),
  for (final (id, label, utility) in const [
    ('REVERSE', '下张标签前反向走纸', false),
    ('REVERSE (Utilities Command)', '立即反向走纸', true),
  ])
    _cpclForm(
      id,
      label,
      wire: 'REVERSE',
      singleUtility: utility,
      arguments: const [
        KoiNativeArgument._decimal('反向走纸量', 0, 4000, '24', 4),
      ],
    ),
  _cpclForm(
    'SETFF',
    '设置找标记与越过间隙的走纸量',
    arguments: const [
      KoiNativeArgument._decimal('找标记最大走纸量', 0, 20000, '2030', 4),
      KoiNativeArgument._decimal('越过标记后多送的距离（换算后 5–50 点）', 0, 50, '24', 4),
    ],
    validate: (values) {
      // CPCL pp. 232–233. Zero cannot reach five dots in any unit. Small
      // positive distances can, e.g. 4 mm. Direct SGD writes allow zero.
      if (double.parse(values.last) == 0) {
        throw const FormatException('SETFF 越过标记后多送的距离须为 5–50 点');
      }
    },
  ),
  _cpclForm(
    'POSTFEED',
    '设置打印后的走纸量',
    device: false,
    arguments: const [
      KoiNativeArgument._decimal('走纸量', -4000, 4000, '24', 4),
    ],
  ),
  _cpclForm(
    'SET-TOF',
    '设置标记后的起始位置偏移',
    arguments: const [
      KoiNativeArgument._decimal('页首偏移量', -400, 400, '0', 4),
    ],
  ),
  _cpclForm(
    'TURN',
    '更改出纸方向',
    arguments: [
      _cpclChoice('旋转角度', ['0', '180']),
    ],
  ),
  _cpclForm('MULTI', '设置每行复制的标签数', arguments: [_cpclNumber('每行份数', 1, 3, 1)]),
  _cpclForm('PERSIST', '设置跨标签会话保留画布', arguments: [_cpclOnOff]),
  for (final (id, label) in const [
    ('MOVE', '设置持续生效的标签偏移'),
    ('TEMP-MOVE', '设置只对下一张标签生效的偏移'),
  ])
    _cpclForm(
      id,
      label,
      arguments: const [
        KoiNativeArgument._decimal('向右偏移', -65535, 65535, '0', 4),
        KoiNativeArgument._decimal('向上偏移', -65535, 65535, '0', 4),
      ],
    ),
  for (final singleUtility in const [false, true])
    _cpclForm(
      singleUtility ? '! U1 LT' : 'LT',
      '设置 CPCL 指令的行结束符',
      wire: 'LT',
      singleUtility: singleUtility,
      changesLineMode: true,
      arguments: [
        _cpclChoice('行结束符', [
          for (final mode in KoiCpclLineMode.values) mode.commandValue,
        ]),
      ],
    ),
  _cpclForm(
    'CAPTURE',
    '设置接收数据的诊断记录模式',
    singleUtility: true,
    arguments: [
      _cpclChoice('记录模式', ['OFF', 'RUN', 'PRINT']),
    ],
  ),
  for (final (id, label, reply) in const [
    ('CHECKSUM', '查询应用校验和', KoiNativeReplyFormat.cpclChecksum),
    ('CHAR-COUNT', '查询接收字符数并清零', KoiNativeReplyFormat.cpclCharacterCount),
    ('CC', '查询接收字符数并清零', KoiNativeReplyFormat.cpclCharacterCount),
    ('GET-DATE', '读取实时时钟日期', KoiNativeReplyFormat.cpclDate),
    ('GET-TIME', '读取实时时钟时间', KoiNativeReplyFormat.cpclTime),
    ('DIR', '读取存储设备目录', KoiNativeReplyFormat.responseWindow),
  ])
    _cpclForm(id, label, singleUtility: true, reply: _fixedReply(reply)),
  _cpclForm(
    'DISPLAY',
    '查询调试显示屏内容',
    wire: 'DISPLAY LCD-DBG INFO',
    singleUtility: true,
    reply: _fixedReply(KoiNativeReplyFormat.responseWindow),
  ),
  for (final mnemonic in const ['DISPLAY TEXT', 'DISPLAY T'])
    _cpclForm(
      mnemonic,
      '在设备屏幕显示一行文字',
      singleUtility: true,
      arguments: const [
        KoiNativeArgument._text(
          '屏幕文字',
          'This is a line of text.',
          _ArgumentWire.text,
          null,
        ),
      ],
    ),
  _cpclForm('DUMP', '打印捕获数据（单指令工具会话）', singleUtility: true),
  _cpclForm('DUMP <session>', '在当前会话打印捕获数据', wire: 'DUMP'),
  for (final withStart in const [true, false])
    _cpclForm(
      withStart ? 'DUMP-IMAGE' : 'DUMP-IMAGE <first row>',
      '读取当前标签缓冲区图像',
      wire: 'DUMP-IMAGE',
      reply: _fixedReply(KoiNativeReplyFormat.responseWindow),
      arguments: [
        _cpclChoice('输出方式', ['BITS', 'BYTES']),
        _cpclNumber('要读取的行数', 0, 65535, 24),
        if (withStart) _cpclNumber('起始行', 0, 65535, 0),
      ],
    ),
  _cpclForm('RE-RUN', '重复执行当前存储格式'),
  _cpclForm(
    'TIMEOUT',
    '设置自动关机等待时间',
    singleUtility: true,
    arguments: [_cpclUtilityTime],
  ),
  _cpclForm(
    'SET-DATE',
    '设置设备日期',
    singleUtility: true,
    arguments: const [
      KoiNativeArgument._text(
        '日期（MM-DD-YYYY）',
        '12-09-2026',
        _ArgumentWire.text,
        10,
      ),
    ],
    validate: _validateCpclDate,
  ),
  _cpclForm(
    'SET-TIME',
    '设置设备时间',
    singleUtility: true,
    arguments: const [
      KoiNativeArgument._text(
        '时间（HH:MM:SS）',
        '09:00:00',
        _ArgumentWire.text,
        8,
      ),
    ],
    validate: _validateCpclTime,
  ),
  _cpclForm(
    'SET-VERSION',
    '设置兼容用版本查询值',
    singleUtility: true,
    arguments: const [
      KoiNativeArgument._text('版本字符串', '6816', _ArgumentWire.text, 20),
    ],
  ),
  _cpclForm(
    'ON-FEED',
    '设置走纸键行为',
    arguments: [
      _cpclChoice('动作', ['FEED', 'REPRINT', 'IGNORE']),
    ],
  ),
  for (final id in const ['ON-OUT-OF-PAPER', 'OOP']) ...[
    _cpclForm(
      id,
      '设置缺纸时的待打印任务和重试行为',
      arguments: [
        _cpclChoice('缺纸模式', ['PURGE', 'WAIT']),
        _cpclNumber('尝试次数', 0, 65535, 1),
      ],
    ),
    _cpclForm('$id PURGE-LP', '设置缺纸时清除行打印数据', arguments: [_cpclOnOff]),
    _cpclForm(
      '$id RUN',
      '设置缺纸时执行的设备文件',
      arguments: [
        _cpclFile,
        _cpclNumber('保留参数', 0, 65535, 0),
      ],
      validate: (values) {
        final file = values.first;
        _validateCpclFilename(file, mutable: true);
        if (file.toUpperCase().startsWith('R:')) {
          throw const FormatException('缺纸处理文件须存储在 E 盘');
        }
      },
    ),
  ],
  for (final id in const ['PAPER-JAM', 'PJ', 'ON-INDEX-MARK-ERROR'])
    for (final (suffix, sensor, alert) in const [
      ('', false, false),
      (' <sensor>', true, false),
      (' <alert>', false, true),
      (' <sensor alert>', true, true),
    ])
      _cpclForm(
        '$id$suffix',
        '设置卡纸检测',
        wire: id,
        arguments: [
          if (sensor) ...[
            _cpclChoice('检测模式', ['BAR', 'GAP']),
            _cpclNumber('保留参数', 0, 65535, 0),
          ] else
            _cpclChoice('检测模式', ['NONE', 'PRESENTATION', 'INDEX']),
          if (alert) ...[
            _cpclChoice('通知', ['ALERT']),
            const KoiNativeArgument._text(
              '卡纸消息',
              'PAPER JAM',
              _ArgumentWire.cpclSgdValue,
              100,
            ),
          ],
        ],
      ),
  for (final id in const ['ON-LOW-BATTERY', 'OLB']) ...[
    _cpclForm('$id NONE', '关闭低电量提示'),
    _cpclForm(
      '$id ALERT',
      '设置低电量时显示的消息',
      arguments: const [
        KoiNativeArgument._text('消息', 'LOW BATTERY', _ArgumentWire.quoted, 100),
      ],
    ),
    _cpclForm('$id ALARM', '设置低电量时响铃的长度', arguments: [_cpclUtilityTime]),
    _cpclForm(
      '$id <alert alarm>',
      '同时设置低电量消息和铃声',
      wire: '$id ALERT',
      arguments: [
        const KoiNativeArgument._text(
          '消息',
          'LOW BATTERY',
          _ArgumentWire.quoted,
          100,
        ),
        _cpclChoice('铃声', ['ALARM']),
        _cpclUtilityTime,
      ],
    ),
  ],
  _cpclForm(
    'DELAYED-ACTIONS',
    '延迟执行打印机中的文件',
    singleUtility: true,
    arguments: [_cpclFile, _cpclUtilityTime],
    validate: (values) => _validateCpclFilename(values.first),
  ),
  for (final id in const ['! DEFINE-FORMAT', '! DF', '! USE-FORMAT', '! UF'])
    _cpclForm(
      id,
      '开始定义或调用存储格式',
      arguments: [_cpclFile],
      validate: (values) => _validateCpclFilename(
        values.single,
        mutable: id == '! DF' || id == '! DEFINE-FORMAT',
      ),
    ),
  for (final id in const ['! USE-FORMAT', '! UF'])
    KoiNativeCommand._(
      KoiCommandProtocol.cpcl,
      '$id <fields>',
      '调用存储格式并传入字段替换值',
      const [
        _cpclFile,
        KoiNativeArgument._lines(
          '替换值（每行一项，可留空行）',
          'Hello World!',
          null,
        ),
      ],
      const [],
      deviceOperation: true,
      cpclOpensSession: true,
      validateValues: (values) => _validateCpclFilename(values.first),
      encodeCpclValues: (values, syntax) => ascii.encode(
        [
          '$id ${values.first}',
          ...values.last.split('\n'),
          '',
        ].join(syntax._lineEnding),
      ),
    ),
  _cpclForm('END (File Session Command)', '结束文件会话', wire: 'END'),
  _cpclForm(
    'PRINT (File Session Command)',
    '将 PRINT 写入存储格式并结束会话',
    wire: 'PRINT',
  ),
  for (final id in const ['DELETE', 'DEL'])
    _cpclForm(
      id,
      '删除存储文件',
      singleUtility: true,
      arguments: [_cpclFile],
      validate: (values) =>
          _validateCpclFilename(values.single, mutable: true, glob: true),
    ),
  _cpclForm(
    'TYPE',
    '读取存储文件内容',
    singleUtility: true,
    reply: _fixedReply(KoiNativeReplyFormat.responseWindow),
    arguments: [_cpclFile],
    validate: (values) {
      final filename = values.single;
      _validateCpclFilename(filename);
      if (_isCpclProtectedFile(filename)) {
        throw const FormatException('TYPE 无法读取该文件类型');
      }
    },
  ),
  _cpclForm(
    'FILE <crc16>',
    '查询文件 CRC16',
    wire: 'FILE',
    singleUtility: true,
    reply: _fixedReply(KoiNativeReplyFormat.cpclFileCrc16),
    arguments: [_cpclFile],
    suffix: ' CRC16\r\n',
    validate: (values) => _validateCpclFilename(values.single),
  ),
  for (final crc in const [false, true])
    _cpclForm(
      crc ? 'FILE <crc16 rename>' : 'FILE <rename>',
      '重命名存储文件',
      wire: 'FILE',
      singleUtility: true,
      reply: crc ? _fixedReply(KoiNativeReplyFormat.cpclFileCrc16) : null,
      arguments: [
        _cpclFile,
        if (crc) _cpclChoice('校验', ['CRC16']),
        _cpclChoice('操作', ['RENAME']),
        const KoiNativeArgument._text(
          '新文件名',
          'NEW.FMT',
          _ArgumentWire.text,
          46,
        ),
      ],
      validate: _validateCpclRename,
    ),
  _cpclForm(
    'FILE <rename crc16>',
    '计算文件校验并重命名存储文件',
    wire: 'FILE',
    singleUtility: true,
    reply: _fixedReply(KoiNativeReplyFormat.cpclFileCrc16),
    arguments: [
      _cpclFile,
      _cpclChoice('操作', ['RENAME']),
      const KoiNativeArgument._text('新文件名', 'NEW.FMT', _ArgumentWire.text, 46),
    ],
    suffix: ' CRC16\r\n',
    validate: _validateCpclRename,
  ),
];

KoiNativeCommand _cpclSgdForm(String verb, {required bool standalone}) {
  final readsSetting = verb.toLowerCase() == 'getvar';
  return KoiNativeCommand._(
    KoiCommandProtocol.cpcl,
    standalone ? verb : '$verb <session>',
    readsSetting ? '读取设备变量或分支' : '设置设备变量或执行操作',
    [
      KoiNativeArgument._text(
        '变量或分支名称',
        readsSetting ? 'comm.baud' : 'device.location',
        _ArgumentWire.variable,
      ),
      if (!readsSetting)
        const KoiNativeArgument._text(
          '变量值',
          'Desk 1',
          _ArgumentWire.cpclSgdValue,
          8191,
        ),
    ],
    ascii.encode(standalone ? '! U1 $verb ' : '$verb '),
    separator: ' ',
    suffix: '\r\n',
    deviceOperation: true,
    reply: readsSetting ? _sgdVariableReply : null,
    cpclFixedLineEnd: true,
  );
}
