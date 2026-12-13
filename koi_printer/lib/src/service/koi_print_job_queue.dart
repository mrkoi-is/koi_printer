import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:koi_printer/src/config/koi_print_config.dart';
import 'package:koi_printer/src/model/koi_printer_profile.dart';
import 'package:koi_printer/src/preview/koi_zpl_label.dart';
import 'package:koi_printer/src/service/koi_document_preflight.dart';
import 'package:koi_printer/src/service/koi_print_request.dart';
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';

/// Legacy call adapter. All jobs execute through submit().
class KoiPrintJob {
  /// Creates a [KoiPrintJob] instance.
  KoiPrintJob({
    required this.documents,
    required this.config,
    this.data = const {},
    this.copies = 1,
    this.onComplete,
  });

  /// Ordered documents preflighted together before the first write.
  final List<KoiPrintDocument> documents;

  /// Template values expanded once by the same preflight as direct requests.
  final Map<String, dynamic> data;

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
    this.transfers,
    this.labelPages,
    this.diagnostics,
  );
  final KoiPrintRequest request;
  final KoiPrinterAdapter adapter;
  final int sessionId;
  final List<_PreparedTransfer> transfers;
  final List<_LabelPage> labelPages;
  final List<KoiDiagnostic> diagnostics;
  final complete = Completer<KoiPrintResult>();
  final cancelSignal = Completer<void>();
  bool cancelled = false;
  bool started = false;
  Future<void>? _disconnecting;

  bool get ownsSession => adapter.sessionId == sessionId;

  // Cancellation, queue replacement and timeouts can race each other. They
  // share one cleanup and must never disconnect a newer session.
  Future<void> disconnectIfCurrent() {
    if (!started || !ownsSession) return Future.value();
    return _disconnecting ??= Future<void>.sync(adapter.disconnect);
  }

  Future<void> interrupt() async {
    cancelled = true;
    try {
      await disconnectIfCurrent();
    } finally {
      if (!cancelSignal.isCompleted) cancelSignal.complete();
    }
  }
}

typedef _PreparedTransfer = ({
  List<List<int>> chunks,
  List<List<int>>? finalCopyChunks,
});

typedef _LabelPage = ({
  KoiLabelDocument document,
  KoiRenderResult Function(KoiPrintDocument) render,
  PrepareLabelPage prepare,
  KoiLabelDocument Function(KoiLabelDocument)? finalCopy,
  String path,
  int transferIndex,
});

/// Preflight all documents, then serialize immutable jobs for a bound session.
class KoiPrintJobQueue {
  /// Creates a [KoiPrintJobQueue] instance.
  ///
  /// [prepareZplLabel] prepares a single expanded ZPL page before encoding.
  KoiPrintJobQueue({
    KoiPrinterAdapter? adapter,
    Future<KoiLabelDocument> Function(KoiLabelDocument)? prepareZplLabel,
  })
    // Keep the public constructor parameter independent of the private field.
    // ignore: prefer_initializing_formals
    : _adapter = adapter,
       // The constructor also exposes the prep callback by its public name.
       // ignore: prefer_initializing_formals
       _prepareZplLabel = prepareZplLabel;

  KoiPrinterAdapter? _adapter;
  final PrepareLabelPage? _prepareZplLabel;

