import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:koi_printer/src/config/koi_print_config.dart';
import 'package:koi_printer/src/koi_print_document_copies.dart';
import 'package:koi_printer/src/koi_printer_factory.dart';
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';

/// 打印任务。
class KoiPrintJob {
  /// 创建一个打印任务。
  KoiPrintJob({
    required this.documents,
    required this.config,
    this.copies = 1,
    this.onComplete,
  });

  /// 待打印的文档列表 (支持多联)。
  final List<KoiPrintDocument> documents;

  /// 打印配置。
  final KoiPrintConfig config;

  /// 打印份数。
  final int copies;

  /// 完成回调。
  final void Function(KoiPrintResult result)? onComplete;
}

/// 打印任务队列 — 替代旧 Queue + Future.delayed 模式。
/// 来源: 旧 PrinterService 中的 cmds 队列 + delay 逻辑。
class KoiPrintJobQueue {
  /// 创建任务队列。
  KoiPrintJobQueue({this.adapter});

  /// 关联的适配器。
  KoiPrinterAdapter? adapter;

  final Queue<KoiPrintJob> _queue = Queue<KoiPrintJob>();
  final _idleWaiters = <Completer<void>>[];
  bool _isProcessing = false;

  /// 当前队列长度。
  int get length => _queue.length;

  /// 是否正在处理。
  bool get isProcessing => _isProcessing;

  /// Completes after the active job and all queued jobs have settled.
  ///
  /// Adapter replacement and unbinding use this barrier so an active print
  /// cannot continue on a disposed connection or split across two adapters.
  Future<void> waitUntilIdle() {
    if (!_isProcessing && _queue.isEmpty) return Future<void>.value();
    final completer = Completer<void>();
    _idleWaiters.add(completer);
    return completer.future;
  }

  /// 入队一个打印任务。
  Future<KoiPrintResult> enqueue(KoiPrintJob job) async {
    final completer = Completer<KoiPrintResult>();

    _queue.add(
      KoiPrintJob(
        documents: job.documents,
        config: job.config,
        copies: job.copies,
        onComplete: (result) {
          try {
            job.onComplete?.call(result);
          } on Object catch (error) {
            debugPrint('KoiPrintJobQueue: completion callback error: $error');
          } finally {
            if (!completer.isCompleted) completer.complete(result);
          }
        },
      ),
    );

    if (!_isProcessing) {
      unawaited(_processQueue());
    }

    return completer.future;
  }

  /// 处理队列中的任务。
  Future<void> _processQueue() async {
    _isProcessing = true;

    try {
      while (_queue.isNotEmpty) {
        final job = _queue.removeFirst();
        final result = await _executeJob(job);
        _notifyCompletion(job, result);

        // 仅在后续还有任务时才延迟, 避免最后一个任务产生孤儿定时器。
        if (_queue.isNotEmpty) {
          final delay = _delayForProfile(job.config.delayProfile);
          if (delay > Duration.zero) {
            await Future<void>.delayed(delay);
          }
        }
      }
    } finally {
      _isProcessing = false;
      if (_queue.isNotEmpty) {
        unawaited(_processQueue());
      } else {
        _completeIdleWaiters();
      }
    }
  }

  void _notifyCompletion(KoiPrintJob job, KoiPrintResult result) {
    try {
      job.onComplete?.call(result);
    } on Object catch (error) {
      debugPrint('KoiPrintJobQueue: completion callback error: $error');
    }
  }

  /// 执行单个打印任务。
  Future<KoiPrintResult> _executeJob(KoiPrintJob job) async {
    final currentAdapter = adapter;
    if (currentAdapter == null || !currentAdapter.isReady) {
      return const KoiPrintFailure(error: '打印机未连接');
    }

    try {
      final renderer = KoiPrinterFactory.createRenderer(
        job.config.renderer.protocol,
        qrStrategy: job.config.renderer.qrStrategy,
      );

      var totalBytes = 0;

      for (var copy = 0; copy < job.copies; copy++) {
        for (final doc in job.documents) {
          final chunks = renderer.render(normalizeKoiPrintDocumentCopies(doc));
          await currentAdapter.sendChunks(chunks);
          totalBytes += chunks.fold<int>(0, (sum, chunk) => sum + chunk.length);
        }
      }

      return KoiPrintSuccess(bytesSent: totalBytes);
    } on Object catch (e, st) {
      debugPrint('KoiPrintJobQueue: job error: $e\n$st');
      return KoiPrintFailure(error: e.toString());
    }
  }

  /// 根据延迟配置计算任务间延迟。
  /// 来源: 旧 XIIPrinterDelayConfig 的 delayed() 方法。
  Duration _delayForProfile(KoiDelayProfile profile) {
    return switch (profile) {
      KoiDelayProfile.normal => const Duration(milliseconds: 20),
      KoiDelayProfile.table2021 => const Duration(milliseconds: 200),
      KoiDelayProfile.table2018 => const Duration(milliseconds: 500),
    };
  }

  /// 清空队列。
  Future<List<KoiPrintResult>> clear() async {
    final cancelled = <KoiPrintResult>[];
    while (_queue.isNotEmpty) {
      final job = _queue.removeFirst();
      const result = KoiPrintFailure(error: '打印任务已取消');
      cancelled.add(result);
      _notifyCompletion(job, result);
    }
    _completeIdleWaiters();
    return cancelled;
  }

  void _completeIdleWaiters() {
    if (_isProcessing || _queue.isNotEmpty) return;
    final waiters = List<Completer<void>>.from(_idleWaiters);
    _idleWaiters.clear();
    for (final waiter in waiters) {
      if (!waiter.isCompleted) waiter.complete();
    }
  }
}
