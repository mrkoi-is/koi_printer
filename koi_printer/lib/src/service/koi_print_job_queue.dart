import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:koi_printer/src/config/koi_print_config.dart';
import 'package:koi_printer/src/koi_print_document_copies.dart';
import 'package:koi_printer/src/koi_printer_factory.dart';
import 'package:koi_printer/src/koi_template_engine.dart';
import 'package:koi_printer/src/model/koi_printer_profile.dart';
import 'package:koi_printer/src/preview/koi_zpl_label.dart';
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
    this.transfers,
    this.zplPages,
    this.diagnostics,
  );
  final KoiPrintRequest request;
  final KoiPrinterAdapter adapter;
  final int sessionId;
  final List<_PreparedTransfer> transfers;
  final List<_ZplPage> zplPages;
  final List<KoiDiagnostic> diagnostics;
  final complete = Completer<KoiPrintResult>();
  final cancelSignal = Completer<void>();
  bool cancelled = false;
  bool started = false;
}

typedef _PreparedTransfer = ({
  List<List<int>> chunks,
  List<List<int>>? finalCopyChunks,
});

typedef _ZplPage = ({
  KoiLabelDocument document,
  KoiRenderResult Function(KoiPrintDocument) render,
  String path,
  bool raw,
});

/// Preflight all documents, then serialize immutable jobs for a bound session.
class KoiPrintJobQueue {
  /// Creates a [KoiPrintJobQueue] instance.
  ///
  /// [prepareZplLabel] prepares a single expanded ZPL page before encoding.
  KoiPrintJobQueue({
    KoiPrinterAdapter? adapter,
    Future<KoiLabelDocument> Function(KoiLabelDocument) prepareZplLabel =
        koiPrepareZplLabel,
  })
    // Keep the public constructor parameter independent of the private field.
    // ignore: prefer_initializing_formals
    : _adapter = adapter,
       // The constructor also exposes the prep callback by its public name.
       // ignore: prefer_initializing_formals
       _prepareZplLabel = prepareZplLabel;

  KoiPrinterAdapter? _adapter;
  final Future<KoiLabelDocument> Function(KoiLabelDocument) _prepareZplLabel;

