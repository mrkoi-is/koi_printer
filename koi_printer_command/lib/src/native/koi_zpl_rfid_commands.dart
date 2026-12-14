part of 'koi_native_commands.dart';

const _zplRfidBanks = ['', 'E', 'A', '0', '1', '2', '3'];
const _zplRfidLockModes = ['', 'U', 'L', 'O', 'P'];
const _zplRfidStartBlock = KoiNativeArgument._text(
  '起始块（留空使用打印机默认值）',
  '',
  _ArgumentWire.zplOptionalText,
  5,
);
const _zplRfidLength = KoiNativeArgument._text(
  '数据字节数（可留空）',
  '',
  _ArgumentWire.zplOptionalText,
  5,
);
const _zplRfidAccessPassword = KoiNativeArgument._hex(
  '访问密码',
  '12345678',
  (min: 4, max: 4),
);
const _zplRfidSerialPrefix = KoiNativeArgument._text(
  '二进制序列号前缀（可留空）',
  '',
  _ArgumentWire.zplOptionalText,
  38,
);
final _zplRfidBinary = RegExp(r'^[01]*$');
final _zplRfidEpc = RegExp(r'^[0-9]+([.,][0-9]+){0,15}$');
final _zplRfidEpcSeparator = RegExp('[.,]');
final BigInt _zplRfidMaximumPartitionValue = (BigInt.one << 64) - BigInt.one;

String _zplRfidFields(List<String> values) {
  final last = values.lastIndexWhere((value) => value.isNotEmpty);
  return values.take(last + 1).join(',');
}

int? _zplRfidRelativePosition(String value) {
  if (value.length < 2) return null;
  final digits = value.substring(1);
  return switch (value[0]) {
    'F' when _zplBetween(digits, 999) => int.parse(digits),
    'B' when _zplBetween(digits, 30) => -int.parse(digits),
    _ => null,
  };
}

Uint8List _encodeZplRfidCalibration(List<String> values, KoiZplSyntax syntax) {
  final startPosition = values[2];
  final endPosition = values[3];
  final start = _zplRfidRelativePosition(startPosition);
  final end = _zplRfidRelativePosition(endPosition);
  if ((startPosition.isNotEmpty && start == null) ||
      (endPosition.isNotEmpty && endPosition != 'A' && end == null) ||
      (start != null &&
          end != null &&
          (end < start ||
              (endPosition.startsWith('B') &&
                  (!startPosition.startsWith('B') || end == start))))) {
    throw const FormatException('校准区间须按走纸方向指定，或者自动结束');
  }
  final startPower = int.tryParse(values[5]) ?? 0;
  final endPower = int.tryParse(values[6]);
  if (endPower != null && startPower > endPower) {
    throw const FormatException('读写功率区间须从低到高');
  }
  if (values[8].isNotEmpty && values[7].compareTo(values[8]) > 0) {
    throw const FormatException('结束天线须在起始天线之后或为同一天线');
  }
  final fields = syntax._parameters(values, trimTrailingEmpty: true);
  return Uint8List.fromList(ascii.encode('${syntax._format}HR$fields'));
}

Uint8List _encodeZplRfidPartitions(List<String> values, KoiZplSyntax syntax) {
  final bits = values[0];
  final partitionList = values[1];
  final partitions = partitionList.trim().isEmpty
      ? const <String>[]
      : partitionList.split(',').map((item) => item.trim()).toList();
  if (partitions.length > 16) {
    throw const FormatException('最多指定 16 个 EPC 分区');
  }
  var sum = 0;
  var omitted = 0;
  for (final partition in partitions) {
    if (partition.isEmpty) {
      omitted++;
    } else {
      if (!_zplBetween(partition, 64) || int.parse(partition) == 0) {
        throw const FormatException('每个 EPC 分区须为 1–64 位，留空沿用存储值');
      }
      sum += int.parse(partition);
    }
  }
  final total = int.tryParse(bits);
  if (total != null &&
      partitions.isNotEmpty &&
      (total < sum + omitted || total > sum + omitted * 64)) {
    throw const FormatException('分区位数之和须等于总位数');
  }
  final fields = [
    if (bits.isNotEmpty || partitions.isNotEmpty) bits,
    ...partitions,
  ];
  return Uint8List.fromList(
    ascii.encode('${syntax._format}RB${syntax._parameters(fields)}'),
  );
}

