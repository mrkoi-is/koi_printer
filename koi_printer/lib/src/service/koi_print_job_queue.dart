import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:koi_printer/src/config/koi_print_config.dart';
import 'package:koi_printer/src/koi_print_document_copies.dart';
import 'package:koi_printer/src/koi_printer_factory.dart';
import 'package:koi_printer/src/koi_template_engine.dart';
import 'package:koi_printer/src/model/koi_printer_profile.dart';
import 'package:koi_printer/src/service/koi_print_request.dart';
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';

/// Legacy call adapter. All jobs execute through submit().
class KoiPrintJob {
  /// Creates a [KoiPrintJob] instance.
  KoiPrintJob({
    required this.documents,
    required this.config,
    this.copies = 1,
    this.onComplete,
  });

  /// Ordered documents preflighted together before the first write.
  final List<KoiPrintDocument> documents;

  /// Configuration used by the legacy request adapter.
  final KoiPrintConfig config;

  /// Positive number of job copies; independent of low-level PRINT quantity.
  final int copies;

  /// Optional callback invoked exactly once when the job terminates.
  final void Function(KoiPrintResult)? onComplete;
}

class _PendingJob {
  _PendingJob(
    this.request,
    this.adapter,
    this.sessionId,
    this.chunks,
    this.diagnostics,
  );
  final KoiPrintRequest request;
  final KoiPrinterAdapter adapter;
  final int sessionId;
  final List<List<List<int>>> chunks;
  final List<KoiDiagnostic> diagnostics;
  final complete = Completer<KoiPrintResult>();
  final cancelSignal = Completer<void>();
  bool cancelled = false;
  bool started = false;
}

/// Preflight all documents, then serialize immutable jobs for a bound session.
class KoiPrintJobQueue {
  /// Creates a [KoiPrintJobQueue] instance.
  KoiPrintJobQueue({KoiPrinterAdapter? adapter})
    // Keep the public constructor parameter independent of the private field.
    // ignore: prefer_initializing_formals
    : _adapter = adapter;

  KoiPrinterAdapter? _adapter;

  /// Replacing the target invalidates work for the previous adapter.
  KoiPrinterAdapter? get adapter => _adapter;
  set adapter(KoiPrinterAdapter? value) {
    if (identical(value, _adapter)) return;
    _adapter = value;
    unawaited(clear());
    final active = _active;
    if (active != null) {
      active.cancelled = true;
      unawaited(
        active.adapter.disconnect().then<void>(
          (_) {
            if (!active.cancelSignal.isCompleted) {
              active.cancelSignal.complete();
            }
          },
          onError: (Object _, StackTrace _) {
            if (!active.cancelSignal.isCompleted) {
              active.cancelSignal.complete();
            }
          },
        ),
      );
    }
  }

  final _queue = Queue<_PendingJob>();
  final _idleWaiters = <Completer<void>>[];
  _PendingJob? _active;
  bool _processing = false;
  bool _closed = false;

  /// Number of jobs currently waiting to execute.
  int get length => _queue.length;

  /// Whether a job is executing.
  bool get isProcessing => _processing;

  /// Adapts a legacy job to the unified request pipeline.
  Future<KoiPrintResult> enqueue(
    KoiPrintJob job, {
    KoiPrinterProfile? profile,
  }) async {
    final result = await submit(
      KoiPrintRequest(
        documents: job.documents,
        options: KoiPrintOptions(
          copies: job.copies,
          protocol: job.config.renderer.protocol,
          qrStrategy: job.config.renderer.qrStrategy,
          paperSize: job.config.paperSize,
          cutBehavior: job.config.cutBehavior,
        ),
      ),
      profile: profile,
    );
    try {
      job.onComplete?.call(result);
    } on Object catch (error) {
      debugPrint('KoiPrintJobQueue completion callback failed: $error');
    }
    return result;
  }

