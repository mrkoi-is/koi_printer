part of 'koi_native_commands.dart';

/// One complete reply to a GS ( C NV user-memory instruction.
class KoiEscPosNvUserMemoryReply {
  const KoiEscPosNvUserMemoryReply._({
    this.capacityBytes,
    this.availableCapacity = false,
    this.record,
    this.recordCorrupted = false,
    this.keys,
    this.hasMore = false,
  });

  /// The reported used or available capacity for functions 3 and 4.
  final int? capacityBytes;

  /// Whether [capacityBytes] reports unused space.
  final bool availableCapacity;

  /// Up to 80 record bytes from function 2. An empty list means no such key.
  final List<int>? record;

  /// Whether the printer reported the explicit abnormal-record sentinel.
  final bool recordCorrupted;

  /// Up to 40 keys from function 5.
  final List<String>? keys;

  /// Whether the printer has another block for this request.
  final bool hasMore;

  /// Extracts the bytes returned by the legacy FS g 2 command.
  ///
  /// [byteCount] is the number of bytes requested. The reply consists of a
  /// 0x5f header, the requested bytes (0x20–0xfe), and a NUL terminator.
  static Uint8List? tryDecodeLegacyRead(
    List<int> frame, {
    required int byteCount,
  }) {
    if (byteCount < 1 ||
        byteCount > 1024 ||
        frame.length != byteCount + 2 ||
        frame.first != 0x5f ||
        frame.last != 0) {
      return null;
    }
    final data = frame.sublist(1, frame.length - 1);
    if (data.any((byte) => byte < 0x20 || byte > 0xfe)) return null;
    return Uint8List.fromList(data);
  }

  /// Decodes a complete NUL-terminated reply from one of those functions.
  static KoiEscPosNvUserMemoryReply? tryDecode(List<int> frame) {
    if (frame.length < 4 || frame.first != 0x37 || frame.last != 0) {
      return null;
    }
    final function = frame[1];
    if (function == 0x28 || function == 0x29) {
      final capacity = _escDecimalReply(frame, start: 2, digits: 8);
      if (capacity == null) return null;
      return KoiEscPosNvUserMemoryReply._(
        capacityBytes: capacity,
        availableCapacity: function == 0x29,
      );
    }
    final status = frame[2];
    if (frame.length > 84 || (status != 0x40 && status != 0x41)) {
      return null;
    }
    final data = frame.sublist(3, frame.length - 1);
    final hasMore = status == 0x41;
    if (hasMore && data.isEmpty) return null;
    if (function == 0x70) {
      if (!hasMore && data.length == 1 && data.single == 0xff) {
        return const KoiEscPosNvUserMemoryReply._(recordCorrupted: true);
      }
      if (data.any((byte) => byte < 32 || byte > 254)) return null;
      return KoiEscPosNvUserMemoryReply._(
        record: List.unmodifiable(data),
        hasMore: hasMore,
      );
    }
    if (function != 0x71 ||
        data.length.isOdd ||
        data.any((byte) => byte < 32 || byte > 126)) {
      return null;
    }
    return KoiEscPosNvUserMemoryReply._(
      keys: List.unmodifiable([
        for (var i = 0; i < data.length; i += 2)
          String.fromCharCodes(data, i, i + 2),
      ]),
      hasMore: hasMore,
    );
  }
}

/// Decoders for fixed ESC/POS control replies.
abstract interface class KoiEscPosControlReply {
  /// Checks the framing bits of the four-byte basic ASB status.
  static bool isBasicAsbStatus(List<int> frame) =>
      frame.length == 4 &&
      frame.every((byte) => byte >= 0 && byte <= 255) &&
      (frame.first & 0x93) == 0x10 &&
      frame.skip(1).every((byte) => (byte & 0x90) == 0);

  /// Decodes receipt-unit state from the four-byte extended ASB status.
  static ({bool offline, bool offlineCommandsDisabled})? tryDecodeExtendedAsb(
    List<int> frame,
  ) => switch (frame) {
    [0x39, final status, 0x40, 0]
        when status >= 0 && status <= 255 && (status & 0xeb) == 0x41 =>
      (offline: (status & 4) != 0, offlineCommandsDisabled: (status & 16) != 0),
    _ => null,
  };

