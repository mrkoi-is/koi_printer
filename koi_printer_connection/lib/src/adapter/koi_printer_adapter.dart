import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_connection/src/model/koi_connection_config.dart';
import 'package:koi_printer_connection/src/model/koi_connection_exception.dart';
import 'package:koi_printer_connection/src/model/koi_connection_policy.dart';
import 'package:koi_printer_connection/src/model/koi_connection_types.dart';
import 'package:koi_printer_connection/src/model/koi_reply_framing.dart';

/// 打印机硬件状态。
enum KoiPrinterHardwareState {
  /// A device error was reported.
  error,

  /// This protocol has no configured status query.
  unsupported,

  /// 就绪 (正常)。
  ready,

  /// 缺纸。
  outOfPaper,

  /// 纸仓开盖。
  coverOpen,

  /// 过热。
  overheated,

  /// 未知状态。
  unknown,

  /// The printer has work in progress or is waiting for an operator.
  busy,
}

/// 打印机连接适配器接口。
///
/// 实现:
/// - KoiBleAdapter — BLE (低功耗蓝牙)
/// - KoiNetworkAdapter — TCP/IP 网络
/// - KoiClassicBtAdapter — 经典蓝牙 SPP
///
/// 注意: USB OTG 暂未在 0.3.0 版本中实现。
abstract interface class KoiPrinterAdapter {
  /// 当前连接状态。
  KoiConnectionState get state;

  /// Changes whenever a connection session is replaced or closed.
  int get sessionId;

  /// 连接状态流。
  Stream<KoiConnectionState> get stateStream;

  /// 打印机硬件状态流 (缺纸/开盖/过热等)。
  Stream<KoiPrinterHardwareState> get hardwareStateStream;

  /// 连接类型。
  KoiConnectionType get connectionType;

  /// 当前连接配置。
  KoiConnectionConfig? get config;

  /// 连接策略。
  KoiConnectionPolicy get policy;

  /// 连接到打印机。
  ///
  /// 成功返回；失败抛出 [KoiConnectionException]。
  Future<void> connect(KoiConnectionConfig config);

  /// 断开连接。
  Future<void> disconnect();

  /// 发送指令块。
  ///
  /// [chunks] 是协议层的逻辑分块 (来自 KoiCommandRenderer.render)。
  /// BLE 实现会进一步按 MTU 分块。
  Future<void> sendChunks(List<List<int>> chunks);

  /// 发送指令并读取响应 (用于状态查询)。
  ///
  /// 发送 [bytes] 后等待最多 [timeout] 时间读取响应。
  /// 返回原始响应字节；超时或不支持时抛出 [KoiConnectionException]。
  ///
  /// 内置适配器按 ESC/POS 握手要求确认每个响应块，返回包含块边界的原始字节。
  Future<KoiDeviceReply> sendAndReceive(
    List<int> bytes, {
    bool strict = false,
    Duration timeout = const Duration(seconds: 2),
  });

  /// 主动查询打印机硬件状态 (会发送 ESC/POS 状态查询指令)。
  Future<KoiPrinterHardwareState> queryHardwareState();

  /// 是否已连接并就绪。
  bool get isReady;

  /// 释放资源。
  Future<void> dispose();
}

/// Optional SDK support for an explicit native response framing rule.
abstract interface class KoiFramedPrinterAdapter implements KoiPrinterAdapter {
  /// Exchanges bytes using [framing], or the built-in rule for the request.
  ///
  /// A framing rule assembles the response within one serialized operation.
  /// This always preserves the required ESC/POS block acknowledgements.
  @override
  Future<KoiDeviceReply> sendAndReceive(
    List<int> bytes, {
    bool strict = false,
    Duration timeout = const Duration(seconds: 2),
    KoiReplyFraming? framing,
  });
}

/// Optional transport capability that reports accepted bytes during a send.
abstract interface class KoiProgressPrinterAdapter
    implements KoiPrinterAdapter {
  /// Sends [chunks] and reports cumulative bytes accepted in this operation.
  /// The count is transport evidence, independent of physical output.
  Future<void> sendChunksWithProgress(
    List<List<int>> chunks,
    void Function(int bytesSent) onProgress,
  );
}

/// Optional support for job-correlated confirmation from a printer.
abstract interface class KoiDeviceReceiptPrinterAdapter
    implements KoiPrinterAdapter {
  /// Checks whether the printer explicitly confirmed [jobId] within [timeout].
  Future<bool> confirmPrintJob(String jobId, {required Duration timeout});
}