  /// Validates and snapshots the request before scheduling transmission.
  Future<KoiPrintResult> submit(
    KoiPrintRequest request, {
    KoiPrinterProfile? profile,
    KoiCommandRenderer? renderer,
    KoiCutBehavior? userCutBehavior,
  }) async {
    final target = adapter;
    final options = request.options;
    if (_closed || target == null || !target.isReady) {
      return KoiPrintFailure(
        error: '打印机未连接或尚未就绪',
        errorCode: 'disconnected',
        jobId: request.jobId,
      );
    }
    try {
      if (options.copies <= 0 ||
          request.documents.isEmpty ||
          options.executionTimeout <= Duration.zero) {
        throw const FormatException(
          'A job needs documents and positive copies',
        );
      }
      final ticketJob = request.documents.first is KoiTicketDocument;
      if (request.documents.any(
        (doc) => (doc is KoiTicketDocument) != ticketJob,
      )) {
        return KoiPrintFailure(
          error: 'A job cannot mix ticket and label documents',
          errorCode: 'validation',
          jobId: request.jobId,
          diagnostics: const [
            KoiDiagnostic(
              'protocolMismatch',
              'One job requires one document type',
              path: 'documents',
              property: 'documentType',
            ),
          ],
        );
      }
      final chunks = <List<List<int>>>[];
      final diagnostics = <KoiDiagnostic>[];
      for (
        var documentIndex = 0;
        documentIndex < request.documents.length;
        documentIndex++
      ) {
        final source = request.documents[documentIndex];
        // JSON cloning snapshots nested lists and image bytes before any await.
        var doc = koiSnapshotDocument(source);
        final expansion = const KoiTemplateEngine().expand(doc, request.data);
        if (expansion.diagnostics.any((d) => d.isError)) {
          return KoiPrintFailure(
            error: expansion.diagnostics.join('\n'),
            errorCode: 'template',
            jobId: request.jobId,
            diagnostics: expansion.diagnostics,
          );
        }
        doc = expansion.document;
        final protocol =
            options.protocol ??
            (doc is KoiTicketDocument
                ? KoiCommandProtocol.escPos
                : profile?.protocols
                          .where((p) => p != KoiCommandProtocol.escPos)
                          .firstOrNull ??
                      KoiCommandProtocol.tspl);
        if ((protocol == KoiCommandProtocol.escPos) !=
            (doc is KoiTicketDocument)) {
          return KoiPrintFailure(
            error: 'Document is incompatible with $protocol',
            errorCode: 'validation',
            jobId: request.jobId,
            diagnostics: [
              KoiDiagnostic(
                'protocolMismatch',
                'Document type disagrees with protocol',
                path: 'documents[$documentIndex]',
                property: 'protocol',
              ),
            ],
          );
        }
        if (profile != null && !profile.protocols.contains(protocol)) {
          throw const FormatException(
            'Profile does not support the requested protocol',
          );
        }
        if (doc is KoiTicketDocument) {
          doc = doc.copyWith(
            elements: doc.elements.map((element) {
              if (element is! KoiQrCodeElement) return element;
              final encoding =
                  options.qrEncoding ??
                  (element.encodingExplicit
                      ? element.encoding
                      : profile?.qrEncoding);
              return encoding == null
                  ? element
                  : element.copyWith(encoding: encoding);
            }).toList(),
          );
          doc = doc.copyWith(
            paperSize:
                options.paperSize ??
                (doc.paperSizeExplicit || profile == null
                    ? doc.paperSize
                    : KoiPaperSize(
                        widthMm: profile.paperWidthMm,
                        widthDots: profile.dotsPerLine,
                        dpi: profile.dpi,
                      )),
          );
          final explicitCut = doc.elements.any(
            (element) => element is KoiCutElement,
          );
          final cut =
              options.cutBehavior ?? (explicitCut ? null : userCutBehavior);
          if (profile?.supportsCut == false &&
              (options.cutBehavior == null
                  ? explicitCut
                  : options.cutBehavior != KoiCutBehavior.noCut)) {
            throw const FormatException(
              'Explicit cut on a printer without cutter',
            );
          }
          if (profile?.supportsCut == false &&
              cut != null &&
              cut != KoiCutBehavior.noCut) {
            diagnostics.add(
              const KoiDiagnostic(
                'cutOmitted',
                'Automatic cut omitted because this printer has no cutter',
                property: 'cutBehavior',
                isError: false,
              ),
            );
          }
          var elements = doc.elements;
          if (cut != null) {
            elements = elements.where((e) => e is! KoiCutElement).toList();
            if ((cut == KoiCutBehavior.cutPerCopy ||
                    cut == KoiCutBehavior.cutAtEnd &&
                        documentIndex == request.documents.length - 1) &&
                profile?.supportsCut != false) {
              elements.add(const KoiCutElement());
            }
          }
          doc = doc.copyWith(elements: elements);
          if (profile != null &&
              doc.paperSize.widthDots > profile.dotsPerLine) {
            throw const FormatException(
              'Document exceeds printer printable width',
            );
          }
        }
        if (doc is KoiLabelDocument) {
          final explicitCut = doc.elements.any(
            (element) => element is KoiLabelCutElement,
          );
          final cut =
              options.cutBehavior ?? (explicitCut ? null : userCutBehavior);
          if (profile?.supportsCut == false &&
              (options.cutBehavior == null
                  ? explicitCut
                  : options.cutBehavior != KoiCutBehavior.noCut)) {
            throw const FormatException(
              'Explicit cut on a printer without cutter',
            );
          }
          if (cut != null) {
            final elements = doc.elements
                .where((element) => element is! KoiLabelCutElement)
                .toList();
            if ((cut == KoiCutBehavior.cutPerCopy ||
                    cut == KoiCutBehavior.cutAtEnd &&
                        documentIndex == request.documents.length - 1) &&
                profile?.supportsCut != false) {
              elements.add(const KoiLabelCutElement());
            }
            if (cut != KoiCutBehavior.noCut && profile?.supportsCut == false) {
              diagnostics.add(
                const KoiDiagnostic(
                  'cutOmitted',
                  'Automatic label cut omitted: printer has no cutter',
                  property: 'cutBehavior',
                  isError: false,
                ),
              );
            }
            doc = doc.copyWith(elements: elements);
          }
        }
        if (renderer != null && renderer.protocol != protocol) {
          throw const FormatException(
            'Renderer protocol disagrees with request',
          );
        }
        final normalized = normalizeKoiPrintDocumentCopies(doc);
        final output = (renderer ?? KoiPrinterFactory.createRenderer(protocol))
            .render(
              normalized,
              qrStrategy: options.qrStrategy,
              context: KoiRenderContext(qrStrategy: profile?.bestQrStrategy),
            );
        if (!output.isValid) {
          return KoiPrintFailure(
            error: output.diagnostics.join('\n'),
            errorCode: 'validation',
            jobId: request.jobId,
            diagnostics: output.diagnostics,
          );
        }
        diagnostics.addAll(output.diagnostics);
        chunks.add(output.chunks);
      }
      final pending = _PendingJob(
        request,
        target,
        target.sessionId,
        List.unmodifiable(chunks),
        diagnostics,
      );
      _queue.add(pending);
      if (!_processing) unawaited(_process());
      return await pending.complete.future;
    } on Object catch (error) {
      return KoiPrintFailure(
        error: error.toString(),
        errorCode: 'validation',
        jobId: request.jobId,
      );
    }
  }

