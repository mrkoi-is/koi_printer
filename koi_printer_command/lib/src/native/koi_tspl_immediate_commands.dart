part of 'koi_native_commands.dart';

/// Printer activity identified by the first byte of a TSPL `ESC ! S` reply.
enum KoiTsplPrinterActivity {
  /// Ready to print.
  normal(0x40),

  /// Paused.
  paused(0x60),

  /// Moving a label backward.
  backfeeding(0x42),

  /// Cutter is active.
  cutting(0x43),

  /// A printer error is present.
  error(0x45),

  /// Advancing to the next label.
  formFeeding(0x46),

  /// Waiting for the print key to be pressed.
  waitingForPrintKey(0x4b),

  /// Waiting for the current label to be removed.
  waitingForLabelRemoval(0x4c),

  /// Printing a batch.
  printing(0x50),

  /// Preparing the label image.
  imaging(0x57);

  const KoiTsplPrinterActivity(this._code);

  final int _code;
}

/// Extended activity, warning and error flags from a TSPL `ESC ! S` reply.
class KoiTsplExtendedStatus {
  const KoiTsplExtendedStatus._(
    this.activity,
    this.warningFlags,
    this.mechanismErrorFlags,
    this.mediaErrorFlags,
  );

  /// Printer activity reported in the message byte.
  final KoiTsplPrinterActivity activity;

  /// Warning bits, with the constant framing bits removed.
  final int warningFlags;

  /// Mechanism error bits, with the constant framing bits removed.
  final int mechanismErrorFlags;

  /// Media error bits, with the constant framing bits removed.
  final int mediaErrorFlags;

  /// Label stock is low.
  bool get paperLow => warningFlags & 0x01 != 0;

  /// Ribbon is low.
  bool get ribbonLow => warningFlags & 0x02 != 0;

  /// The RS-232 receive buffer is full.
  bool get receiveBufferFull => warningFlags & 0x08 != 0;

  /// The print head has unhealthy dots.
  bool get unhealthyDots => warningFlags & 0x20 != 0;

  /// The print head is overheated.
  bool get printheadOverheated => mechanismErrorFlags & 0x01 != 0;

  /// The stepper motor is overheated.
  bool get motorOverheated => mechanismErrorFlags & 0x02 != 0;

  /// The print head has an error.
  bool get printheadError => mechanismErrorFlags & 0x04 != 0;

  /// The cutter is jammed.
  bool get cutterJammed => mechanismErrorFlags & 0x08 != 0;

  /// The printer has insufficient memory.
  bool get insufficientMemory => mechanismErrorFlags & 0x10 != 0;

  /// No paper is present.
  bool get paperEmpty => mediaErrorFlags & 0x01 != 0;

  /// The paper is jammed.
  bool get paperJammed => mediaErrorFlags & 0x02 != 0;

  /// The ribbon is empty.
  bool get ribbonEmpty => mediaErrorFlags & 0x04 != 0;

  /// The ribbon is jammed.
  bool get ribbonJammed => mediaErrorFlags & 0x08 != 0;

  /// The print head is open.
  bool get printheadOpen => mediaErrorFlags & 0x20 != 0;

  /// Decodes an entire eight-byte frame, including its control characters.
  static KoiTsplExtendedStatus? tryDecode(List<int> reply) {
    if (reply.length != 8 ||
        reply[0] != 0x02 ||
        reply[5] != 0x03 ||
        reply[6] != 0x0d ||
        reply[7] != 0x0a ||
        reply.sublist(1, 5).any((byte) => byte < 0x40 || byte > 0x7f)) {
      return null;
    }
    final activity = KoiTsplPrinterActivity.values
        .where((activity) => activity._code == reply[1])
        .firstOrNull;
    if (activity == null) return null;
    return KoiTsplExtendedStatus._(
      activity,
      reply[2] & 0x3f,
      reply[3] & 0x3f,
      reply[4] & 0x3f,
    );
  }
}

final _tsplImmediateCommands = <KoiNativeCommand>[
  for (final (selector, label) in const [
    ('Y', '切换到 CPCL 行打印模式（EZC）'),
    ('Z', '退出 CPCL 行打印模式（EZC）'),
  ])
    KoiNativeCommand._(
      KoiCommandProtocol.tspl,
      '<ESC> $selector',
      label,
      const [],
      [0x1b, selector.codeUnitAt(0)],
      deviceOperation: true,
    ),
  for (final (selector, label, reply) in const [
    ('?', '查询打印机状态', KoiNativeReplyFormat.singleByteStatus),
    ('C', '重启并跳过 AUTO.BAS', null),
    ('D', '禁用 ESC 开头的即时指令', null),
    ('O', '解除暂停', null),
    ('P', '暂停打印', null),
    ('Q', '有 AUTO.BAS 时重启并跳过它', null),
    ('R', '重置打印机并清除已下载文件', null),
    ('S', '查询八字节扩展状态', KoiNativeReplyFormat.tsplExtendedStatus),
    ('F', '即时走一张标签', null),
    ('.', '取消全部待打印文件', null),
  ])
    KoiNativeCommand._(
      KoiCommandProtocol.tspl,
      '<ESC>!$selector',
      label,
      const [],
      [0x1b, 0x21, selector.codeUnitAt(0)],
      deviceOperation: true,
      reply: reply == null ? null : _fixedReply(reply),
    ),
  for (final (selector, label, reply) in const [
    ('@', '查询打印机累计里程', KoiNativeReplyFormat.tsplDecimal),
    ('A', '查询剩余内存字节数', KoiNativeReplyFormat.tsplDecimal),
    ('C', '查询是否安装实时时钟', KoiNativeReplyFormat.tsplRtc),
    ('D', '进入转储模式', null),
    ('E', '启用 ESC 开头的即时指令', null),
    ('F', '查询已安装的文件和字体', KoiNativeReplyFormat.tsplFiles),
    ('I', '查询代码页和国家代码', KoiNativeReplyFormat.tsplCodePage),
    ('T', '查询型号名称和编号', KoiNativeReplyFormat.responseWindow),
  ])
    KoiNativeCommand._(
      KoiCommandProtocol.tspl,
      '~!$selector',
      label,
      const [],
      [0x7e, 0x21, selector.codeUnitAt(0)],
      deviceOperation: true,
      reply: reply == null ? null : _fixedReply(reply),
    ),
];
