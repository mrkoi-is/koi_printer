import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

import 'mock_printer_adapter.dart';

void main() {
  test(
    'plain template values cannot inject cutter bytes into a no-cut job',
    () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final queue = KoiPrintJobQueue(adapter: adapter);
      addTearDown(adapter.dispose);
      addTearDown(queue.close);
      final result = await queue.submit(
        KoiPrintRequest(
          documents: [
            const KoiTicketDocument(elements: [KoiTextElement(text: 'first')]),
            const KoiTicketDocument(
              elements: [KoiTextElement(text: '{{note}}')],
            ),
          ],
          data: const {'note': '\x1dV0'},
          options: const KoiPrintOptions(cutBehavior: KoiCutBehavior.noCut),
        ),
      );
      expect(result.diagnostics.single.code, 'invalidText');
      expect(result.diagnostics.single.path, 'documents[1].elements[0]');
      expect(result.bytesSent, 0);
      expect(adapter.sentChunks, isEmpty);
    },
  );
  test(
    'A1-05 second receipt QR diagnostics keep the document location',
    () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final queue = KoiPrintJobQueue(adapter: adapter);
      addTearDown(adapter.dispose);
      addTearDown(queue.close);
      final result = await queue.submit(
        KoiPrintRequest(
          documents: const [
            KoiTicketDocument(
              elements: [KoiTextElement(text: 'Valid receipt')],
            ),
            KoiTicketDocument(elements: [KoiQrCodeElement(data: '')]),
          ],
        ),
      );
      final diagnostic = result.diagnostics.single;
      expect(diagnostic.code, 'invalidQr');
      expect(diagnostic.path, 'documents[1].elements[0]');
      expect(result.bytesSent, 0);
      expect(adapter.sentChunks, isEmpty);
    },
  );
  test(
    'A1-03 label paper overrides fail before SDK or remote writes',
    () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final queue = KoiPrintJobQueue(adapter: adapter);
      addTearDown(adapter.dispose);
      addTearDown(queue.close);
      const label = KoiLabelDocument(
        elements: [
          KoiLabelSetupElement(widthMm: 80, heightMm: 50),
          KoiPositionedTextElement(x: 12, y: 12, text: 'FIRST'),
        ],
      );
      const manifest = KoiTemplateManifest(
        id: 'label',
        name: 'Label',
        document: label,
      );
      final receiver = KoiRemotePrintController(
        submit: queue.submit,
        cancel: queue.cancel,
      );
      for (final protocol in [
        KoiCommandProtocol.tspl,
        KoiCommandProtocol.cpcl,
        KoiCommandProtocol.zpl,
      ]) {
        final direct = await queue.submit(
          KoiPrintRequest(
            documents: [label],
            options: KoiPrintOptions(
              protocol: protocol,
              paperSize: KoiPaperSize.mm58,
            ),
          ),
        );
        expect(direct, isA<KoiPrintFailure>());
        expect(direct.bytesSent, isZero);
        final diagnostic = direct.diagnostics.single;
        expect(diagnostic.code, 'unsupported');
        expect(diagnostic.property, 'paperSize');
        expect(diagnostic.path, 'documents[0].elements[0]');
        final replies = <Map<String, dynamic>>[];
        await receiver.handle({
          'protocolVersion': 1,
          'type': 'print',
          'requestId': protocol.name,
          'manifest': manifest.toJson(),
          'options': {
            'protocol': protocol.name,
            'paperSize': {'widthMm': 58, 'widthDots': 384, 'dpi': 203},
          },
        }, replies.add);
        expect(replies.last['status'], 'failed');
        expect(replies.last['bytesSent'], isZero);
        final remote = (replies.last['diagnostics'] as List)
            .cast<Map<String, dynamic>>()
            .single;
        expect(remote['code'], diagnostic.code);
        expect(remote['path'], diagnostic.path);
        expect(remote['property'], diagnostic.property);
      }
      expect(adapter.sentChunks, isEmpty);
    },
  );
  test(
    'job types cannot mix; service submit keeps its configured protocol',
    () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final queue = KoiPrintJobQueue(adapter: adapter);
      const ticket = KoiTicketDocument(elements: [KoiTextElement(text: 'A')]);
      const label = KoiLabelDocument(
        elements: [
          KoiLabelSetupElement(widthMm: 40, heightMm: 30),
          KoiLabelPrintElement(),
        ],
      );
      final mixed = await queue.submit(
        KoiPrintRequest(documents: [ticket, label]),
      );
      expect(mixed.status, 'failed');
      expect(mixed.diagnostics.single.code, 'protocolMismatch');
      final wrongType = await queue.submit(
        KoiPrintRequest(
          documents: [label],
          options: const KoiPrintOptions(protocol: KoiCommandProtocol.escPos),
        ),
        renderer: _UncheckedRenderer([
          [1],
        ]),
      );
      expect(wrongType.status, 'failed');
      expect(adapter.sentChunks, isEmpty);
      await queue.close();
      final service = KoiPrinterService(
        protocol: KoiCommandProtocol.cpcl,
        connectionType: KoiConnectionType.ble,
        adapter: adapter,
      );
      final result = await service.submit(KoiPrintRequest(documents: [label]));
      expect(result.status, 'transferred');
      expect(
        String.fromCharCodes(adapter.sentChunks.single.first),
        startsWith('! 0 200 200'),
      );
      await service.dispose();
    },
  );
  test(
    'custom renderers cannot turn empty or out-of-range bytes into success',
    () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final queue = KoiPrintJobQueue(adapter: adapter);
      for (final chunks in <List<List<int>>>[
        [],
        [[]],
        [
          [256],
        ],
      ]) {
        final result = await queue.submit(
          KoiPrintRequest(
            documents: [
              const KoiTicketDocument(elements: [KoiTextElement(text: 'A')]),
            ],
          ),
          renderer: _UncheckedRenderer(chunks),
        );
        expect(result.status, 'failed');
        expect(result.bytesSent, 0);
        expect(result.diagnostics, isNotEmpty);
        expect(adapter.sentChunks, isEmpty);
      }
      await queue.close();
      await adapter.dispose();
    },
  );
  test(
    'partial progress from a transport is preserved in the job result',
    () async {
      final adapter = _PartialAdapter();
      addTearDown(adapter.dispose);
      final result = await KoiPrintJobQueue(adapter: adapter).submit(
        KoiPrintRequest(
          documents: [
            const KoiTicketDocument(elements: [KoiTextElement(text: 'A')]),
          ],
        ),
      );
      expect(result.status, 'failed');
      expect(result.bytesSent, 7);
      expect(result.mayHavePrinted, isTrue);
      expect((result as KoiPrintFailure).isRetryable, isFalse);
    },
  );

  const doc = KoiTicketDocument(elements: [KoiTextElement(text: 'A')]);
  test(
    'replacing a queue target cancels active and waiting old jobs',
    () async {
      final started = Completer<void>();
      final gate = Completer<void>();
      final old = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
        sendGate: gate,
        onSendStarted: (_) {
          if (!started.isCompleted) started.complete();
        },
      );
      final replacement = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final queue = KoiPrintJobQueue(adapter: old);
      final active = queue.submit(KoiPrintRequest(documents: [doc]));
      final waiting = queue.submit(KoiPrintRequest(documents: [doc]));
      await started.future;
      queue.adapter = replacement;
      expect(
        (await active.timeout(const Duration(seconds: 1))).status,
        'cancelled',
      );
      expect((await waiting).status, 'cancelled');
      expect(replacement.sentChunks, isEmpty);
      final fresh = await queue.submit(KoiPrintRequest(documents: [doc]));
      expect(fresh.status, 'transferred');
      expect(replacement.sentChunks.length, 1);
      gate.complete();
      await Future<void>.delayed(Duration.zero);
      await queue.close();
      await old.dispose();
      await replacement.dispose();
    },
  );
  test('SDK-03 all documents validate before first transmission', () async {
    final adapter = MockPrinterAdapter(initialState: KoiConnectionState.ready);
    addTearDown(adapter.dispose);
    final queue = KoiPrintJobQueue(adapter: adapter);
    final result = await queue.submit(
      KoiPrintRequest(
        documents: [
          doc,
          const KoiLabelDocument(elements: []),
        ],
        options: const KoiPrintOptions(protocol: KoiCommandProtocol.escPos),
      ),
    );
    expect(result, isA<KoiPrintFailure>());
    expect(result.diagnostics, isNotEmpty);
    expect(adapter.sentChunks, isEmpty);
  });
  test('SDK-07 profile defaults apply only when paper is not '
      'explicit; hardware limits constrain overrides', () async {
    final adapter = MockPrinterAdapter(initialState: KoiConnectionState.ready);
    addTearDown(adapter.dispose);
    final queue = KoiPrintJobQueue(adapter: adapter);
    const profile = KoiPrinterProfile(
      id: '58',
      name: '58',
      vendor: 'test',
      protocols: [KoiCommandProtocol.escPos],
      connections: [KoiConnectionType.ble],
      dotsPerLine: 384,
      paperWidthMm: 58,
      maxMtu: 64,
      supportsCut: false,
    );
    final result = await queue.submit(
      KoiPrintRequest(documents: [doc]),
      profile: profile,
    );
    expect(result, isA<KoiPrintSuccess>());
    final invalid = await queue.submit(
      KoiPrintRequest(documents: [doc.copyWith(paperSize: KoiPaperSize.mm80)]),
      profile: profile,
    );
    expect(invalid, isA<KoiPrintFailure>());
    final explicitCut = await queue.submit(
      KoiPrintRequest(
        documents: [
          doc.copyWith(elements: [const KoiCutElement()]),
        ],
      ),
      profile: profile,
    );
    expect(explicitCut, isA<KoiPrintFailure>());
    final config = koiResolveConnectionConfig(
      const KoiBleConnectionConfig(
        deviceName: '58',
        deviceId: 'test',
        mtu: 247,
      ),
      profile,
    ) as KoiBleConnectionConfig;
    expect(config.mtu, 64);
  });
  test('SDK-03 deadline bounds a blocked custom adapter and marks '
      'uncertain transmission', () async {
    final gate = Completer<void>();
    final adapter = MockPrinterAdapter(
      initialState: KoiConnectionState.ready,
      sendGate: gate,
    );
    addTearDown(adapter.dispose);
    final queue = KoiPrintJobQueue(adapter: adapter);
    final result = await queue.submit(
      KoiPrintRequest(
        documents: [doc],
        options: const KoiPrintOptions(
          executionTimeout: Duration(milliseconds: 20),
        ),
      ),
    );
    expect(result.status, 'failed');
    expect(result.mayHavePrinted, isTrue);
    expect((result as KoiPrintFailure).isRetryable, isFalse);
    gate.complete();
    await Future<void>.delayed(Duration.zero);
  });
  test('CON-04 TSPL status does not interpret an ESC/POS reply', () async {
    final adapter = MockPrinterAdapter(initialState: KoiConnectionState.ready);
    addTearDown(adapter.dispose);
    final status = await koiQueryHardwareStatus(
      adapter,
      KoiCommandProtocol.tspl,
    );
    expect(status.state, KoiPrinterHardwareState.unknown);
    expect(status.raw, [0x12]);
    await adapter.disconnect();
    final unknown = await koiQueryHardwareStatus(
      adapter,
      KoiCommandProtocol.escPos,
    );
    expect(unknown.state, KoiPrinterHardwareState.unknown);
  });

  test(
    'queue exposes transport bytes and job-correlated device evidence',
    () async {
      final adapter = _ReportingAdapter();
      addTearDown(adapter.dispose);
      final queue = KoiPrintJobQueue(adapter: adapter);
      addTearDown(queue.close);
      final progress = <int>[];
      final result = await queue.submit(
        KoiPrintRequest(
          jobId: 'proof-123',
          documents: const [
            KoiTicketDocument(elements: [KoiTextElement(text: 'Label')]),
          ],
          onTransferProgress: progress.add,
        ),
      );
      expect(result, isA<KoiPrintSuccess>());
      expect((result as KoiPrintSuccess).deviceConfirmed, true);
      expect(adapter.confirmedJobId, 'proof-123');
      expect(progress, [2, result.bytesSent]);
    },
  );

  for (final duringConfirmation in [false, true]) {
    test(
      'new session cannot confirm earlier job (waiting: $duringConfirmation)',
      () async {
        final adapter = _ReportingAdapter();
        final queue = KoiPrintJobQueue(adapter: adapter);
        addTearDown(adapter.dispose);
        addTearDown(queue.close);
        if (duringConfirmation) adapter.confirmGate = Completer<bool>();
        final future = queue.submit(
          KoiPrintRequest(
            jobId: 'changing-session',
            documents: const [
              KoiTicketDocument(elements: [KoiTextElement(text: 'Label')]),
            ],
            onTransferProgress: (bytes) {
              if (!duringConfirmation && bytes > 2) adapter.generation++;
            },
          ),
        );
        if (duringConfirmation) {
          await adapter.confirmStarted.future;
          adapter.generation++;
          adapter.confirmGate!.complete(true);
        }
        final result = await future as KoiPrintSuccess;
        expect(result.bytesSent, greaterThan(2));
        expect(result.deviceConfirmed, isFalse);
        expect(
          adapter.confirmedJobId,
          duringConfirmation ? 'changing-session' : null,
        );
        expect(adapter.sendCallCount, 1);
      },
    );
  }

  test(
    'late progress from an earlier document cannot inflate the next',
    () async {
      final adapter = _DelayedProgressAdapter();
      final queue = KoiPrintJobQueue(adapter: adapter);
      addTearDown(adapter.dispose);
      addTearDown(queue.close);
      final progress = <int>[];
      final result = await queue.submit(
        KoiPrintRequest(
          documents: [
            KoiTicketDocument(elements: [KoiTextElement(text: 'first ' * 20)]),
            const KoiTicketDocument(elements: [KoiTextElement(text: 'x')]),
          ],
          onTransferProgress: progress.add,
        ),
      );
      expect(result, isA<KoiPrintSuccess>());
      expect(progress, [
        adapter.firstLength,
        adapter.firstLength + 1,
        result.bytesSent,
      ]);
    },
  );

  for (final action in ['timeout', 'cancel', 'replace']) {
    test('$action for an old job leaves the new session connected', () async {
      final pending = Completer<void>();
      final started = Completer<void>();
      final adapter = _ReportingAdapter(pending: pending);
      final queue = KoiPrintJobQueue(adapter: adapter);
      addTearDown(adapter.dispose);
      addTearDown(queue.close);
      final result = queue.submit(
        KoiPrintRequest(
          jobId: 'old',
          documents: const [
            KoiTicketDocument(elements: [KoiTextElement(text: 'Label')]),
          ],
          onTransferProgress: (_) => started.complete(),
          options: const KoiPrintOptions(
            executionTimeout: Duration(milliseconds: 100),
          ),
        ),
      );
      await started.future;
      adapter.generation++;
      if (action == 'cancel') await queue.cancel('old');
      if (action == 'replace') queue.adapter = null;
      final failed = await result;
      expect(failed, isA<KoiPrintFailure>());
      expect(failed.bytesSent, 2);
      pending.complete();
      expect(adapter.disconnects, 0);
    });
  }

  test('queue preserves observed bytes when a transfer times out', () async {
    final gate = Completer<void>();
    final adapter = _ReportingAdapter(pending: gate);
    addTearDown(adapter.dispose);
    final queue = KoiPrintJobQueue(adapter: adapter);
    addTearDown(queue.close);
    final progress = <int>[];
    final result = await queue.submit(
      KoiPrintRequest(
        documents: const [
          KoiTicketDocument(elements: [KoiTextElement(text: 'Label')]),
        ],
        onTransferProgress: progress.add,
        options: const KoiPrintOptions(
          executionTimeout: Duration(milliseconds: 40),
        ),
      ),
    );
    expect(result, isA<KoiPrintFailure>());
    expect(result.mayHavePrinted, true);
    expect(result.bytesSent, 2);
    expect(progress, [2]);
    expect(adapter.confirmedJobId, isNull);
    gate.complete();
  });
}