  /// Replacing the target invalidates work for the previous adapter.
  KoiPrinterAdapter? get adapter => _adapter;
  set adapter(KoiPrinterAdapter? value) {
    if (identical(value, _adapter)) return;
    _adapter = value;
    unawaited(clear());
    final active = _active;
    if (active != null) {
      unawaited(active.interrupt().catchError((Object _) {}));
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
    final config = job.config;
    final explicitCut = config.hasExplicitCutBehavior;
    final result = await submit(
      KoiPrintRequest(
        documents: job.documents,
        data: job.data,
        options: KoiPrintOptions(
          copies: job.copies,
          protocol: config.renderer.protocol,
          qrStrategy: config.renderer.qrStrategy,
          // Legacy configs always provide a receipt default, including for
          // labels. Labels continue to use their document's media setup.
          paperSize: job.documents.firstOrNull is KoiTicketDocument
              ? config.paperSize
              : null,
          cutBehavior: explicitCut ? config.cutBehavior : null,
        ),
      ),
      profile: profile,
      userCutBehavior: explicitCut ? null : config.cutBehavior,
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
    if (request.expectedProfileId != null &&
        request.expectedProfileId != profile?.id) {
      return _diagnosticFailure(
        request.jobId,
        const KoiDiagnostic(
          'profileMismatch',
          'Selected printer profile differs from the preview profile',
          property: 'expectedProfileId',
        ),
      );
    }
    if (_closed || target == null || !target.isReady) {
      return KoiPrintFailure(
        error: '打印机未连接或尚未就绪',
        errorCode: 'disconnected',
        jobId: request.jobId,
      );
    }
    final sessionId = target.sessionId;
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
      final transfers = <_PreparedTransfer>[];
      final labelPages = <_LabelPage>[];
      final diagnostics = <KoiDiagnostic>[];
      for (final (documentIndex, source) in request.documents.indexed) {
        final plan = planKoiDocument(
          source,
          data: request.data,
          options: options,
          profile: profile,
          index: documentIndex,
          connection: () => target.connectionType,
          renderer: renderer,
          userCutBehavior: userCutBehavior,
          prepareZplLabel: _prepareZplLabel,
        );
        diagnostics.addAll(plan.diagnostics);
        final protocol = plan.protocol;
        final cut = plan.cut;
        final pages = plan.pages;
        final render = plan.render;
        for (final (pageIndex, page) in pages.indexed) {
          final cutAtEnd =
              cut == KoiCutBehavior.cutAtEnd &&
              documentIndex == request.documents.length - 1 &&
              pageIndex == pages.length - 1;
          final cutEveryPass =
              cut == KoiCutBehavior.cutPerCopy ||
              cutAtEnd && options.copies == 1;
          KoiPrintDocument withCut(KoiPrintDocument document) =>
              _withCut(document, protocol, profile?.escPosCapabilities);
          final printablePage = cutEveryPass ? withCut(page) : page;
          final pagePath = plan.pagePath(pageIndex);
          final prepare = printablePage is KoiLabelDocument
              ? plan.preparationFor(printablePage)
              : null;
          if (printablePage is KoiLabelDocument && prepare != null) {
            labelPages.add((
              document: printablePage,
              render: render,
              prepare: prepare,
              finalCopy: cutAtEnd && !cutEveryPass
                  ? (label) => withCut(label) as KoiLabelDocument
                  : null,
              path: pagePath,
              transferIndex: transfers.length + labelPages.length,
            ));
            continue;
          }

          List<KoiDiagnostic> located(KoiRenderResult output) => [
            for (final item in output.diagnostics)
              atPrintLocation(pagePath, item),
          ];
          final output = render(printablePage);
          if (!output.isValid) {
            return _diagnosticsFailure(request.jobId, located(output));
          }
          diagnostics.addAll(located(output));
          List<List<int>>? finalCopyChunks;
          if (cutAtEnd && !cutEveryPass) {
            final finalOutput = render(withCut(page));
            if (!finalOutput.isValid) {
              return _diagnosticsFailure(request.jobId, located(finalOutput));
            }
            diagnostics.addAll(located(finalOutput));
            finalCopyChunks = finalOutput.chunks;
          }
          transfers.add((
            chunks: output.chunks,
            finalCopyChunks: finalCopyChunks,
          ));
        }
      }
      final pending = _PendingJob(
        request,
        target,
        sessionId,
        List.unmodifiable(transfers),
        List.unmodifiable(labelPages),
        diagnostics,
      );
      _queue.add(pending);
      if (!_processing) unawaited(_process());
      return await pending.complete.future;
    } on KoiPreflightException catch (error) {
      return KoiPrintFailure(
        error: error.diagnostics.join('\n'),
        errorCode: error.code,
        jobId: request.jobId,
        diagnostics: error.diagnostics,
      );
    } on Object catch (error) {
      return KoiPrintFailure(
        error: error.toString(),
        errorCode: 'validation',
        jobId: request.jobId,
      );
    }
  }

  static KoiPrintFailure _diagnosticsFailure(
    String jobId,
    List<KoiDiagnostic> diagnostics,
  ) => KoiPrintFailure(
    error: diagnostics.join('\n'),
    errorCode: 'validation',
    jobId: jobId,
    diagnostics: diagnostics,
  );

  static KoiPrintFailure _diagnosticFailure(
    String jobId,
    KoiDiagnostic error,
  ) => _diagnosticsFailure(jobId, [error]);

  static KoiPrintDocument _withCut(
    KoiPrintDocument document,
    KoiCommandProtocol protocol,
    KoiEscPosCapabilities? capabilities,
  ) {
    switch (document) {
      case KoiTicketDocument(:final elements):
        final modes = capabilities?.cutModes;
        return document.copyWith(
          elements: [
            ...elements,
            KoiCutElement(
              mode: modes?.contains(KoiCutMode.full) == false
                  ? KoiCutMode.partial
                  : KoiCutMode.full,
              feedLines: capabilities?.cutFeedLines ?? 6,
            ),
          ],
        );
      case KoiLabelDocument(:final elements):
        final end = protocol == KoiCommandProtocol.cpcl
            ? elements.indexWhere((e) => e is KoiLabelPrintElement)
            : elements.length;
        final updated = [...elements]..insert(end, const KoiLabelCutElement());
        return document.copyWith(elements: updated);
    }
  }

  bool _isBound(_PendingJob job) =>
      !job.cancelled &&
      !_closed &&
      identical(job.adapter, adapter) &&
      job.ownsSession &&
      job.adapter.isReady;

  void _ensureBoundJob(_PendingJob job) {
    if (!_isBound(job)) {
      throw const KoiConnectionException(
        code: KoiConnectionErrorCode.cancelled,
        operation: 'job',
        message: 'Target session changed or job cancelled',
      );
    }
  }

  Future<List<_PreparedTransfer>?> _prepareLabelTransfers(
    _PendingJob job,
    Stopwatch clock,
  ) async {
    final transfers = [...job.transfers];
    for (final page in job.labelPages) {
      _ensureBoundJob(job);
      try {
        var prepared = page.document;
        final remaining = job.request.options.executionTimeout - clock.elapsed;
        if (remaining <= Duration.zero) {
          throw TimeoutException('Job execution deadline');
        }
        prepared = await Future.any<KoiLabelDocument>([
          page.prepare(prepared),
          job.cancelSignal.future.then(
            (_) => throw const KoiConnectionException(
              code: KoiConnectionErrorCode.cancelled,
              operation: 'job',
              message: 'Job cancelled during label preparation',
            ),
          ),
        ]).timeout(remaining);
        _ensureBoundJob(job);
        final output = page.render(prepared);
        final diagnostics = [
          for (final item in output.diagnostics)
            atPrintLocation(page.path, item),
        ];
        if (!output.isValid) {
          job.complete.complete(
            _diagnosticsFailure(job.request.jobId, diagnostics),
          );
          return null;
        }
        job.diagnostics.addAll(diagnostics);
        List<List<int>>? finalCopyChunks;
        if (page.finalCopy case final finalCopy?) {
          final result = page.render(finalCopy(prepared));
          final finalDiagnostics = [
            for (final item in result.diagnostics)
              atPrintLocation(page.path, item),
          ];
          if (!result.isValid) {
            job.complete.complete(
              _diagnosticsFailure(job.request.jobId, finalDiagnostics),
            );
            return null;
          }
          job.diagnostics.addAll(finalDiagnostics);
          finalCopyChunks = result.chunks;
        }
        transfers.insert(page.transferIndex, (
          chunks: output.chunks,
          finalCopyChunks: finalCopyChunks,
        ));
      } on KoiZplPreparationException catch (error) {
        _ensureBoundJob(job);
        job.complete.complete(
          _diagnosticFailure(
            job.request.jobId,
            atPrintLocation(page.path, error.diagnostic),
          ),
        );
        return null;
      } on FormatException catch (error) {
        _ensureBoundJob(job);
        job.complete.complete(
          _diagnosticFailure(
            job.request.jobId,
            KoiDiagnostic('encoding', error.message, path: page.path),
          ),
        );
        return null;
      }
    }
    return transfers;
  }

  Future<void> _process() async {
    _processing = true;
    try {
      while (_queue.isNotEmpty) {
        final job = _queue.removeFirst();
        _active = job;
        final clock = Stopwatch()..start();
        var sent = 0;
        var inFlightBytes = 0;
        var attempted = false;
        void notifyProgress(int bytes) {
          try {
            job.request.onTransferProgress?.call(bytes);
          } on Object catch (error) {
            debugPrint('KoiPrintJobQueue progress callback failed: $error');
          }
        }

        try {
          _ensureBoundJob(job);
          final transfers = job.labelPages.isEmpty
              ? job.transfers
              : await _prepareLabelTransfers(job, clock);
          if (transfers == null) continue;
          for (var copy = 0; copy < job.request.options.copies; copy++) {
            _ensureBoundJob(job);
            final lastCopy = copy == job.request.options.copies - 1;
            for (final transfer in transfers) {
              final document = lastCopy
                  ? transfer.finalCopyChunks ?? transfer.chunks
                  : transfer.chunks;
              _ensureBoundJob(job);
              final remaining =
                  job.request.options.executionTimeout - clock.elapsed;
              if (remaining <= Duration.zero) {
                throw TimeoutException('Job execution deadline');
              }
              job.started = true;
              attempted = true;
              await _sendDocument(job, document, remaining, (count) {
                if (count <= inFlightBytes) return;
                inFlightBytes = count;
                notifyProgress(sent + count);
              });
              final lastReported = sent + inFlightBytes;
              inFlightBytes = 0;
              sent += document.fold<int>(0, (s, c) => s + c.length);
              if (sent > lastReported) notifyProgress(sent);
              if (job.cancelled) {
                throw const KoiConnectionException(
                  code: KoiConnectionErrorCode.cancelled,
                  operation: 'job',
                  message: 'Job cancelled during transfer',
                );
              }
            }
          }
          final deviceConfirmed = await _confirmJob(job, clock);
          if (job.cancelled) {
            throw const KoiConnectionException(
              code: KoiConnectionErrorCode.cancelled,
              operation: 'job',
              message: 'Job cancelled while awaiting confirmation',
            );
          }
          job.complete.complete(
            KoiPrintSuccess(
              bytesSent: sent,
              jobId: job.request.jobId,
              diagnostics: job.diagnostics,
              // A different session cannot vouch for the transferred bytes.
              deviceConfirmed: deviceConfirmed && _isBound(job),
            ),
          );
        } on Object catch (error) {
          final cancelled =
              job.cancelled ||
              error is KoiConnectionException &&
                  error.code == KoiConnectionErrorCode.cancelled;
          final reported = error is KoiConnectionException
              ? error.bytesSent
              : 0;
          job.complete.complete(
            KoiPrintFailure(
              error: error.toString(),
              errorCode: cancelled ? 'cancelled' : 'transport',
              jobId: job.request.jobId,
              bytesSent:
                  sent + (reported > inFlightBytes ? reported : inFlightBytes),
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

  Future<void> _sendDocument(
    _PendingJob job,
    List<List<int>> document,
    Duration remaining,
    void Function(int) progress,
  ) async {
    // Each document owns its callback lifetime. A late notification from
    // document A must not be counted as part of document B.
    var accepting = true;
    final target = job.adapter;
    try {
      final sending = target is KoiProgressPrinterAdapter
          ? target.sendChunksWithProgress(document, (count) {
              if (accepting) progress(count);
            })
          : target.sendChunks(document);
      await Future.any<void>([
        sending,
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
          unawaited(job.disconnectIfCurrent().catchError((Object _) {}));
          throw TimeoutException('Job execution deadline');
        },
      );
    } finally {
      accepting = false;
    }
  }

  Future<bool> _confirmJob(_PendingJob job, Stopwatch clock) async {
    final adapter = job.adapter;
    if (adapter is! KoiDeviceReceiptPrinterAdapter || !_isBound(job)) {
      return false;
    }
    final remaining = job.request.options.executionTimeout - clock.elapsed;
    if (remaining <= Duration.zero) return false;
    try {
      return await Future.any<bool>([
        adapter.confirmPrintJob(job.request.jobId, timeout: remaining),
        job.cancelSignal.future.then((_) => false),
      ]).timeout(remaining, onTimeout: () => false);
    } on Object {
      return false;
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
      await active.interrupt();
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
