part of 'koi_native_commands.dart';

const _tsplBit = KoiNativeArgument._choice('信号电平', ['0', '1'], '0');
const _tsplGpioSignals = ['HIGH', 'LOW', 'POS', 'NEG'];
const _tsplGpoConditions = [
  'FAULT',
  'FAULT RIBBON',
  'FAULT PAPER',
  'FAULT CARRIAGE',
  'FAULT MEMORY',
  'FAULT CUTTER',
  'FAULT OVERHEAT',
  'PAUSE',
  'TAKELABEL',
  'IDLE',
  'PRINT',
  'FORWARD',
  'BACKWARD',
  'LOWLABEL',
  'LOWRIBBON',
];
const _tsplGpiActions = [
  'PAUSE',
  'PAUSE ON',
  'PAUSE OFF',
  'PRINT',
  'PRINT n',
  'CUT',
  'FEED',
  'BACKFEED',
  'FORMFEED',
  'INPUT',
  'REBOOT',
];
const _tsplGpiNumberActions = {'PRINT n', 'FEED', 'BACKFEED'};
const _tsplUhfReadBanks = ['EPC', 'TID', 'USR', 'ACS', 'KIL', 'PC'];
const _tsplUhfWriteBanks = ['EPC', 'USR', 'ACS', 'KIL', 'PC'];
const _tsplHfReadBanks = ['USR', 'UID', 'AFI', 'DSFID', 'EAS'];
const _tsplHfWriteBanks = ['USR', 'AFI', 'DSFID', 'EAS'];
final _tsplRfidPassword = RegExp(r'^[0-9A-Fa-f]{1,8}$');
final _tsplBasicStringVariable = RegExp(r'^[a-zA-Z][a-zA-Z0-9_]*\$$');

/// Availability reported by NFC FEATURE.
enum KoiTsplNfcFeature {
  /// The firmware does not support NFC.
  unsupported('not available'),

  /// The firmware supports NFC and the reader is absent.
  notInstalled('not present'),

  /// The NFC reader is installed.
  installed('present');

  const KoiTsplNfcFeature(this._text);
  final String _text;

  /// Reads one complete availability response.
  static KoiTsplNfcFeature? tryDecode(List<int> reply) =>
      _decodeTsplNfcResponse(reply, values, (status) => status._text);
}

/// Reader state or last operation result reported by NFC STATUS.
enum KoiTsplNfcStatus {
  /// The reader has no active operation.
  idle('idle'),

  /// The read or write is pending.
  inProgress('in progress'),

  /// The operation exceeded the configured timeout.
  timedOut('timed out'),

  /// The operation completed successfully.
  successful('successful');

  const KoiTsplNfcStatus(this._text);
  final String _text;

  /// Reads one complete status response.
  static KoiTsplNfcStatus? tryDecode(List<int> reply) =>
      _decodeTsplNfcResponse(reply, values, (status) => status._text);
}

T? _decodeTsplNfcResponse<T>(
  List<int> reply,
  Iterable<T> states,
  String Function(T) wireValue,
) {
  if (reply.any((byte) => byte < 0 || byte > 0x7f)) return null;
  final text = ascii
      .decode(reply)
      .replaceFirst(RegExp(r'\r?\n$'), '')
      .toLowerCase();
  return states.where((state) => wireValue(state) == text).firstOrNull;
}