  Future<void> _process() async {
    _processing = true;
    try {
      while (_queue.isNotEmpty) {
        final job = _queue.removeFirst();
        _active = job;
        final clock = Stopwatch()..start();
        var sent = 0;
        var attempted = false;
        try {
          if (job.cancelled || _closed) {
            throw const KoiConnectionException(
              code: KoiConnectionErrorCode.cancelled,
              operation: 'job',
              message: 'Job cancelled',
            );
          }
          for (var copy = 0; copy < job.request.options.copies; copy++) {
            if (job.cancelled ||
                job.adapter.sessionId != job.sessionId ||
                !job.adapter.isReady) {
              throw const KoiConnectionException(
                code: KoiConnectionErrorCode.cancelled,
                operation: 'job',
                message: 'Target session changed',
              );
            }
            for (final document in job.chunks) {
              if (job.cancelled || job.adapter.sessionId != job.sessionId) {
                throw StateError('Session changed');
              }
              job.started = true;
              attempted = true;
              final remaining =
                  job.request.options.executionTimeout - clock.elapsed;
              if (remaining <= Duration.zero) {
                throw TimeoutException('Job execution deadline');
              }
              await Future.any<void>([
                job.adapter.sendChunks(document),
                job.cancelSignal.future.then(
                  (_) => throw const KoiConnectionException(
                    code: KoiConnectionErrorCode.cancelled,
                    operation: 'job',
                    message: 'Job cancelled',
                  ),
                ),
              ]).timeout(
                remaining,
                onTimeout: () {
                  unawaited(
                    job.adapter.disconnect().catchError((Object _) {}),
                  );
                  throw TimeoutException('Job execution deadline');
                },
              );
              sent += document.fold<int>(0, (s, c) => s + c.length);
              if (job.cancelled) {
                throw const KoiConnectionException(
                  code: KoiConnectionErrorCode.cancelled,
                  operation: 'job',
                  message: 'Job cancelled during transfer',
                );
              }
            }
          }
          job.complete.complete(
            KoiPrintSuccess(
              bytesSent: sent,
              jobId: job.request.jobId,
              diagnostics: job.diagnostics,
            ),
          );
        } on Object catch (error) {
          final cancelled =
              job.cancelled ||
              error is KoiConnectionException &&
                  error.code == KoiConnectionErrorCode.cancelled;
          job.complete.complete(
            KoiPrintFailure(
              error: error.toString(),
              errorCode: cancelled ? 'cancelled' : 'transport',
              jobId: job.request.jobId,
              bytesSent:
                  sent +
                  (error is KoiConnectionException ? error.bytesSent : 0),
              mayHavePrinted:
                  attempted ||
                  error is KoiConnectionException && error.mayHavePrinted,
              isRetryable: !attempted,
              cancelled: cancelled,
            ),
          );
        } finally {
          _active = null;
        }
      }
    } finally {
      _processing = false;
      _notifyIdle();
    }
  }