  /// Extracts the model-specific offline-cause bytes from an offline response.
  static Uint8List? tryDecodeOfflineCause(List<int> frame) {
    if (frame.length < 3 ||
        frame.length > 13 ||
        frame[0] != 0x37 ||
        frame[1] != 0x23 ||
        frame.last != 0) {
      return null;
    }
    final cause = frame.sublist(2, frame.length - 1);
    if (cause.any((byte) => byte < 0x40 || byte > 0x7f)) return null;
    return Uint8List.fromList(cause);
  }

  /// Decodes the power source and raw battery-level code.
  /// Level codes depend on the printer model and battery configuration.
  static ({bool batteryPowered, int levelCode})? tryDecodeBatteryStatus(
    List<int> frame,
  ) => switch (frame) {
    [0x37, 0x45, final source && (0x30 || 0x31), final level, 0]
        when level >= 0x30 && level <= 0x36 =>
      (batteryPowered: source == 0x31, levelCode: level - 0x30),
    _ => null,
  };

  /// Decodes the GS g 2 decimal maintenance counter reply.
  static int? tryDecodeMaintenanceCounter(List<int> frame) =>
      frame.length < 3 || frame.first != 0x5f || frame.last != 0
      ? null
      : _escDecimalReply(frame, start: 1, digits: 10);

  /// Decodes the four-character process ID from GS ( H function 48.
  static String? tryDecodeProcessId(List<int> frame) {
    if (frame.length != 7 ||
        frame.first != 0x37 ||
        frame[1] != 0x22 ||
        frame.last != 0) {
      return null;
    }
    final data = frame.sublist(2, 6);
    if (data.any((byte) => byte < 32 || byte > 126)) return null;
    return String.fromCharCodes(data);
  }

  /// Checks the notice sent after entry into the user setting mode.
  static bool isUserSettingModeNotice(List<int> frame) =>
      frame.length == 3 &&
      frame[0] == 0x37 &&
      frame[1] == 0x20 &&
      frame[2] == 0;
}

int? _escDecimalReply(
  List<int> frame, {
  required int start,
  required int digits,
}) {
  final end = frame.length - 1;
  if (end <= start || end - start > digits) return null;
  var value = 0;
  for (var i = start; i < end; i++) {
    final digit = frame[i] - 0x30;
    if (digit < 0 || digit > 9) return null;
    value = value * 10 + digit;
  }
  return value;
}

Uint8List _encodeEscLegacyNvMemory(List<String> values, {required bool read}) {
  final address = int.parse(values[0]);
  final data = read ? null : _decodeHex(values[1]);
  final length = data?.length ?? int.parse(values[1]);
  if (address + length > 1024) {
    throw const FormatException('地址加长度超出 1024 字节的 NV 用户区');
  }
  if (data != null && data.any((byte) => byte < 32)) {
    throw const FormatException('此命令的 NV 用户数据字节须在 32 到 255 之间');
  }
  return Uint8List.fromList([
    0x1c,
    0x67,
    if (read) 0x32 else 0x31,
    0,
    address & 0xff,
    address >> 8,
    0,
    0,
    length & 0xff,
    length >> 8,
    ...?data,
  ]);
}

KoiNativeCommand _escPageGeometry(int function, String label) => _escControl(
  'GS ( Q <fn=$function>',
  label,
  const [0x1d, 0x28, 0x51],
  body: [function],
  arguments: [
    _escWord('起点 X', 0, 4799, 0),
    _escWord('起点 Y', 0, 4799, 0),
    _escWord('终点 X', 0, 4799, 100),
    _escWord('终点 Y', 0, 4799, function == 48 ? 0 : 30),
    _escChoice('颜色编号', ['1']),
    _escNumber('线宽', 1, 3, 1),
  ],
  suffix: function == 48 ? '0' : '00\x01',
  validate: (values) {
    final dx = int.parse(values[2]) - int.parse(values[0]);
    final dy = int.parse(values[3]) - int.parse(values[1]);
    // GS ( Q functions 48 and 49. Reverse traversal is valid for lines.
    if (function == 48) {
      if ((dx == 0) == (dy == 0)) {
        throw const FormatException('直线必须水平或垂直，起点和终点不能重合');
      }
    } else if (dx <= 0 || dy <= 0) {
      throw const FormatException('矩形终点的 X 和 Y 必须分别大于起点坐标');
    }
  },
);

