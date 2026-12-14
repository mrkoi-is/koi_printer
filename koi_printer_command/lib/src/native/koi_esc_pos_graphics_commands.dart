part of 'koi_native_commands.dart';

/// Memory region measured by a `GS ( L` capacity query.
enum KoiEscPosGraphicsCapacityKind implements KoiNativeReply {
  /// Total capacity of the nonvolatile graphics area.
  nvTotal(0x30),

  /// Unused space in the nonvolatile graphics area.
  nvFree(0x31),

  /// Unused space in the download graphics area.
  downloadFree(0x32);

  const KoiEscPosGraphicsCapacityKind(this._identifier);

  final int _identifier;
}

/// Decoded capacity reported by a `GS ( L` query.
class KoiEscPosGraphicsCapacity {
  const KoiEscPosGraphicsCapacity._(this.kind, this.bytes);

  /// The number of bytes in the reported memory region.
  final int bytes;

  /// Which capacity the printer reported.
  final KoiEscPosGraphicsCapacityKind kind;

  /// Decodes exactly one complete capacity reply.
  static KoiEscPosGraphicsCapacity? tryDecode(List<int> reply) {
    if (reply.length < 4 ||
        reply.length > 11 ||
        reply.first != 0x37 ||
        reply.last != 0) {
      return null;
    }
    final kind = KoiEscPosGraphicsCapacityKind.values
        .where((kind) => kind._identifier == reply[1])
        .firstOrNull;
    if (kind == null) return null;
    var bytes = 0;
    for (var i = 2; i < reply.length - 1; i++) {
      final digit = reply[i] - 0x30;
      if (digit < 0 || digit > 9) return null;
      bytes = bytes * 10 + digit;
    }
    return KoiEscPosGraphicsCapacity._(kind, bytes);
  }
}

/// A block of up to 40 two-character keys from the graphics key query.
class KoiEscPosGraphicsKeyBlock {
  const KoiEscPosGraphicsKeyBlock._(this.nonvolatile, this.hasMore, this.keys);

  /// Whether the list is for nonvolatile graphics instead of download graphics.
  final bool nonvolatile;

  /// Whether acknowledging this block will return another block.
  final bool hasMore;

  /// Keys in the order reported by the printer.
  final List<String> keys;

  /// Decodes one complete response block from function 64 or 80.
  static KoiEscPosGraphicsKeyBlock? tryDecode(List<int> reply) {
    if (reply.length < 4 ||
        reply.length > 84 ||
        reply.length.isOdd ||
        reply.first != 0x37 ||
        reply.last != 0 ||
        (reply[1] != 0x72 && reply[1] != 0x73) ||
        (reply[2] != 0x40 && reply[2] != 0x41)) {
      return null;
    }
    final keys = <String>[];
    for (var i = 3; i < reply.length - 1; i += 2) {
      final first = reply[i];
      final second = reply[i + 1];
      if (first < 32 || first > 126 || second < 32 || second > 126) {
        return null;
      }
      keys.add(String.fromCharCodes([first, second]));
    }
    final hasMore = reply[2] == 0x41;
    if (hasMore && keys.isEmpty) return null;
    return KoiEscPosGraphicsKeyBlock._(
      reply[1] == 0x72,
      hasMore,
      List.unmodifiable(keys),
    );
  }
}

const _ArgumentWire _graphicsByte = _ArgumentWire.byte;
const _ArgumentWire _graphicsWord = _ArgumentWire.word;
const _graphicsKey = [
  KoiNativeArgument._integer('键码第一字节（ASCII）', 32, 126, '65', _graphicsByte),
  KoiNativeArgument._integer('键码第二字节（ASCII）', 32, 126, '66', _graphicsByte),
];
const _graphicsScale = [
  KoiNativeArgument._integer('横向倍数', 1, 2, '1', _graphicsByte),
  KoiNativeArgument._integer('纵向倍数', 1, 2, '1', _graphicsByte),
];
const _graphicsDensity = [
  KoiNativeArgument._choice(
    '横向 DPI（50 为 180）',
    ['50', '51'],
    '50',
    _graphicsByte,
  ),
  KoiNativeArgument._choice(
    '纵向 DPI（50 为 180）',
    ['50', '51'],
    '50',
    _graphicsByte,
  ),
];