  /// Cancels the matching job and disconnects an active partial transfer.
  Future<void> cancel(String jobId) async {
    for (final job in _queue.toList()) {
      if (job.request.jobId == jobId) {
        _queue.remove(job);
        job.cancelled = true;
        job.complete.complete(
          KoiPrintFailure(
            error: 'Job cancelled',
            errorCode: 'cancelled',
            jobId: jobId,
            cancelled: true,
          ),
        );
      }
    }
    final active = _active;
    if (active != null && active.request.jobId == jobId) {
      active.cancelled = true;
      try {
        await active.adapter.disconnect();
      } finally {
        if (!active.cancelSignal.isCompleted) active.cancelSignal.complete();
      }
    }
  }

  /// Cancels waiting jobs without silently losing their completion results.
  Future<List<KoiPrintResult>> clear() async {
    final results = <KoiPrintResult>[];
    while (_queue.isNotEmpty) {
      final job = _queue.removeFirst();
      final result = KoiPrintFailure(
        error: 'Job cancelled',
        errorCode: 'cancelled',
        jobId: job.request.jobId,
        cancelled: true,
      );
      job.complete.complete(result);
      results.add(result);
    }
    _notifyIdle();
    return results;
  }

  /// Cancels waiting jobs and interrupts an active transfer without closing the
  /// queue.
  Future<void> interrupt() async {
    await clear();
    final active = _active;
    if (active != null) await cancel(active.request.jobId);
    await waitUntilIdle();
  }

  /// Stops new work and awaits cleanup of active resources.
  Future<void> close() async {
    _closed = true;
    await clear();
    final active = _active;
    if (active != null) await cancel(active.request.jobId);
    await waitUntilIdle();
  }

  /// Completes when all active and queued jobs have terminated.
  Future<void> waitUntilIdle() {
    if (!_processing && _queue.isEmpty) return Future.value();
    final waiter = Completer<void>();
    _idleWaiters.add(waiter);
    return waiter.future;
  }

  void _notifyIdle() {
    if (_processing || _queue.isNotEmpty) return;
    for (final c in _idleWaiters) {
      c.complete();
    }
    _idleWaiters.clear();
  }
}
