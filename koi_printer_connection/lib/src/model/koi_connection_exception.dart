import 'package:koi_printer_command/koi_printer_command.dart';

/// 连接包暴露的稳定错误分类枚举。
enum KoiConnectionErrorCode {
  /// 调用方提供了格式错误或不完整的配置。
  invalidConfiguration,

  /// 系统平台拒绝了所需权限（如蓝牙或定位权限）。
  permissionDenied,

  /// 蓝牙已被关闭或不可用。
  bluetoothOff,

  /// 未找到请求的目标设备。
  notFound,

  /// 经典蓝牙设备尚未完成系统配对。
  notPaired,

  /// 目标 GATT 服务不可用。
  serviceNotFound,

  /// 目标 GATT 特征不可用。
  characteristicNotFound,

  /// 操作超时。
  timeout,

  /// 在操作执行期间连接链路被关闭或断开。
  disconnected,

  /// 当前平台或设备不支持该项功能。
  unsupported,

  /// 调用方主动发起的取消。
  cancelled,

  /// 传输通道特定异常（无更精确的分类）。
  transport,

  /// 未预期的异常。
  unknown,
}

/// Koi 打印机连接适配器抛出的强类型异常。
class KoiConnectionException implements Exception {
  /// 创建强类型连接异常。
  const KoiConnectionException({
    required this.code,
    required this.operation,
    required this.message,
    this.retryable = false,
    this.cause,
    this.stackTrace,
    this.bytesSent = 0,
    this.reply,
    this.mayHavePrinted = false,
  });

  /// 将任意平台或底层插件异常转换为稳定的 Koi 异常分类。
  ///
  /// 适配器通过此工厂方法规范化异常，调用方无需依赖底层插件的原生异常类型。
  factory KoiConnectionException.from(
    Object error, {
    required String operation,
    KoiConnectionErrorCode fallbackCode = KoiConnectionErrorCode.transport,
    bool retryable = false,
    StackTrace? stackTrace,
    int bytesSent = 0,
    KoiDeviceReply? reply,
    bool mayHavePrinted = false,
  }) {
    if (error is KoiConnectionException) {
      if (bytesSent == 0 && !mayHavePrinted && reply == null) return error;
      return KoiConnectionException(
        code: error.code,
        reply: reply ?? error.reply,
        operation: error.operation,
        message: error.message,
        retryable: !mayHavePrinted && error.retryable,
        cause: error.cause,
        stackTrace: error.stackTrace,
        bytesSent: bytesSent > error.bytesSent ? bytesSent : error.bytesSent,
        mayHavePrinted: mayHavePrinted || error.mayHavePrinted,
      );
    }

    final text = error.toString().toLowerCase();
    final code = _inferCode(text, fallbackCode);
    final inferredRetryable =
        retryable ||
        switch (code) {
          KoiConnectionErrorCode.timeout ||
          KoiConnectionErrorCode.notFound ||
          KoiConnectionErrorCode.disconnected ||
          KoiConnectionErrorCode.transport => true,
          _ => false,
        };

    return KoiConnectionException(
      code: code,
      reply: reply,
      operation: operation,
      message: error.toString(),
      retryable: !mayHavePrinted && inferredRetryable,
      bytesSent: bytesSent,
      mayHavePrinted: mayHavePrinted,
      cause: error,
      stackTrace: stackTrace,
    );
  }

  /// 稳定的错误分类，适用于 UI 提示和重试决策。
  final KoiConnectionErrorCode code;

  /// 发生故障的操作名称（如 `connect`、`write`、`sendAndReceive`）。
  final String operation;

  /// 异常的易读描述信息。
  final String message;

  /// 是否可在无需用户干预的情况下安全重试该操作。
  final bool retryable;

  /// 底层原始插件/平台抛出的异常对象（若有）。
  final Object? cause;

  /// 原始堆栈追踪信息（若有）。
  final StackTrace? stackTrace;

  /// Incomplete or malformed data from this exchange. Diagnostic use only.
  final KoiDeviceReply? reply;

  /// Confirmed transport bytes before failure; in-flight bytes are not guessed.
  final int bytesSent;

  /// A write started and physical output may already be partial.
  final bool mayHavePrinted;

  @override
  String toString() {
    final suffix = cause == null ? '' : ' (cause: $cause)';
    return 'KoiConnectionException['
        '${code.name}] $operation: $message$suffix';
  }

  static KoiConnectionErrorCode _inferCode(
    String text,
    KoiConnectionErrorCode fallback,
  ) {
    if (text.contains('permission') ||
        text.contains('unauthorized') ||
        text.contains('notallowed') ||
        text.contains('not_allowed')) {
      return KoiConnectionErrorCode.permissionDenied;
    }
    if (text.contains('bluetoothnotenabled') ||
        text.contains('bluetooth_not_enabled') ||
        text.contains('bluetooth disabled') ||
        text.contains('bluetooth is turned off') ||
        text.contains('adapter is disabled') ||
        text.contains('adapteroff') ||
        text.contains('adapter_off')) {
      return KoiConnectionErrorCode.bluetoothOff;
    }
    if (text.contains('invalid') &&
        (text.contains('address') ||
            text.contains('uuid') ||
            text.contains('config') ||
            text.contains('argument'))) {
      return KoiConnectionErrorCode.invalidConfiguration;
    }
    if (text.contains('not paired') || text.contains('notpaired')) {
      return KoiConnectionErrorCode.notPaired;
    }
    if (text.contains('characteristic') && text.contains('not')) {
      return KoiConnectionErrorCode.characteristicNotFound;
    }
    if (text.contains('service') && text.contains('not')) {
      return KoiConnectionErrorCode.serviceNotFound;
    }
    if (text.contains('unsupported') ||
        text.contains('not supported') ||
        text.contains('notsupported')) {
      return KoiConnectionErrorCode.unsupported;
    }
    if (text.contains('cancel')) {
      return KoiConnectionErrorCode.cancelled;
    }
    if (text.contains('timeout') || text.contains('timed out')) {
      return KoiConnectionErrorCode.timeout;
    }
    if (text.contains('disconnected') || text.contains('closed')) {
      return KoiConnectionErrorCode.disconnected;
    }
    if (text.contains('not found') || text.contains('device_not_found')) {
      return KoiConnectionErrorCode.notFound;
    }
    return fallback;
  }
}