final _tsplPeripheralCommands = <KoiNativeCommand>[
  _tsplSetup(
    'LABELRATIO',
    '查询标签打印覆盖程度',
    reply: _fixedReply(KoiNativeReplyFormat.responseWindow),
  ),
  _tsplSetup(
    'RFID ON/OFF',
    '启用或禁用 RFID 编码器',
    wire: 'RFID',
    arguments: [_tsplOnOff],
  ),
  _tsplSetup(
    'RFID ERROR',
    '设置标签编程错误处理',
    arguments: [
      _tsplSelect('操作', const ['OFF', 'STOP', 'OVERSTRIKE']),
    ],
  ),
  _tsplSetup(
    'RFID RETRY',
    '设置 RFID 标签重试次数',
    arguments: [
      _tsplInteger('次数', 1, 10, 2),
    ],
  ),
  _tsplSetup(
    'RFID RETRYERROR ON/OFF',
    '设置重试失败时是否报告错误',
    wire: 'RFID RETRYERROR',
    arguments: [_tsplOnOff],
  ),
  _tsplMeasure(
    'RFID POSITION',
    'RFID POSITION',
    '设置标签起点到 RFID 天线的位置偏移',
    const [KoiNativeArgument._decimal('偏移量', -65535, 65535, '60', 4)],
    device: true,
  ),
  _tsplSetup(
    'RFID POWER',
    '设置 RFID 读写功率',
    arguments: [
      _tsplInteger('读取功率', 1, 30, 12),
      _tsplInteger('写入功率', 1, 30, 16),
    ],
  ),
  _tsplSetup('RFID COUNTRESET', '清除 RFID 标签统计'),
  _tsplSetup('RFIDDETECT', '校准当前 RFID 标签的编码位置'),
  for (final highFrequency in const [false, true]) ...[
    _tsplRfidAccess(read: true, highFrequency: highFrequency),
    _tsplRfidAccess(read: false, highFrequency: highFrequency),
    _tsplRfidAccess(read: false, highFrequency: highFrequency, variable: true),
  ],
  _tsplRfidLock(),
  _tsplRfidLock(block: true),
  _tsplSetup(
    'RFID RFLOCK PERMACHIP',
    '永久锁定 RFID 芯片',
    wire: 'RFID RFLOCK,PERMACHIP',
  ),
  _tsplSetup(
    'NFC FEATURE',
    '查询 NFC 读取器是否安装',
    reply: _fixedReply(KoiNativeReplyFormat.tsplNfcFeature),
  ),
  _tsplSetup(
    'NFC STATUS',
    '查询 NFC 读取器或上次操作状态',
    reply: _fixedReply(KoiNativeReplyFormat.tsplNfcStatus),
  ),
  _tsplSetup(
    'NFC TIMEOUT',
    '设置 NFC 读写超时',
    arguments: [
      _tsplInteger('秒（0 为禁用）', 0, 3600, 10),
    ],
  ),
  _tsplSetup(
    'NFC READ',
    '读取上次 NFC 读取事件的内容',
    reply: _fixedReply(KoiNativeReplyFormat.responseWindow),
  ),
  _tsplSetup(
    'NFC WRITE',
    '设置要写入 NFC 的内容',
    arguments: [
      _tsplQuoted('内容', 'SAMPLE', 2048),
    ],
  ),
  _tsplSetup(
    'NFC MODE',
    '启用或停止 NFC 读取或写入',
    arguments: [
      _tsplSelect('模式', const ['OFF', 'READ', 'WRITE']),
    ],
  ),
  _tsplSetup(
    'SET GPO',
    '设置 GPIO 输出信号和触发条件',
    arguments: [
      _tsplInteger('输出端口', 1, 7, 1),
      _tsplSelect('信号类型', _tsplGpioSignals),
      _tsplInteger('触发延时（毫秒）', 0, 32000, 100),
      _tsplInteger('触发脉宽（毫秒）', 0, 32000, 0),
      _tsplInteger('复位延时（毫秒）', 0, 32000, 100),
      _tsplInteger('复位脉宽（毫秒）', 0, 32000, 0),
      _tsplSelect('触发条件', _tsplGpoConditions, 'FAULT PAPER'),
    ],
    encode: (values) => _tsplPeripheralLine(
      'SET GPO${values.first} ${values.skip(1).join(',')}',
    ),
  ),
  _tsplSetup(
    'SET GPI',
    '设置 GPIO 输入信号和打印机动作',
    arguments: [
      _tsplInteger('输入端口', 1, 4, 1),
      _tsplSelect('信号类型', _tsplGpioSignals),
      _tsplInteger('脉宽过滤（毫秒）', 0, 32000, 0),
      _tsplSelect('动作', _tsplGpiActions),
      _tsplInteger('标签份数或走纸点数', 0, 32000, 1),
      _tsplQuoted('INPUT 动作的文本', ''),
      _tsplSelect('INPUT 文本末尾添加回车换行', const ['OFF', 'ON']),
    ],
    encode: _encodeTsplGpi,
  ),
  _tsplSetup(
    'GPM',
    '设置通用输出端口电平',
    arguments: [_tsplInteger('输出端口', 1, 7, 1), _tsplBit],
    encode: (values) => _tsplPeripheralLine('GPO${values[0]} = ${values[1]}'),
  ),
  for (var index = 1; index <= 3; index++)
    _tsplSetup(
      'LED$index',
      '设置面板指示灯电平',
      arguments: [_tsplBit],
      encode: (values) => _tsplPeripheralLine('LED$index = ${values.single}'),
    ),
];