void _validateZplRfidBankFields(List<String> values, int start) {
  final address = values[start];
  final length = values[start + 1];
  if (address.isNotEmpty && !_zplBetween(address, 65535)) {
    throw const FormatException('起始块须为 0–65535');
  }
  if (length.isNotEmpty &&
      (!_zplBetween(length, 65535) || int.parse(length) == 0)) {
    throw const FormatException('数据字节数须为 1–65535');
  }
}

void _validateZplRfidWriteData(
  String data,
  String format,
  String indicator,
  String length,
  String bank,
) {
  const invalidData = FormatException('标签数据须符合所选 ASCII、HEX 或 EPC 格式');
  if (data.isEmpty) throw invalidData;
  var extraDigits = 0;
  final validationData = indicator.isEmpty
      ? data
      : data.replaceAllMapped(RegExp('${RegExp.escape(indicator)}[SHEFPQ]'), (
          match,
        ) {
          // The tag supplies decimal values at print time. Hexadecimal
          // substitutions have fixed widths of five or twelve bytes.
          switch (match[0]!.codeUnitAt(1)) {
            case 0x53: // S: 38-bit serial in decimal, up to 12 digits.
              extraDigits += 11;
              return '0';
            case 0x45 || 0x50: // E/P: 96-bit EPC in decimal, up to 29 digits.
              extraDigits += 28;
              return '0';
            case 0x48: // H: hexadecimal serial.
              return format == 'E' ? match[0]! : '0' * 10;
            default: // F/Q: hexadecimal EPC.
              return format == 'E' ? match[0]! : '0' * 24;
          }
        });
  if (format == 'E') {
    if (!_zplRfidEpc.hasMatch(validationData) ||
        validationData
            .split(_zplRfidEpcSeparator)
            .any(
              (token) => BigInt.parse(token) > _zplRfidMaximumPartitionValue,
            )) {
      throw invalidData;
    }
    return;
  }
  var minimum = validationData.length;
  var maximum = minimum + extraDigits;
  if (format == 'H') {
    if (!KoiNativeArgument._hexDigits.hasMatch(validationData)) {
      throw invalidData;
    }
    minimum = (minimum + 1) ~/ 2;
    maximum ~/= 2;
    if (minimum > maximum) throw invalidData;
  }
  if (int.tryParse(length) case final explicit?) {
    if (explicit < minimum || explicit > maximum) {
      throw const FormatException('标签数据的字节数与设置不一致');
    }
    minimum = maximum = explicit;
  }
  if (bank == 'E' && minimum > 12) {
    throw const FormatException('EPC 96 位存储方式最多接受 12 个字节');
  }
  if (bank == 'A') {
    final firstWholeWord = minimum + minimum % 2;
    if (firstWholeWord > 62 || firstWholeWord > maximum) {
      throw const FormatException('自动调整 EPC 位数时须写入 1–31 个 16 位字');
    }
  }
}

Uint8List _encodeZplRfidWrite(List<String> values, KoiZplSyntax syntax) {
  final format = values[1].isEmpty ? 'H' : values[1];
  final data = values[5];
  final requestedIndicator = values[6];
  final indicator = requestedIndicator.isEmpty && format != 'A'
      ? '#'
      : requestedIndicator;
  if (requestedIndicator.isNotEmpty ||
      indicator.isNotEmpty && data.contains(indicator)) {
    syntax._validateParameter(indicator);
  }
  _validateZplRfidBankFields(values, 2);
  _validateZplRfidWriteData(data, format, indicator, values[3], values[4]);
  final fields = syntax._parameters(
    values.sublist(0, 5),
    trimTrailingEmpty: true,
  );
  final useFieldHex = format == 'A';
  final hexIndicator = syntax._chooseHexIndicator(
    excluded: indicator.codeUnits.firstOrNull,
  );
  final payload = useFieldHex
      ? syntax._escapeField(data, hexIndicator: hexIndicator)
      : data;
  syntax._validateParameter(payload, checkDelimiter: false);
  final prefix = syntax._format;
  final fieldHex = useFieldHex
      ? '${prefix}FH${String.fromCharCode(hexIndicator)}'
      : '';
  return Uint8List.fromList(
    ascii.encode('${prefix}RF$fields$fieldHex${prefix}FD$payload${prefix}FS'),
  );
}

Uint8List _encodeZplRfidPassword(
  KoiZplSyntax syntax,
  String operation,
  String data,
) {
  syntax._validateParameter(data, checkDelimiter: false);
  final prefix = syntax._format;
  final args = syntax._parameters([operation, 'H', 'P']);
  return Uint8List.fromList(
    ascii.encode('${prefix}RF$args${prefix}FD$data${prefix}FS'),
  );
}