class _UncheckedRenderer implements KoiCommandRenderer {
  _UncheckedRenderer(this.chunks);
  final List<List<int>> chunks;
  @override
  KoiCommandProtocol get protocol => KoiCommandProtocol.escPos;
  @override
  KoiRenderResult render(
    KoiPrintDocument document, {
    KoiRenderContext? context,
    KoiQrRenderStrategy? qrStrategy,
    int? dotsPerLine,
  }) => KoiRenderResult(
    chunks: chunks,
    layout: const KoiLayout(widthDots: 576, dpi: 203),
  );
}

class _PartialAdapter extends MockPrinterAdapter {
  _PartialAdapter() : super(initialState: KoiConnectionState.ready);
  @override
  Future<void> sendChunks(List<List<int>> chunks) async =>
      throw const KoiConnectionException(
        code: KoiConnectionErrorCode.timeout,
        operation: 'write',
        message: 'partial',
        bytesSent: 7,
        mayHavePrinted: true,
      );
}

class _DelayedProgressAdapter extends MockPrinterAdapter
    implements KoiProgressPrinterAdapter {
  _DelayedProgressAdapter() : super(initialState: KoiConnectionState.ready);
  void Function(int)? previous;
  late final int firstLength;

  @override
  Future<void> sendChunksWithProgress(
    List<List<int>> chunks,
    void Function(int bytesSent) onProgress,
  ) async {
    if (previous == null) {
      firstLength = chunks.expand((chunk) => chunk).length;
      previous = onProgress;
    } else {
      previous!(firstLength);
      onProgress(1);
    }
    await super.sendChunks(chunks);
  }
}

class _ReportingAdapter extends MockPrinterAdapter
    implements KoiProgressPrinterAdapter, KoiDeviceReceiptPrinterAdapter {
  _ReportingAdapter({this.pending})
    : super(initialState: KoiConnectionState.ready);

  final Completer<void>? pending;
  String? confirmedJobId;
  int generation = 0;
  int disconnects = 0;

  @override
  Future<void> disconnect() {
    disconnects++;
    return super.disconnect();
  }

  final confirmStarted = Completer<void>();
  Completer<bool>? confirmGate;

  @override
  int get sessionId => generation;

  @override
  Future<void> sendChunksWithProgress(
    List<List<int>> chunks,
    void Function(int bytesSent) onProgress,
  ) async {
    onProgress(2);
    if (pending != null) {
      await pending!.future;
    } else {
      await super.sendChunks(chunks);
    }
  }

  @override
  Future<bool> confirmPrintJob(
    String jobId, {
    required Duration timeout,
  }) async {
    confirmedJobId = jobId;
    confirmStarted.complete();
    if (confirmGate != null) return confirmGate!.future;
    return true;
  }
}