Uint8List _tsplPeripheralLine(String value) =>
    Uint8List.fromList(ascii.encode('$value\r\n'));

Uint8List _encodeTsplGpi(List<String> values) {
  final port = values[0];
  final signal = values[1];
  final width = values[2];
  final action = values[3];
  final movement = values[4];
  final payload = values[5];
  final newline = values[6];
  String operand;
  if (_tsplGpiNumberActions.contains(action)) {
    if (movement == '0') throw const FormatException('份数或走纸点数须大于零');
    operand = '${action == 'PRINT n' ? 'PRINT' : action} $movement';
  } else if (action == 'INPUT') {
    if (payload.isEmpty) throw const FormatException('请输入 GPIO 触发文本');
    final suffix = newline == 'ON' ? r'+CHR$(13)+CHR$(10)' : '';
    operand = 'INPUT "${payload.replaceAll('"', r'\["]')}"$suffix';
  } else {
    operand = action;
  }
  return _tsplPeripheralLine('SET GPI$port $signal,$width,$operand');
}

KoiNativeCommand _tsplRfidAccess({
  required bool read,
  required bool highFrequency,
  bool variable = false,
}) {
  final verb = read ? 'READ' : 'WRITE';
  final mode = highFrequency ? 'HF' : 'UHF';
  return _tsplSetup(
    'RFID $verb <$mode${variable ? ' variable' : ''}>',
    '${read ? '读取' : '写入'} $mode RFID 标签',
    reply: read ? _fixedReply(KoiNativeReplyFormat.responseWindow) : null,
    arguments: [
      if (highFrequency) ...[
        _tsplSelect('标签类别', const ['15693', '14443A', 'FELICA']),
        if (!read) _tsplSelect('写入后锁定', const ['0', '1']),
      ] else
        const KoiNativeArgument._text(
          '锁定或解锁口令（十六进制，0 为关闭）',
          '0',
          _ArgumentWire.text,
          8,
        ),
      _tsplSelect('数据表示', const ['A', 'H'], 'H'),
      const KoiNativeArgument._optionalInteger(
        '起始偏移（16 位字，可省略）',
        0,
        65535,
        '0',
      ),
      _tsplInteger('读取或写入长度', 0, 65535, 12),
      _tsplSelect('存储区', switch ((highFrequency, read)) {
        (true, true) => _tsplHfReadBanks,
        (true, false) => _tsplHfWriteBanks,
        (false, true) => _tsplUhfReadBanks,
        (false, false) => _tsplUhfWriteBanks,
      }),
      if (variable)
        const KoiNativeArgument._text(
          'BASIC 字符串变量',
          r'DATA$',
          _ArgumentWire.text,
          64,
        )
      else
        _tsplQuoted(
          read ? '回包前缀（可省略）' : '写入内容',
          read ? 'Read Data: ' : '123456789012',
        ),
    ],
    encode: (values) {
      final tail = values.length - 5;
      final format = values[tail];
      final offset = values[tail + 1];
      final size = values[tail + 2];
      final bank = values[tail + 3];
      final data = values[tail + 4];
      if (highFrequency) {
        if (values.first != '15693' && bank != 'USR' && bank != 'UID') {
          throw const FormatException('仅 15693 标签支持 AFI、DSFID 和 EAS');
        }
        if (bank == 'UID' &&
            ((offset.isNotEmpty && offset != '0') || size != '0')) {
          throw const FormatException('读取 UID 时偏移量和长度均须为 0');
        }
      } else if (!_tsplRfidPassword.hasMatch(values.first)) {
        throw const FormatException('RFID 口令须为 1–8 位十六进制数字');
      }
      if (bank != 'UID' && size == '0') {
        throw const FormatException('RFID 读写长度须大于零');
      }
      if (variable && !_tsplBasicStringVariable.hasMatch(data)) {
        throw const FormatException(r'写入变量须为以 $ 结尾的 BASIC 变量名');
      }
      if (!read &&
          !variable &&
          (data.isEmpty ||
              data.length > int.parse(size) ||
              (format == 'H' &&
                  !KoiNativeArgument._hexDigits.hasMatch(data)))) {
        throw const FormatException('RFID 写入内容长度或格式与设置不符');
      }
      final fields = [
        if (highFrequency) ...[
          values[0],
          '0',
          if (read) '0' else values[1],
        ] else
          values.first.toUpperCase(),
        format,
        if (bank == 'UID' && offset.isEmpty) '0' else offset,
        size,
        bank,
        if (variable)
          data
        else if (!read || data.isNotEmpty)
          '"${data.replaceAll('"', r'\["]')}"',
      ];
      return _tsplPeripheralLine('RFID $verb,${fields.join(',')}');
    },
  );
}