final List<String> _zplRfidCalibrationAntennas = [
  for (final row in const ['A', 'B', 'C', 'D', 'E'])
    for (var column = 1; column <= (row == 'A' || row == 'B' ? 7 : 4); column++)
      '$row$column',
];

final _zplRfidCommands = <KoiNativeCommand>[
  for (final id in const ['^HL', '~HL'])
    _zplForm(
      id,
      '读取 RFID 数据日志',
      device: true,
      reply: _fixedReply(KoiNativeReplyFormat.zplRfidLog),
    ),
  _zplForm(
    '^HR',
    '使用默认设置校准 RFID 标签',
    device: true,
    reply: (_) => KoiZplCalibrationReply('', ''),
  ),
  _zplForm(
    '^HR <range>',
    '设置 RFID 校准区间并读取结果',
    device: true,
    reply: (fields) => KoiZplCalibrationReply(fields[0], fields[1]),
    arguments: [
      const KoiNativeArgument._text(
        '结果开头',
        'start',
        _ArgumentWire.zplOptionalText,
        64,
      ),
      const KoiNativeArgument._text(
        '结果结尾',
        'end',
        _ArgumentWire.zplOptionalText,
        64,
      ),
      const KoiNativeArgument._text(
        '起点（F0–F999 或 B0–B30）',
        'B20',
        _ArgumentWire.zplOptionalText,
        4,
      ),
      const KoiNativeArgument._text(
        '终点（A 为自动结束）',
        'A',
        _ArgumentWire.zplOptionalText,
        4,
      ),
      _zplSelect('扫描方式', ['A', 'M', '']),
      const KoiNativeArgument._optionalInteger('起始功率', 0, 30, '0'),
      const KoiNativeArgument._optionalInteger('结束功率', 0, 30, '30'),
      _zplSelect('起始天线', [..._zplRfidCalibrationAntennas, '']),
      _zplSelect('结束天线', [..._zplRfidCalibrationAntennas, '']),
    ],
    encode: _encodeZplRfidCalibration,
  ),
  _zplForm(
    '^RB',
    '定义 RFID 标签的 EPC 位分区',
    device: true,
    arguments: [
      const KoiNativeArgument._optionalInteger('总位数', 1, 16 * 64, '96'),
      const KoiNativeArgument._text(
        '分区位数（逗号分隔）',
        '10,26,60',
        _ArgumentWire.zplOptionalText,
        63,
      ),
    ],
    encode: _encodeZplRfidPartitions,
  ),
  _zplForm(
    '^RF',
    '设置读写 RFID 标签的方式',
    device: true,
    arguments: [
      _zplSelect('读写操作', ['R', 'W', 'L', 'P', '']),
      _zplSelect('数据格式', ['H', 'A', 'E', '']),
      _zplRfidStartBlock,
      _zplRfidLength,
      _zplSelect('存储区（空值使用默认值）', _zplRfidBanks),
    ],
    validate: (values) => _validateZplRfidBankFields(values, 2),
    encode: (values, syntax) {
      final fields = syntax._parameters(values, trimTrailingEmpty: true);
      return Uint8List.fromList(ascii.encode('${syntax._format}RF$fields'));
    },
  ),
  _zplForm(
    '^RF <write>',
    '写入 RFID 标签数据并结束字段',
    device: true,
    allowTrailingExample: true,
    arguments: [
      _zplSelect('写入操作', ['W', 'L', '']),
      _zplSelect('数据格式', ['H', 'A', 'E', '']),
      _zplRfidStartBlock,
      _zplRfidLength,
      _zplSelect('存储区（空值使用默认值）', _zplRfidBanks),
      const KoiNativeArgument._text(
        '标签数据',
        '11223344',
        _ArgumentWire.text,
        3072,
      ),
      const KoiNativeArgument._text(
        '序列号代入字符（与 ^RU 一致）',
        '',
        _ArgumentWire.text,
        1,
      ),
    ],
    encode: _encodeZplRfidWrite,
  ),
  _zplForm(
    '^RF <write password>',
    '写入 RFID 标签访问密码或销毁密码',
    device: true,
    arguments: const [
      KoiNativeArgument._hex('访问密码（可留空）', '12345678', (min: 0, max: 4)),
      KoiNativeArgument._hex('销毁密码（可留空）', '', (min: 0, max: 4)),
    ],
    encode: (values, syntax) {
      if (values.every((value) => value.isEmpty) ||
          values.any((value) => value.isNotEmpty && value.length != 8)) {
        throw const FormatException('至少填写一个 4 字节的十六进制密码');
      }
      final passwords = _zplRfidFields(values);
      return _encodeZplRfidPassword(syntax, 'W', passwords);
    },
  ),
  _zplForm(
    '^RF <use password>',
    '为后续 RFID 操作提供访问密码',
    device: true,
    arguments: const [_zplRfidAccessPassword],
    encode: (values, syntax) =>
        _encodeZplRfidPassword(syntax, 'S', values.single),
  ),
  _zplForm('^RL', '永久锁定 RFID 标签的全部存储区', wire: '^RLP', device: true),
  _zplForm(
    '^RLB',
    '永久锁定 RFID 用户存储区的连续区段',
    wire: '^RLB,',
    device: true,
    arguments: [
      _zplInteger('首个区段', 0, 65535, 0),
      _zplInteger('区段数量', 1, 65536, 4),
    ],
    validate: (values) {
      if (int.parse(values[0]) + int.parse(values[1]) > 65536) {
        throw const FormatException('起始区段和区段数量超出地址范围');
      }
    },
  ),
  _zplForm(
    '^RLM',
    '设置 RFID 密码及存储区的锁定状态',
    wire: '^RLM,',
    device: true,
    arguments: [
      for (final region in const ['销毁密码', '访问密码', 'EPC 存储区', '用户存储区'])
        _zplSelect(region, _zplRfidLockModes, region == '用户存储区' ? 'L' : ''),
    ],
    validate: (values) {
      if (values.every((mode) => mode.isEmpty)) {
        throw const FormatException('至少指定一个存储区或密码的锁定方式');
      }
    },
  ),
  _zplForm(
    '^RS',
    '配置 RFID 的读写位置及失败处理',
    device: true,
    arguments: [
      _zplSelect('标签类型', ['8', '']),
      const KoiNativeArgument._text(
        '走纸位置（点数、F/B 毫米或 up/down）',
        'F0',
        _ArgumentWire.zplOptionalText,
        5,
      ),
      const KoiNativeArgument._optionalInteger('报废标记长度（点）', 0, 32000, '100'),
      const KoiNativeArgument._optionalInteger('尝试编码的标签数', 1, 10, '3'),
      _zplSelect('失败处理', ['N', 'P', 'E', '']),
      _zplSelect('输出信号', ['S', 'D', '']),
      _zplSelect(
        '报废标记速度（留空使用默认值）',
        ['', ...koiZplPrintSpeeds],
      ),
    ],
    encode: (values, syntax) {
      final position = values[1];
      if (position.isNotEmpty &&
          !_zplBetween(position, 32000) &&
          _zplRfidRelativePosition(position) == null &&
          !const ['up', 'down'].contains(position)) {
        throw const FormatException('无效的 RFID 读写位置');
      }
      final fields = syntax._parameters([
        ...values.take(6),
        '',
        values.last,
      ], trimTrailingEmpty: true);
      return Uint8List.fromList(ascii.encode('${syntax._format}RS$fields'));
    },
  ),
  _zplForm(
    '^RU',
    '读取 RFID 芯片序列号并设置字段代入字符',
    device: true,
    arguments: const [
      _zplRfidSerialPrefix,
      KoiNativeArgument._text(
        '代入字符（可留空）',
        '',
        _ArgumentWire.zplOptionalText,
        1,
      ),
    ],
    encode: (values, syntax) {
      if (!_zplRfidBinary.hasMatch(values.first)) {
        throw const FormatException('序列号前缀只能使用 0 和 1');
      }
      final fields = syntax._parameters(values, trimTrailingEmpty: true);
      return Uint8List.fromList(ascii.encode('${syntax._format}RU$fields'));
    },
  ),
  _zplForm(
    '^RW',
    '调整 RFID 读写功率和天线',
    device: true,
    arguments: [
      for (final label in const ['读取功率', '写入功率'])
        _zplSelect(label, [
          '',
          'H',
          'M',
          'L',
          for (var i = 0; i <= 30; i++) '$i',
        ], '16'),
      _zplSelect('天线（可留空）', [
        '',
        '1',
        '2',
        for (final row in const ['A', 'B', 'C', 'D', 'E', 'F'])
          for (var i = row == 'F' ? 2 : 1; i <= 4; i++) '$row$i',
      ]),
    ],
  ),
];