KoiNativeCommand _graphicsForm(
  int fn,
  String label, {
  List<KoiNativeArgument> arguments = const [],
  List<int> fixed = const [],
  bool extended = false,
  bool device = false,
  _ReplyBuilder? reply,
  void Function(List<String>)? validate,
}) => KoiNativeCommand._(
  KoiCommandProtocol.escPos,
  'GS ${extended ? '8' : '('} L <fn=$fn>',
  label,
  arguments,
  [0x1d, if (extended) 0x38 else 0x28, 0x4c],
  lengthFieldBytes: extended ? 4 : 2,
  bodyPrefix: [48, fn, ...fixed],
  deviceOperation: device,
  reply: reply,
  validateValues: validate,
);

void _validateGraphicsDensity(List<String> values) {
  if (values[0] != values[1]) {
    throw const FormatException('横向和纵向分辨率必须相同');
  }
}

KoiNativeCommand _defineGraphics(
  int fn,
  String label, {
  required bool extended,
  required bool column,
  required bool buffered,
}) {
  final maxHeight = buffered ? 2400 : 2304;
  final maxBytes = extended ? 0xffffffff - 10 : 0xffff - 10;
  return _graphicsForm(
    fn,
    label,
    extended: extended,
    device: !buffered,
    arguments: [
      if (!column)
        const KoiNativeArgument._choice(
          '图形模式',
          ['48', '52'],
          '48',
          _graphicsByte,
        ),
      if (buffered) ...[
        ..._graphicsScale,
        KoiNativeArgument._integer(
          '颜色编号',
          49,
          column ? 51 : 255,
          '49',
          _graphicsByte,
        ),
      ] else ...[
        ..._graphicsKey,
        KoiNativeArgument._integer(
          '颜色组数',
          1,
          column ? 2 : 4,
          '1',
          _graphicsByte,
        ),
      ],
      const KoiNativeArgument._integer('宽度（点）', 1, 8192, '1', _graphicsWord),
      KoiNativeArgument._integer('高度（点）', 1, maxHeight, '1', _graphicsWord),
      KoiNativeArgument._hex(
        buffered ? '点阵数据' : '每组的颜色字节及点阵数据',
        buffered ? '80' : '31 80',
        (min: buffered ? 1 : 2, max: maxBytes),
      ),
    ],
    fixed: column ? const [48] : const [],
    validate: (values) {
      final mode = column ? 48 : int.parse(values[0]);
      final colorOrCount = int.parse(values[values.length - 4]);
      final width = int.parse(values[values.length - 3]);
      final height = int.parse(values[values.length - 2]);
      final bitmap = values.last;
      final bytesPerPlane = column
          ? width * ((height + 7) ~/ 8)
          : ((width + 7) ~/ 8) * height;
      if (buffered) {
        if (mode == 52 && colorOrCount > 52) {
          throw const FormatException('图形模式 52 的颜色编号应为 49–52');
        }
        if (bitmap.length != bytesPerPlane * 2) {
          throw FormatException('按宽度、高度和排列方式应提供 $bytesPerPlane 个点阵字节');
        }
        return;
      }

      final maxPlanes = mode == 52 ? 4 : (fn == 83 ? 1 : 2);
      if (colorOrCount > maxPlanes) {
        throw FormatException('此指令和图形模式最多支持 $maxPlanes 个颜色组');
      }
      final planeLength = bytesPerPlane + 1;
      final expectedBytes = planeLength * colorOrCount;
      if (bitmap.length != expectedBytes * 2) {
        throw FormatException('按图形尺寸和颜色组数应提供 $expectedBytes 个字节');
      }
      final seenColors = <int>{};
      final maxColor = mode == 52
          ? 52
          : (fn == 83 ? 49 : (colorOrCount == 1 ? 51 : 50));
      for (var offset = 0; offset < bitmap.length; offset += planeLength * 2) {
        final color = _hexByteAt(bitmap, offset);
        if (color < 49 || color > maxColor || !seenColors.add(color)) {
          throw const FormatException('各颜色组的颜色编号须在有效范围内且互不重复');
        }
      }
    },
  );
}

KoiNativeReply _retryBlock(List<String> _) => KoiNativeReplyFormat.escPosRetry;

final _escPosGraphicsCommands = <KoiNativeCommand>[
  const KoiNativeCommand._(
    KoiCommandProtocol.escPos,
    'ACK',
    '确认已收到当前响应块（有后续时继续读取）',
    [],
    [0x06],
    deviceOperation: true,
  ),
  const KoiNativeCommand._(
    KoiCommandProtocol.escPos,
    'NAK',
    '请求重发当前响应块',
    [],
    [0x15],
    deviceOperation: true,
    reply: _retryBlock,
  ),
  for (final (fn, label) in const [
    (0, '查询 NV 图形总容量（等效编号）'),
    (48, '查询 NV 图形总容量'),
    (3, '查询 NV 图形剩余容量（等效编号）'),
    (51, '查询 NV 图形剩余容量'),
    (4, '查询下载图形剩余容量（等效编号）'),
    (52, '查询下载图形剩余容量'),
  ])
    _graphicsForm(
      fn,
      label,
      device: true,
      reply: _fixedReply(switch (fn) {
        0 || 48 => KoiEscPosGraphicsCapacityKind.nvTotal,
        3 || 51 => KoiEscPosGraphicsCapacityKind.nvFree,
        _ => KoiEscPosGraphicsCapacityKind.downloadFree,
      }),
    ),
  for (final fn in const [1, 49])
    _graphicsForm(
      fn,
      '设置图形基准分辨率',
      arguments: _graphicsDensity,
      validate: _validateGraphicsDensity,
    ),
  for (final fn in const [2, 50]) _graphicsForm(fn, '打印缓冲区图形'),
  for (final (fn, memory) in const [(64, 'NV'), (80, '下载')]) ...[
    _graphicsForm(
      fn,
      '查询 $memory 图形键码（需握手）',
      fixed: const [75, 67],
      device: true,
      reply: _fixedReply(
        fn == 64
            ? KoiEscPosHandshake.nvGraphicsKeys
            : KoiEscPosHandshake.downloadGraphicsKeys,
      ),
    ),
    _graphicsForm(
      fn + 1,
      '删除全部 $memory 图形',
      fixed: const [67, 76, 82],
      device: true,
    ),
    _graphicsForm(
      fn + 2,
      '按键码删除 $memory 图形',
      arguments: _graphicsKey,
      device: true,
    ),
    for (final extended in const [false, true]) ...[
      _defineGraphics(
        fn + 3,
        '定义 $memory 图形（行位图）',
        extended: extended,
        column: false,
        buffered: false,
      ),
      _defineGraphics(
        fn + 4,
        '定义 $memory 图形（列位图）',
        extended: extended,
        column: true,
        buffered: false,
      ),
    ],
    _graphicsForm(
      fn + 5,
      '缩放打印 $memory 图形',
      arguments: [..._graphicsKey, ..._graphicsScale],
    ),
  ],
  for (final extended in const [false, true]) ...[
    _defineGraphics(
      112,
      '将行位图写入打印缓冲区',
      extended: extended,
      column: false,
      buffered: true,
    ),
    _defineGraphics(
      113,
      '将列位图写入打印缓冲区',
      extended: extended,
      column: true,
      buffered: true,
    ),
  ],
];
