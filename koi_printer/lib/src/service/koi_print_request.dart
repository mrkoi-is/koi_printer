import 'package:koi_printer/koi_native_program.dart';
import 'package:koi_printer/src/service/koi_compatibility.dart';
import 'package:koi_printer_command/koi_printer_command.dart';

/// Overrides are nullable so defaults do not overwrite a document's settings.
class KoiPrintOptions {
  /// Creates a [KoiPrintOptions] instance.
  const KoiPrintOptions({
    this.copies = 1,
    this.previewDifferencesConfirmed = false,
    this.compatibility = KoiCompatibilityMode.compatible,
    this.executionTimeout = const Duration(seconds: 120),
    this.protocol,
    this.paperSize,
    this.qrStrategy,
    this.qrEncoding,
    this.cutBehavior,
    this.rasterizeLabelChinese,
  });

  /// Operator approval of display differences for this job only.
  final bool previewDifferencesConfirmed;

  /// Handling of unknown model and firmware capabilities.
  final KoiCompatibilityMode compatibility;

  /// Positive number of job copies; independent of low-level PRINT quantity.
  final int copies;

  /// Total execution budget, starting when the job leaves the queue.
  final Duration executionTimeout;

  /// Explicit protocol override; null resolves from document and device.
  final KoiCommandProtocol? protocol;

  /// Explicit receipt paper override. Labels use their leading media setup.
  /// Supplying this override for a label fails preflight.
  final KoiPaperSize? paperSize;

  /// Native QR strategy override; null permits device defaults.
  final KoiQrRenderStrategy? qrStrategy;

  /// Explicit QR payload encoding; null resolves element and model defaults.
  final KoiQrEncoding? qrEncoding;

  /// Explicit cut policy override; null preserves document commands.
  final KoiCutBehavior? cutBehavior;

  /// Overrides host text rendering for Chinese TSPL/CPCL labels when set.
  final bool? rasterizeLabelChinese;

  /// Copies explicit overrides, preserving auto-resolution when omitted.
  KoiPrintOptions copyWith({
    int? copies,
    bool? previewDifferencesConfirmed,
    KoiCompatibilityMode? compatibility,
    Duration? executionTimeout,
    Object? protocol = _optionsUnchanged,
    Object? paperSize = _optionsUnchanged,
    Object? qrStrategy = _optionsUnchanged,
    Object? qrEncoding = _optionsUnchanged,
    Object? cutBehavior = _optionsUnchanged,
    Object? rasterizeLabelChinese = _optionsUnchanged,
  }) => KoiPrintOptions(
    copies: copies ?? this.copies,
    previewDifferencesConfirmed:
        previewDifferencesConfirmed ?? this.previewDifferencesConfirmed,
    compatibility: compatibility ?? this.compatibility,
    executionTimeout: executionTimeout ?? this.executionTimeout,
    protocol: identical(protocol, _optionsUnchanged)
        ? this.protocol
        : protocol as KoiCommandProtocol?,
    paperSize: identical(paperSize, _optionsUnchanged)
        ? this.paperSize
        : paperSize as KoiPaperSize?,
    qrStrategy: identical(qrStrategy, _optionsUnchanged)
        ? this.qrStrategy
        : qrStrategy as KoiQrRenderStrategy?,
    qrEncoding: identical(qrEncoding, _optionsUnchanged)
        ? this.qrEncoding
        : qrEncoding as KoiQrEncoding?,
    cutBehavior: identical(cutBehavior, _optionsUnchanged)
        ? this.cutBehavior
        : cutBehavior as KoiCutBehavior?,
    rasterizeLabelChinese: identical(rasterizeLabelChinese, _optionsUnchanged)
        ? this.rasterizeLabelChinese
        : rasterizeLabelChinese as bool?,
  );
}

/// Contract for koi print request.
class KoiPrintRequest {
  /// Creates a [KoiPrintRequest] instance.
  KoiPrintRequest({
    required this.documents,
    this.program,
    this.data = const {},
    this.options = const KoiPrintOptions(),
    this.onTransferProgress,
    this.expectedProfileId,
    String? jobId,
  }) : jobId =
           jobId ?? '${DateTime.now().microsecondsSinceEpoch}_${_counter++}';
  static int _counter = 0;

  /// Stable identifier used by job results and remote status queries.
  final String jobId;

  /// Exclusive native job. Documents must be empty for a native transfer.
  final KoiNativeProgram? program;

  /// Ordered documents preflighted together before the first write.
  final List<KoiPrintDocument> documents;

  /// Template values shared by all documents in this request.
  final Map<String, dynamic> data;

  /// Controls options.
  final KoiPrintOptions options;

  /// Reports the cumulative transfer bytes accepted by the transport.
  final void Function(int bytesSent)? onTransferProgress;

  /// Optional device profile selected when preparing the request.
  final String? expectedProfileId;
}

const _optionsUnchanged = Object();