void _validateEscDownloadedImage(List<String> values) {
  final size = int.parse(values[0]) * int.parse(values[1]) * 8;
  if (values[2].length ~/ 2 != size) {
    throw const FormatException('下载图像数据长度须等于横向单位乘以纵向单位再乘以 8');
  }
}

final _escPosLegacyCommands = <KoiNativeCommand>[
  _escControl('CAN <response>', '结束响应块传输', [0x18], device: true),
  for (final (number, label, argumentLabel) in const [
    (7, '实时查询墨盒状态', '墨盒编号（1 为首色，2 为第二色）'),
    (18, '实时查询接口或客显状态', '查询对象（1 为接口，2 为客显）'),
  ])
    _escControl(
      'DLE EOT <n=$number>',
      label,
      [0x10, 0x04, number],
      arguments: [
        _escChoice(argumentLabel, const ['1', '2']),
      ],
      device: true,
      reply: _fixedReply(KoiNativeReplyFormat.escPosRealtimeStatus),
    ),
  _escControl(
    'DLE EOT <n=8>',
    '实时查询扩展状态',
    [0x10, 0x04, 8, 3],
    device: true,
    reply: _fixedReply(KoiNativeReplyFormat.escPosRealtimeStatus),
  ),
  _escControl(
    'FS g 1',
    '按地址写入 NV 用户区（旧式）',
    [0x1c, 0x67, 0x31],
    device: true,
    arguments: [
      _escWord('起始地址', 0, 1023, 0),
      const KoiNativeArgument._hex('数据', '41 42', (min: 1, max: 1024)),
    ],
    encode: (values) => _encodeEscLegacyNvMemory(values, read: false),
  ),
  _escControl(
    'FS g 2',
    '按地址读取 NV 用户区（旧式）',
    [0x1c, 0x67, 0x32],
    device: true,
    reply: KoiEscPosReplyField.byteCount._select,
    arguments: [
      _escWord('起始地址', 0, 1023, 0),
      _escWord('读取字节数', 1, 1024, 2),
    ],
    encode: (values) => _encodeEscLegacyNvMemory(values, read: true),
  ),
  _escPageGeometry(48, '在页模式绘制线段'),
  _escPageGeometry(49, '在页模式绘制矩形边框'),
  _escControl(
    'GS *',
    '下载临时位图（旧式）',
    [0x1d, 0x2a],
    arguments: [
      _escNumber('横向字节数', 1, 255, 1),
      _escNumber('纵向字节数', 1, 48, 1),
      const KoiNativeArgument._hex('列格式位图', '7e 81 81 81 81 81 7e 00', (
        min: 8,
        max: 1536 * 8,
      )),
    ],
    validate: _validateEscDownloadedImage,
  ),
  _escControl(
    'GS g 0',
    '将可重置的维护计数器清零',
    [0x1d, 0x67, 0x30, 0],
    device: true,
    arguments: [
      KoiNativeArgument._choice(
        '计数器编号',
        [
          for (var n = 10; n <= 79; n++) '$n',
          '110',
          '111',
        ],
        '20',
        _ArgumentWire.word,
      ),
    ],
  ),
  _escControl(
    'GS g 2',
    '查询维护计数器',
    [0x1d, 0x67, 0x32, 0],
    device: true,
    reply: _fixedReply(KoiNativeReplyFormat.escPosCounter),
    arguments: [
      KoiNativeArgument._choice(
        '计数器编号',
        [
          for (var n = 10; n <= 79; n++) '$n',
          '110',
          '111',
          for (var n = 138; n <= 207; n++) '$n',
          '238',
          '239',
        ],
        '20',
        _ArgumentWire.word,
      ),
    ],
  ),
  _escControl(
    'GS w',
    '设置条码模块宽度',
    [0x1d, 0x77],
    arguments: [
      _escChoice('模块宽度编号', [
        for (var n = 2; n <= 6; n++) '$n',
        for (var n = 68; n <= 76; n++) '$n',
      ]),
    ],
  ),
  _escControl(
    'GS z 0',
    '设置恢复联机的等候时间',
    [0x1d, 0x7a, 0x30],
    device: true,
    arguments: [
      _escNumber('装纸等候时间（500 毫秒）', 0, 255, 0),
      _escNumber('恢复确认时间（500 毫秒）', 0, 255, 0),
    ],
  ),
];