KoiNativeCommand _tsplRfidLock({bool block = false}) => _tsplSetup(
  block ? 'RFID RFLOCK PERMABLOCK' : 'RFID RFLOCK',
  block ? '永久锁定用户区的连续数据块' : '锁定或解锁 RFID 存储区',
  arguments: [
    if (block) ...[
      _tsplInteger('用户区起始块', 0, 65535, 0),
      _tsplInteger('连续块数', 1, 65535, 3),
    ] else ...[
      _tsplSelect('操作', const ['LOCK', 'UNLOCK', 'PERMALOCK', 'PERMAUNLOCK']),
      for (final bank in const ['EPC', 'USR', 'ACS', 'KIL'])
        _tsplSelect('应用于 $bank 区', const [
          'OFF',
          'ON',
        ], bank == 'EPC' ? 'ON' : 'OFF'),
    ],
    _tsplSelect('口令格式', const ['A', 'H'], 'H'),
    const KoiNativeArgument._text(
      '32 位口令（4 个 ASCII 字符或 8 位十六进制）',
      '12345678',
      _ArgumentWire.text,
      8,
    ),
  ],
  encode: (values) {
    final type = block ? 'PERMABLOCK' : values.first;
    final format = values[values.length - 2];
    final password = values.last;
    if (format == 'H'
        ? password.length != 8 ||
              !_tsplRfidPassword.hasMatch(password) ||
              ((type == 'LOCK' || type == 'UNLOCK') &&
                  int.parse(password, radix: 16) == 0)
        : password.length != 4 || password.contains(',')) {
      throw const FormatException('RFID 锁定口令不符合所选格式或操作');
    }
    final banks = block
        ? values.take(2)
        : [
            for (final (index, bank) in const [
              'EPC',
              'USR',
              'ACS',
              'KIL',
            ].indexed)
              if (values[index + 1] == 'ON') bank else '',
          ];
    if (banks.every((bank) => bank.isEmpty)) {
      throw const FormatException('至少选择一个 RFID 存储区');
    }
    return _tsplPeripheralLine(
      'RFID RFLOCK,$type,${banks.join(',')},$format,$password',
    );
  },
);
