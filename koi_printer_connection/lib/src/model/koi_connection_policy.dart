import 'package:koi_printer_connection/src/model/koi_connection_exception.dart';

/// 连接策略 — 提炼自旧 240 次 retry + 3 秒定时器 + 2 秒自动断连。
/// 来源: 架构文档 §7.3
class KoiConnectionPolicy {
  /// 创建连接策略实例。
  /// [autoReconnectInterval] 重连时间间隔，[maxRetries] 最大重试次数。
  const KoiConnectionPolicy({
    this.autoReconnectInterval = const Duration(seconds: 3),
    this.maxRetries = 10,
    this.retryDelay = const Duration(milliseconds: 20),
    this.retryStrategy = KoiRetryStrategy.linear,
    this.writeTimeout = const Duration(seconds: 10),
    this.operationTimeout = const Duration(seconds: 120),
  });

  /// 自动重连间隔 (来自旧 _autoConnectDuration)。
  final Duration autoReconnectInterval;

  /// 最大重试次数 (替代旧硬编码 240)。
  final int maxRetries;

  /// 每次重试间隔 (来自旧 connectDelayDuration)。
  final Duration retryDelay;

  /// 重试策略。
  final KoiRetryStrategy retryStrategy;

  /// Maximum duration of one transport write.
  final Duration writeTimeout;

  /// Maximum execution duration, excluding queue waiting.
  final Duration operationTimeout;

  /// Copies policy values without changing unrelated deadlines.
  KoiConnectionPolicy copyWith({
    Duration? autoReconnectInterval,
    int? maxRetries,
    Duration? retryDelay,
    KoiRetryStrategy? retryStrategy,
    Duration? writeTimeout,
    Duration? operationTimeout,
  }) => KoiConnectionPolicy(
    autoReconnectInterval: autoReconnectInterval ?? this.autoReconnectInterval,
    maxRetries: maxRetries ?? this.maxRetries,
    retryDelay: retryDelay ?? this.retryDelay,
    retryStrategy: retryStrategy ?? this.retryStrategy,
    writeTimeout: writeTimeout ?? this.writeTimeout,
    operationTimeout: operationTimeout ?? this.operationTimeout,
  );

  /// Rejects invalid policies before opening any transport resource.
  void validate() {
    if (writeTimeout <= Duration.zero ||
        operationTimeout <= Duration.zero ||
        maxRetries < 0 ||
        retryDelay < Duration.zero ||
        autoReconnectInterval < Duration.zero) {
      throw const KoiConnectionException(
        code: KoiConnectionErrorCode.invalidConfiguration,
        operation: 'policy',
        message: 'Invalid connection policy deadlines or retry limits',
      );
    }
  }

  /// 根据重试次数计算延迟。
  Duration delayForRetry(int attempt) {
    return switch (retryStrategy) {
      KoiRetryStrategy.linear => retryDelay,
      KoiRetryStrategy.exponential => retryDelay * (1 << attempt.clamp(0, 10)),
    };
  }

  /// 默认策略 (适用大多数打印机)。
  static const defaultPolicy = KoiConnectionPolicy();

  /// 激进策略 (快速重连, 适用 BLE 设备)。
  static const aggressive = KoiConnectionPolicy(
    autoReconnectInterval: Duration(seconds: 1),
    maxRetries: 20,
    retryDelay: Duration(milliseconds: 10),
  );

  /// 保守策略 (网络打印机, 带指数退避)。
  static const conservative = KoiConnectionPolicy(
    autoReconnectInterval: Duration(seconds: 5),
    maxRetries: 5,
    retryDelay: Duration(milliseconds: 200),
    retryStrategy: KoiRetryStrategy.exponential,
  );
}

/// 重试策略。
enum KoiRetryStrategy {
  /// 固定间隔重试。
  linear,

  /// 指数退避重试。
  exponential,
}