  /// Replacing the target invalidates work for the previous adapter.
  KoiPrinterAdapter? get adapter => _adapter;
  set adapter(KoiPrinterAdapter? value) {
    if (identical(value, _adapter)) return;
    _adapter = value;
    unawaited(clear());
    final active = _active;
    if (active != null) {
      active.cancelled = true;
      if (!active.started) {
        if (!active.cancelSignal.isCompleted) active.cancelSignal.complete();
        return;
      }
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
      final zplPages = <_ZplPage>[];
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
          if (profile != null &&
              doc.paperSize.widthDots > profile.dotsPerLine) {
            throw const FormatException(
              'Document exceeds printer printable width',
            );
          }
        }
        if (renderer != null && renderer.protocol != protocol) {
          throw const FormatException(
            'Renderer protocol disagrees with request',
          );
        }
        final compiler =
            renderer ??
            KoiPrinterFactory.createRenderer(protocol, profile: profile);
        final normalized = normalizeKoiPrintDocumentCopies(doc);
        final cut = _resolveCut(
          normalized,
          compiler,
          profile,
          options.cutBehavior,
          userCutBehavior,
          diagnostics,
        );
        final prepared = cut == null ? normalized : _withoutCut(normalized);
        final rawLabel =
            prepared is KoiLabelDocument &&
            koiHasRawLabelPrint(prepared, protocol);
        if (rawLabel && cut != null && cut != KoiCutBehavior.noCut) {
          throw const FormatException(
            'A label with raw print commands must control its own cut commands',
          );
        }
        KoiRenderResult render(KoiPrintDocument page) => compiler.render(
          page,
          qrStrategy: options.qrStrategy,
          context: KoiRenderContext(
            qrStrategy: profile?.bestQrStrategy,
            dotsPerLine: protocol == KoiCommandProtocol.zpl
                ? profile?.dotsPerLine
                : null,
          ),
        );

        if (protocol == KoiCommandProtocol.zpl &&
            prepared is KoiLabelDocument) {
          final problem = _zplProfileProblem(
            prepared,
            profile,
            target.connectionType,
            raw: rawLabel,
            copies: options.copies,
            path: 'documents[$documentIndex]',
          );
          if (problem != null) {
            return _diagnosticFailure(request.jobId, problem);
          }
          final errors = const KoiZplRenderer().validate(
            prepared,
            hostText: true,
            dotsPerLine: profile?.dotsPerLine,
          );
          if (errors.any((diagnostic) => diagnostic.isError)) {
            return _diagnosticsFailure(request.jobId, [
              for (final error in errors)
                _atZplLocation('documents[$documentIndex]', error),
            ]);
          }
          zplPages.addAll([
            for (final (pageIndex, page) in koiPlanLabelPages(
              prepared,
              protocol,
              requirePrint: true,
            ).indexed)
              (
                document: page,
                render: render,
                path: 'documents[$documentIndex].pages[$pageIndex]',
                raw: rawLabel,
              ),
          ]);
          continue;
        }

        final pages = prepared is KoiLabelDocument
            ? koiPlanLabelPages(prepared, protocol, requirePrint: true)
            : [prepared];
        for (var pageIndex = 0; pageIndex < pages.length; pageIndex++) {
          final page = pages[pageIndex];
          final cutAtEnd =
              cut == KoiCutBehavior.cutAtEnd &&
              documentIndex == request.documents.length - 1 &&
              pageIndex == pages.length - 1;
          final cutEveryPass =
              cut == KoiCutBehavior.cutPerCopy ||
              cutAtEnd && options.copies == 1;
          final output = render(cutEveryPass ? _withCut(page, protocol) : page);
          if (!output.isValid) {
            return _validationFailure(request.jobId, output);
          }
          diagnostics.addAll(output.diagnostics);
          List<List<int>>? finalCopyChunks;
          if (cutAtEnd && !cutEveryPass) {
            final finalOutput = render(_withCut(page, protocol));
            if (!finalOutput.isValid) {
              return _validationFailure(request.jobId, finalOutput);
            }
            diagnostics.addAll(finalOutput.diagnostics);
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
        List.unmodifiable(zplPages),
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

  static KoiPrintFailure _validationFailure(
    String jobId,
    KoiRenderResult output,
  ) => _diagnosticsFailure(jobId, output.diagnostics);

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

  static KoiDiagnostic _atZplLocation(String path, KoiDiagnostic diagnostic) =>
      KoiDiagnostic(
        diagnostic.code,
        diagnostic.message,
        path: diagnostic.path == 'document' ? path : '$path.${diagnostic.path}',
        property: diagnostic.property,
        isError: diagnostic.isError,
      );

  static KoiDiagnostic? _zplProfileProblem(
    KoiLabelDocument document,
    KoiPrinterProfile? profile,
    KoiConnectionType connection, {
    required bool raw,
    required int copies,
    required String path,
  }) {
    if (raw && copies != 1) {
      return KoiDiagnostic(
        'unsupported',
        'A raw ZPL format controls its own quantity',
        path: path,
        property: 'copies',
      );
    }
    if (profile != null && !profile.connections.contains(connection)) {
      return KoiDiagnostic(
        'unsupported',
        'Printer profile does not support this connection for ZPL',
        path: path,
        property: 'connection',
      );
    }
    if (raw) return null;
    final setup = document.elements.firstOrNull;
    if (setup is! KoiLabelSetupElement) return null;
    if (profile != null && setup.dpi != profile.dpi) {
      return KoiDiagnostic(
        'dpiMismatch',
        'Label DPI does not match the selected printer',
        path: '$path.elements[0]',
        property: 'dpi',
      );
    }
    if (profile?.supportsQrCode == false) {
      for (final (index, element) in document.elements.indexed) {
        if (element is KoiPositionedQrCodeElement) {
          return KoiDiagnostic(
            'unsupported',
            'Printer profile does not support ZPL QR codes',
            path: '$path.elements[$index]',
            property: 'type',
          );
        }
      }
    }
    return null;
  }

  static KoiCutBehavior? _resolveCut(
    KoiPrintDocument document,
    KoiCommandRenderer renderer,
    KoiPrinterProfile? profile,
    KoiCutBehavior? requested,
    KoiCutBehavior? preference,
    List<KoiDiagnostic> diagnostics,
  ) {
    final explicit = switch (document) {
      KoiTicketDocument(:final elements) => elements.any(
        (e) => e is KoiCutElement,
      ),
      KoiLabelDocument(:final elements) => elements.any(
        (e) => e is KoiLabelCutElement,
      ),
    };
    final cut = requested ?? (explicit ? null : preference);
    final supported =
        profile?.supportsCut != false &&
        renderer.protocol != KoiCommandProtocol.zpl &&
        (renderer is! KoiCpclRenderer || renderer.allowLegacyCut);
    if (supported || cut == KoiCutBehavior.noCut) return cut;
    if (requested != null || explicit) {
      throw const FormatException(
        'Explicit cut is unsupported by the target printer or protocol',
      );
    }
    if (cut != null) {
      diagnostics.add(
        const KoiDiagnostic(
          'cutOmitted',
          'Automatic cut omitted because the target does not support it',
          property: 'cutBehavior',
          isError: false,
        ),
      );
    }
    return KoiCutBehavior.noCut;
  }

  static KoiPrintDocument _withoutCut(KoiPrintDocument document) =>
      switch (document) {
        KoiTicketDocument(:final elements) => document.copyWith(
          elements: elements.where((e) => e is! KoiCutElement).toList(),
        ),
        KoiLabelDocument(:final elements) => document.copyWith(
          elements: elements.where((e) => e is! KoiLabelCutElement).toList(),
        ),
      };

  static KoiPrintDocument _withCut(
    KoiPrintDocument document,
    KoiCommandProtocol protocol,
  ) {
    switch (document) {
      case KoiTicketDocument(:final elements):
        return document.copyWith(
          elements: [...elements, const KoiCutElement()],
        );
      case KoiLabelDocument(:final elements):
        final end = protocol == KoiCommandProtocol.cpcl
            ? elements.indexWhere((e) => e is KoiLabelPrintElement)
            : elements.length;
        final updated = [...elements]..insert(end, const KoiLabelCutElement());
        return document.copyWith(elements: updated);
    }
  }

  void _ensureBoundJob(_PendingJob job) {
    if (job.cancelled ||
        _closed ||
        !identical(job.adapter, adapter) ||
        job.adapter.sessionId != job.sessionId ||
        !job.adapter.isReady) {
      throw const KoiConnectionException(
        code: KoiConnectionErrorCode.cancelled,
        operation: 'job',
        message: 'Target session changed or job cancelled',
      );
    }
  }

  Future<List<_PreparedTransfer>?> _prepareZplTransfers(
    _PendingJob job,
    Stopwatch clock,
  ) async {
    final transfers = <_PreparedTransfer>[];
    for (final page in job.zplPages) {
      _ensureBoundJob(job);
      try {
        var prepared = page.document;
        if (!page.raw) {
          final remaining =
              job.request.options.executionTimeout - clock.elapsed;
          if (remaining <= Duration.zero) {
            throw TimeoutException('Job execution deadline');
          }
          prepared = await Future.any<KoiLabelDocument>([
            _prepareZplLabel(prepared),
            job.cancelSignal.future.then(
              (_) => throw const KoiConnectionException(
                code: KoiConnectionErrorCode.cancelled,
                operation: 'job',
                message: 'Job cancelled during label preparation',
              ),
            ),
          ]).timeout(remaining);
          _ensureBoundJob(job);
        }
        final output = page.render(prepared);
        final diagnostics = [
          for (final item in output.diagnostics)
            _atZplLocation(page.path, item),
        ];
        if (!output.isValid) {
          job.complete.complete(
            _diagnosticsFailure(job.request.jobId, diagnostics),
          );
          return null;
        }
        job.diagnostics.addAll(diagnostics);
        transfers.add((chunks: output.chunks, finalCopyChunks: null));
      } on KoiZplPreparationException catch (error) {
        _ensureBoundJob(job);
        job.complete.complete(
          _diagnosticFailure(
            job.request.jobId,
            _atZplLocation(page.path, error.diagnostic),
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
        var attempted = false;
        try {
          _ensureBoundJob(job);
          final transfers = job.zplPages.isEmpty
              ? job.transfers
              : await _prepareZplTransfers(job, clock);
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
      if (!active.started) {
        if (!active.cancelSignal.isCompleted) active.cancelSignal.complete();
        return;
      }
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
