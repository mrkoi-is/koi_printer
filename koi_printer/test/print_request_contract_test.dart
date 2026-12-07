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
      expect(result.bytesSent, 0);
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
  test('CON-04 label status does not transmit ESC/POS queries', () async {
    final adapter = MockPrinterAdapter(initialState: KoiConnectionState.ready);
    addTearDown(adapter.dispose);
    final status = await koiQueryHardwareStatus(
      adapter,
      KoiCommandProtocol.tspl,
    );
    expect(status.state, KoiPrinterHardwareState.unsupported);
    expect(status.raw, isEmpty);
    await adapter.disconnect();
    final unknown = await koiQueryHardwareStatus(
      adapter,
      KoiCommandProtocol.escPos,
    );
    expect(unknown.state, KoiPrinterHardwareState.unknown);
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
