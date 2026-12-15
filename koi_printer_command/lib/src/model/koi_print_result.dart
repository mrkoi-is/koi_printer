import 'package:koi_printer_command/src/renderer/koi_render_result.dart';

/// 打印结果 — sealed class 表示成功或各种失败。
/// Print result — sealed class representing success or categorized failure.
///
/// 使用模式匹配处理:
/// ```dart
/// switch (result) {
///   case KoiPrintSuccess():
///     print('打印成功: ${result.documentName}');
///   case KoiPrintFailure():
///     print('打印失败: ${result.error}');
/// }
/// ```
sealed class KoiPrintResult {
  const KoiPrintResult({this.replies = const []});

  /// Captured exchanges, independent of physical print confirmation.
  final List<KoiDeviceReply> replies;

  /// Stable identifier used by job results and remote status queries.
  String get jobId;

  /// Bytes confirmed accepted by the transport, excluding unconfirmed writes.
  int get bytesSent;

  /// Whether transmission started and paper may already contain partial output.
  bool get mayHavePrinted;

  /// Compiler errors and warnings with document or element locations.
  List<KoiDiagnostic> get diagnostics;

  /// Terminal transfer status; does not imply physical paper completion.
  String get status;
}

/// 打印成功。
class KoiPrintSuccess extends KoiPrintResult {
  /// 创建表示打印成功的实例。
  const KoiPrintSuccess({
    this.documentName,
    this.bytesSent = 0,
    this.jobId = '',
    super.replies,
    this.diagnostics = const [],
    this.deviceConfirmed = false,
  });
  @override
  final String jobId;
  @override
  final List<KoiDiagnostic> diagnostics;
  @override
  bool get mayHavePrinted => true;
  @override
  String get status => 'transferred';

  /// 打印的文档名称。
  final String? documentName;

  /// 已发送的字节数。
  @override
  final int bytesSent;

  /// Whether printer-level evidence explicitly confirms this job.
  final bool deviceConfirmed;
}

/// 打印失败。
/// KoiPrintFailure.
class KoiPrintFailure extends KoiPrintResult {
  /// 创建表示打印失败的实例，记录失败原因。
  const KoiPrintFailure({
    required this.error,
    this.errorCode,
    this.documentName,
    this.isRetryable = false,
    this.jobId = '',
    this.bytesSent = 0,
    this.mayHavePrinted = false,
    this.cancelled = false,
    super.replies,
    this.diagnostics = const [],
  });

  /// 错误描述。
  @override
  final String jobId;
  @override
  final int bytesSent;
  @override
  final bool mayHavePrinted;
  @override
  final List<KoiDiagnostic> diagnostics;

  /// Whether the caller or target lifecycle cancelled this job.
  final bool cancelled;
  @override
  String get status => cancelled ? 'cancelled' : 'failed';

  /// Controls error.
  final String error;

  /// 错误代码 (可选)。
  final String? errorCode;

  /// 尝试打印的文档名称。
  final String? documentName;

  /// 是否可重试。
  final bool isRetryable;
}

/// Confidence in the boundary of a device response.
enum KoiReplyIntegrity {
  /// The response satisfies its frame contract.
  complete,

  /// Transport or sentinel alone cannot prove the payload length.
  unknown,

  /// A known contract was violated.
  invalid,
}

/// Immutable device evidence. Only [data] is available for business use.
final class KoiDeviceReply {
  /// Takes a defensive snapshot of one exchange.
  KoiDeviceReply(
    List<int> bytes, {
    this.integrity = KoiReplyIntegrity.complete,
    this.strict = false,
    this.sessionId = 0,
    this.jobId,
    this.step,
    this.batch = false,
    this.truncated = false,
  }) : rawBytes = List<int>.unmodifiable(bytes);

  /// Diagnostic bytes even when rejected.
  final List<int> rawBytes;

  /// Frame validation result.
  final KoiReplyIntegrity integrity;

  /// Enforce verified integrity.
  final bool strict;

  /// Session that initiated the exchange.
  final int sessionId;

  /// Queue identity when associated with a print job.
  final String? jobId;

  /// Zero-based command index, absent for unassigned batches.
  final int? step;

  /// Multiple possible owners. Never split by delimiter guessing.
  final bool batch;

  /// Input exceeded the diagnostic limit. The stored bytes are a prefix.
  final bool truncated;

  /// Rejection reason or compatibility warning.
  String? get diagnostic => truncated
      ? 'captureTruncated'
      : batch
      ? 'ambiguousBatch'
      : switch (integrity) {
          KoiReplyIntegrity.complete => null,
          KoiReplyIntegrity.unknown => 'unknownIntegrity',
          KoiReplyIntegrity.invalid => 'invalidFrame',
        };

  /// Rejected data cannot be consumed as a successful query.
  bool get rejected =>
      truncated ||
      integrity == KoiReplyIntegrity.invalid ||
      (strict && diagnostic != null);

  /// Only a single attributable response can represent a command result.
  List<int>? get data => rejected || batch ? null : rawBytes;
}
