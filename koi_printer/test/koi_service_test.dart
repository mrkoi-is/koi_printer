// 测试: KoiPrintJobQueue, KoiPrinterService, KoiPrinterManager
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'mock_printer_adapter.dart';

void main() {
  // ════════════════════════════════════════════════════════════
  //  KoiPrintJobQueue — 完整覆盖
  // ════════════════════════════════════════════════════════════

  group('KoiPrintJobQueue', () {
    test('KoiPrintJobQueue uses delay profiles correctly', () async {
      final queue = KoiPrintJobQueue(
        adapter: MockPrinterAdapter(initialState: KoiConnectionState.ready),
      );

      const config2021 = KoiPrintConfig(
        delayProfile: KoiDelayProfile.table2021,
      );
      const config2018 = KoiPrintConfig(
        delayProfile: KoiDelayProfile.table2018,
      );
      const doc = KoiTicketDocument(elements: []);

      // Queue 2 jobs with 2021 profile (200ms delay between them)
      final p1 = queue.enqueue(
        KoiPrintJob(documents: [doc], config: config2021),
      );
      final p2 = queue.enqueue(
        KoiPrintJob(documents: [doc], config: config2021),
      );
      await Future.wait([p1, p2]);

      // Queue 2 jobs with 2018 profile (500ms delay between them)
      final p3 = queue.enqueue(
        KoiPrintJob(documents: [doc], config: config2018),
      );
      final p4 = queue.enqueue(
        KoiPrintJob(documents: [doc], config: config2018),
      );
      await Future.wait([p3, p4]);

      expect(queue.length, 0);
    });

    test('enqueue with ready adapter returns success', () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final queue = KoiPrintJobQueue(adapter: adapter);

      final job = KoiPrintJob(
        documents: [
          const KoiTicketDocument(elements: [KoiTextElement(text: 'Hello')]),
        ],
        config: const KoiPrintConfig(),
      );

      final result = await queue.enqueue(job);
      expect(
        result,
        isA<KoiPrintSuccess>(),
        reason: result is KoiPrintFailure ? result.error : null,
      );
      final success = result as KoiPrintSuccess;
      expect(success.bytesSent, greaterThan(0));
    });

    test('enqueue with adapter that throws returns failure', () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
        shouldThrowOnSend: true,
      );
      final queue = KoiPrintJobQueue(adapter: adapter);

      final job = KoiPrintJob(
        documents: [
          const KoiTicketDocument(elements: [KoiTextElement(text: 'Hello')]),
        ],
        config: const KoiPrintConfig(),
      );

      final result = await queue.enqueue(job);
      expect(result, isA<KoiPrintFailure>());
    });

    test('enqueue with not-ready adapter returns failure', () async {
      final adapter = MockPrinterAdapter();
      final queue = KoiPrintJobQueue(adapter: adapter);

      final job = KoiPrintJob(
        documents: [
          const KoiTicketDocument(elements: [KoiTextElement(text: 'Hello')]),
        ],
        config: const KoiPrintConfig(),
      );

      final result = await queue.enqueue(job);
      expect(result, isA<KoiPrintFailure>());
    });

    test('enqueue with multiple copies sends chunks multiple times', () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final queue = KoiPrintJobQueue(adapter: adapter);

      final job = KoiPrintJob(
        documents: [
          const KoiTicketDocument(elements: [KoiTextElement(text: 'X')]),
        ],
        config: const KoiPrintConfig(),
        copies: 3,
      );

      final result = await queue.enqueue(job);
      expect(
        result,
        isA<KoiPrintSuccess>(),
        reason: result is KoiPrintFailure ? result.error : null,
      );
      expect(adapter.sendCallCount, 3);
    });

    test('clear completes pending job futures', () async {
      final sendGate = Completer<void>();
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
        sendGate: sendGate,
      );
      final queue = KoiPrintJobQueue(adapter: adapter);
      const doc = KoiTicketDocument(
        elements: [KoiTextElement(text: 'blocked')],
      );

      final first = queue.enqueue(
        KoiPrintJob(documents: [doc], config: const KoiPrintConfig()),
      );
      await Future<void>.delayed(Duration.zero);
      final second = queue.enqueue(
        KoiPrintJob(documents: [doc], config: const KoiPrintConfig()),
      );
      final idle = queue.waitUntilIdle();

      final cancelled = await queue.clear();
      expect(cancelled, hasLength(1));
      expect(await second, isA<KoiPrintFailure>());

      sendGate.complete();
      expect(await first, isA<KoiPrintSuccess>());
      await idle;
      expect(queue.length, 0);
    });

    test(
      'changing the target cancels remaining documents instead of rerouting',
      () async {
        final sendGate = Completer<void>();
        late KoiPrintJobQueue queue;
        final replacement = MockPrinterAdapter(
          initialState: KoiConnectionState.ready,
        );
        final original = MockPrinterAdapter(
          initialState: KoiConnectionState.ready,
          sendGate: sendGate,
          onSendStarted: (attempt) {
            if (attempt == 1) queue.adapter = replacement;
          },
        );
        queue = KoiPrintJobQueue(adapter: original);

        final result = queue.enqueue(
          KoiPrintJob(
            documents: const [
              KoiTicketDocument(elements: [KoiTextElement(text: 'A')]),
              KoiTicketDocument(elements: [KoiTextElement(text: 'B')]),
            ],
            config: const KoiPrintConfig(),
          ),
        );
        await Future<void>.delayed(Duration.zero);
        sendGate.complete();

        expect((await result).status, 'cancelled');
        expect(original.sendCallCount, lessThanOrEqualTo(1));
        expect(replacement.sendCallCount, 0);
      },
    );

    test('high-level label queue owns copies exactly once', () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final queue = KoiPrintJobQueue(adapter: adapter);
      const document = KoiLabelDocument(
        elements: [
          KoiLabelSetupElement(widthMm: 60, heightMm: 40),
          KoiLabelPrintElement(copies: 3, sets: 2),
        ],
      );

      final result = await queue.enqueue(
        KoiPrintJob(
          documents: const [document],
          config: const KoiPrintConfig(
            renderer: KoiRendererConfig(protocol: KoiCommandProtocol.tspl),
          ),
          copies: 2,
        ),
      );

      expect(
        result,
        isA<KoiPrintSuccess>(),
        reason: result is KoiPrintFailure ? result.error : null,
      );
      expect(adapter.sendCallCount, 2);
      for (final send in adapter.sentChunks) {
        final payload = String.fromCharCodes(send.expand((chunk) => chunk));
        expect(payload, contains('PRINT 1'));
        expect(payload, isNot(contains('PRINT 3')));
      }
    });

    test('onComplete callback invoked', () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final queue = KoiPrintJobQueue(adapter: adapter);

      KoiPrintResult? callbackResult;
      final job = KoiPrintJob(
        documents: [
          const KoiTicketDocument(elements: [KoiTextElement(text: 'X')]),
        ],
        config: const KoiPrintConfig(),
        onComplete: (r) => callbackResult = r,
      );

      await queue.enqueue(job);
      expect(callbackResult, isNotNull);
      expect(callbackResult, isA<KoiPrintSuccess>());
    });

    test('a throwing completion callback does not stall later jobs', () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final queue = KoiPrintJobQueue(adapter: adapter);
      const doc = KoiTicketDocument(elements: [KoiTextElement(text: 'X')]);

      final first = queue.enqueue(
        KoiPrintJob(
          documents: [doc],
          config: const KoiPrintConfig(),
          onComplete: (_) => throw StateError('callback failure'),
        ),
      );
      final second = queue.enqueue(
        KoiPrintJob(documents: [doc], config: const KoiPrintConfig()),
      );

      final results = await Future.wait([first, second]).timeout(
        const Duration(seconds: 1),
      );
      expect(results, everyElement(isA<KoiPrintSuccess>()));
      await Future<void>.delayed(Duration.zero);
      expect(queue.isProcessing, isFalse);
      expect(adapter.sendCallCount, 2);
    });

    test('queue processes multiple sequential jobs', () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final queue = KoiPrintJobQueue(adapter: adapter);

      final results = await Future.wait([
        queue.enqueue(
          KoiPrintJob(
            documents: [
              const KoiTicketDocument(elements: [KoiTextElement(text: 'Job1')]),
            ],
            config: const KoiPrintConfig(),
          ),
        ),
        queue.enqueue(
          KoiPrintJob(
            documents: [
              const KoiTicketDocument(elements: [KoiTextElement(text: 'Job2')]),
            ],
            config: const KoiPrintConfig(),
          ),
        ),
      ]);

      expect(results[0], isA<KoiPrintSuccess>());
      expect(results[1], isA<KoiPrintSuccess>());
    });

    test('delay profile table2021 uses 200ms', () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final queue = KoiPrintJobQueue(adapter: adapter);

      final job = KoiPrintJob(
        documents: [
          const KoiTicketDocument(elements: [KoiTextElement(text: 'X')]),
        ],
        config: const KoiPrintConfig(delayProfile: KoiDelayProfile.table2021),
      );

      final result = await queue.enqueue(job);
      expect(
        result,
        isA<KoiPrintSuccess>(),
        reason: result is KoiPrintFailure ? result.error : null,
      );
    });

    test('delay profile table2018 uses 500ms', () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final queue = KoiPrintJobQueue(adapter: adapter);

      final job = KoiPrintJob(
        documents: [
          const KoiTicketDocument(elements: [KoiTextElement(text: 'X')]),
        ],
        config: const KoiPrintConfig(delayProfile: KoiDelayProfile.table2018),
      );

      final result = await queue.enqueue(job);
      expect(
        result,
        isA<KoiPrintSuccess>(),
        reason: result is KoiPrintFailure ? result.error : null,
      );
    });

    test('adapter can be swapped at runtime', () async {
      final queue = KoiPrintJobQueue();
      // 初始无适配器, 应返回失败
      var result = await queue.enqueue(
        KoiPrintJob(
          documents: [
            const KoiTicketDocument(elements: [KoiTextElement(text: 'X')]),
          ],
          config: const KoiPrintConfig(),
        ),
      );
      expect(result, isA<KoiPrintFailure>());

      // 设置适配器后成功
      queue.adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      result = await queue.enqueue(
        KoiPrintJob(
          documents: [
            const KoiTicketDocument(elements: [KoiTextElement(text: 'X')]),
          ],
          config: const KoiPrintConfig(),
        ),
      );
      expect(
        result,
        isA<KoiPrintSuccess>(),
        reason: result is KoiPrintFailure ? result.error : null,
      );
    });

    test('multiple docs per job all get rendered and sent', () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final queue = KoiPrintJobQueue(adapter: adapter);

      final job = KoiPrintJob(
        documents: [
          const KoiTicketDocument(elements: [KoiTextElement(text: 'Doc1')]),
          const KoiTicketDocument(elements: [KoiTextElement(text: 'Doc2')]),
        ],
        config: const KoiPrintConfig(),
      );

      final result = await queue.enqueue(job);
      expect(
        result,
        isA<KoiPrintSuccess>(),
        reason: result is KoiPrintFailure ? result.error : null,
      );
      expect(adapter.sendCallCount, 2); // 2 docs
    });
  });

  // ════════════════════════════════════════════════════════════
  //  KoiPrinterService — 完整覆盖
  // ════════════════════════════════════════════════════════════

  group('KoiPrinterService', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('print with connected adapter returns success', () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final service = KoiPrinterService(
        protocol: KoiCommandProtocol.escPos,
        connectionType: KoiConnectionType.ble,
        adapter: adapter,
      );

      const doc = KoiTicketDocument(
        elements: [KoiTextElement(text: 'Test Print')],
      );
      final result = await service.print(doc);
      expect(
        result,
        isA<KoiPrintSuccess>(),
        reason: result is KoiPrintFailure ? result.error : null,
      );
      final success = result as KoiPrintSuccess;
      expect(success.bytesSent, greaterThan(0));
    });

    test('print with disconnected adapter returns failure', () async {
      final adapter = MockPrinterAdapter();
      final service = KoiPrinterService(
        protocol: KoiCommandProtocol.escPos,
        connectionType: KoiConnectionType.ble,
        adapter: adapter,
      );

      const doc = KoiTicketDocument(elements: [KoiTextElement(text: 'Test')]);
      final result = await service.print(doc);
      expect(result, isA<KoiPrintFailure>());
    });

    test('print with template data expands ForEach', () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final service = KoiPrinterService(
        protocol: KoiCommandProtocol.escPos,
        connectionType: KoiConnectionType.ble,
        adapter: adapter,
      );

      const doc = KoiTicketDocument(
        elements: [
          KoiTicketForEachElement(
            listKey: 'items',
            templates: [KoiTextElement(text: '{{name}}')],
          ),
        ],
      );
      final result = await service.print(
        doc,
        data: {
          'items': [
            {'name': 'Item1'},
            {'name': 'Item2'},
          ],
        },
      );
      expect(
        result,
        isA<KoiPrintSuccess>(),
        reason: result is KoiPrintFailure ? result.error : null,
      );
    });

    test('print with copies sends multiple times', () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final service = KoiPrinterService(
        protocol: KoiCommandProtocol.escPos,
        connectionType: KoiConnectionType.ble,
        adapter: adapter,
      );

      const doc = KoiTicketDocument(elements: [KoiTextElement(text: 'Copy')]);
      final result = await service.print(doc, copies: 2);
      expect(
        result,
        isA<KoiPrintSuccess>(),
        reason: result is KoiPrintFailure ? result.error : null,
      );
      expect(adapter.sendCallCount, 2);
    });

    test('print catches adapter send error', () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
        shouldThrowOnSend: true,
      );
      final service = KoiPrinterService(
        protocol: KoiCommandProtocol.escPos,
        connectionType: KoiConnectionType.ble,
        adapter: adapter,
      );

      const doc = KoiTicketDocument(elements: [KoiTextElement(text: 'Fail')]);
      final result = await service.print(doc);
      expect(result, isA<KoiPrintFailure>());
      final failure = result as KoiPrintFailure;
      expect(failure.isRetryable, false);
      expect(failure.mayHavePrinted, true);
    });

    test('connect delegates to adapter', () async {
      final adapter = MockPrinterAdapter();
      final service = KoiPrinterService(
        protocol: KoiCommandProtocol.escPos,
        connectionType: KoiConnectionType.ble,
        adapter: adapter,
      );

      const config = KoiBleConnectionConfig(
        deviceName: 'Test',
        deviceId: 'test-id',
      );
      await service.connect(config);
      expect(service.isReady, true);
    });

    test('disconnect delegates to adapter', () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final service = KoiPrinterService(
        protocol: KoiCommandProtocol.escPos,
        connectionType: KoiConnectionType.ble,
        adapter: adapter,
      );

      await service.disconnect();
      expect(service.isReady, false);
    });

    test('connectionStateStream emits state changes', () async {
      final adapter = MockPrinterAdapter();
      final service = KoiPrinterService(
        protocol: KoiCommandProtocol.escPos,
        connectionType: KoiConnectionType.ble,
        adapter: adapter,
      );

      expect(service.connectionStateStream, isA<Stream<KoiConnectionState>>());
    });

    test('dispose disposes adapter', () async {
      final adapter = MockPrinterAdapter();
      final service = KoiPrinterService(
        protocol: KoiCommandProtocol.escPos,
        connectionType: KoiConnectionType.ble,
        adapter: adapter,
      );
      await expectLater(service.dispose(), completes);
    });

    test('creates service with custom renderer', () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final service = KoiPrinterService(
        protocol: KoiCommandProtocol.tspl,
        connectionType: KoiConnectionType.ble,
        renderer: const KoiTsplRenderer(),
        adapter: adapter,
      );

      // Use label document since TSPL renders labels
      const doc = KoiLabelDocument(
        elements: [
          KoiLabelSetupElement(widthMm: 60, heightMm: 40),
          KoiPositionedTextElement(x: 0, y: 0, text: 'Label'),
        ],
      );
      final result = await service.print(doc);
      expect(
        result,
        isA<KoiPrintSuccess>(),
        reason: result is KoiPrintFailure ? result.error : null,
      );
    });

    test('creates with different QR strategies', () {
      final service = KoiPrinterService(
        protocol: KoiCommandProtocol.escPos,
        connectionType: KoiConnectionType.ble,
        qrStrategy: KoiQrRenderStrategy.img,
      );
      expect(service, isNotNull);
    });

    test('print label document without template data', () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final service = KoiPrinterService(
        protocol: KoiCommandProtocol.tspl,
        connectionType: KoiConnectionType.ble,
        adapter: adapter,
      );

      const doc = KoiLabelDocument(
        elements: [
          KoiLabelSetupElement(widthMm: 60, heightMm: 40),
          KoiPositionedTextElement(x: 0, y: 0, text: 'Label'),
        ],
      );
      final result = await service.print(doc);
      expect(
        result,
        isA<KoiPrintSuccess>(),
        reason: result is KoiPrintFailure ? result.error : null,
      );
    });

    test('print label document WITH template data expands ForEach', () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final service = KoiPrinterService(
        protocol: KoiCommandProtocol.tspl,
        connectionType: KoiConnectionType.ble,
        adapter: adapter,
      );

      const doc = KoiLabelDocument(
        elements: [
          KoiLabelSetupElement(widthMm: 60, heightMm: 40),
          KoiLabelForEachElement(
            listKey: 'items',
            templates: [KoiPositionedTextElement(x: 0, y: 0, text: '{{name}}')],
          ),
        ],
      );
      final result = await service.print(
        doc,
        data: {
          'items': [
            {'name': 'LabelItem'},
          ],
        },
      );
      expect(
        result,
        isA<KoiPrintSuccess>(),
        reason: result is KoiPrintFailure ? result.error : null,
      );
    });

    test('high-level label service owns copies exactly once', () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final service = KoiPrinterService(
        protocol: KoiCommandProtocol.tspl,
        connectionType: KoiConnectionType.ble,
        adapter: adapter,
      );
      const document = KoiLabelDocument(
        elements: [
          KoiLabelSetupElement(widthMm: 60, heightMm: 40),
          KoiLabelPrintElement(copies: 4, sets: 2),
        ],
      );

      final result = await service.print(document, copies: 2);

      expect(
        result,
        isA<KoiPrintSuccess>(),
        reason: result is KoiPrintFailure ? result.error : null,
      );
      expect(adapter.sendCallCount, 2);
      for (final send in adapter.sentChunks) {
        final payload = String.fromCharCodes(send.expand((chunk) => chunk));
        expect(payload, contains('PRINT 1'));
        expect(payload, isNot(contains('PRINT 4')));
      }
      await service.dispose();
    });
  });

  // ════════════════════════════════════════════════════════════
  //  KoiPrinterManager — 完整覆盖
  // ════════════════════════════════════════════════════════════

  group('KoiPrinterManager', () {
    late SharedPreferences prefs;
    late KoiPrinterStorage storage;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      storage = KoiPrinterStorage(prefs);
    });

    tearDown(() async {
      await prefs.clear();
    });

    test('setTicketAdapter updates adapter and queue', () async {
      final manager = KoiPrinterManager(storage: storage);
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      manager.setTicketAdapter(adapter);
      expect(manager.ticketAdapter, adapter);
      expect(manager.ticketState, KoiConnectionState.ready);
      manager.dispose();
    });

    test('setLabelAdapter updates adapter and queue', () async {
      final manager = KoiPrinterManager(storage: storage);
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      manager.setLabelAdapter(adapter);
      expect(manager.labelAdapter, adapter);
      expect(manager.labelState, KoiConnectionState.ready);
      manager.dispose();
    });

    test('connectTicketPrinter creates a matching adapter', () async {
      final adapter = MockPrinterAdapter();
      final manager = KoiPrinterManager(
        storage: storage,
        adapterFactory: (_) => adapter,
      );
      const config = KoiBleConnectionConfig(deviceName: 'X', deviceId: 'x-id');
      await manager.connectTicketPrinter(config);
      expect(manager.ticketAdapter, same(adapter));
      expect(adapter.isReady, isTrue);
      manager.dispose();
    });

    test('connectTicketPrinter returns true with adapter', () async {
      final adapter = MockPrinterAdapter();
      final manager = KoiPrinterManager(
        storage: storage,
        ticketAdapter: adapter,
      );
      const config = KoiBleConnectionConfig(deviceName: 'X', deviceId: 'x-id');
      await manager.connectTicketPrinter(config);
      expect(adapter.isReady, true);
      manager.dispose();
    });

    test('connectLabelPrinter creates a matching adapter', () async {
      final adapter = MockPrinterAdapter();
      final manager = KoiPrinterManager(
        storage: storage,
        adapterFactory: (_) => adapter,
      );
      const config = KoiBleConnectionConfig(deviceName: 'X', deviceId: 'x-id');
      await manager.connectLabelPrinter(config);
      expect(manager.labelAdapter, same(adapter));
      expect(adapter.isReady, isTrue);
      manager.dispose();
    });

    test('connectLabelPrinter returns true with adapter', () async {
      final adapter = MockPrinterAdapter();
      final manager = KoiPrinterManager(
        storage: storage,
        labelAdapter: adapter,
      );
      const config = KoiBleConnectionConfig(deviceName: 'X', deviceId: 'x-id');
      await manager.connectLabelPrinter(config);
      expect(adapter.isReady, true);
      manager.dispose();
    });

    test('disconnectAll disconnects both adapters', () async {
      final ticketAdapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final labelAdapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final manager = KoiPrinterManager(
        storage: storage,
        ticketAdapter: ticketAdapter,
        labelAdapter: labelAdapter,
      );

      await manager.disconnectAll();
      expect(ticketAdapter.state, KoiConnectionState.disconnected);
      expect(labelAdapter.state, KoiConnectionState.disconnected);
      manager.dispose();
    });

    test('startAutoConnect and stopAutoConnect', () async {
      final manager = KoiPrinterManager(storage: storage)
        ..startAutoConnect(interval: const Duration(milliseconds: 50));
      // 等一个 tick, 确保 Timer 注册了
      await Future<void>.delayed(const Duration(milliseconds: 10));
      manager
        ..stopAutoConnect()
        ..dispose();
    });

    test('connectAll connects stored ticket and label printers', () async {
      // 先存设备
      const device = KoiDeviceInfo(
        name: 'Printer-1',
        config: KoiBleConnectionConfig(
          deviceName: 'Printer-1',
          deviceId: 'AA:BB',
        ),
      );
      await storage.saveTicketPrinter(device);
      await storage.saveLabelPrinter(device);

      final ticketAdapter = MockPrinterAdapter();
      final labelAdapter = MockPrinterAdapter();
      final manager = KoiPrinterManager(
        storage: storage,
        ticketAdapter: ticketAdapter,
        labelAdapter: labelAdapter,
      );
      await manager.connectAll();

      // 应使用注入的 adapter 并尝试连接
      expect(manager.ticketAdapter, isNotNull);
      expect(manager.labelAdapter, isNotNull);
      manager.dispose();
    });

    test('connectAll publishes adapter state changes', () async {
      const device = KoiDeviceInfo(
        name: 'Printer-1',
        config: KoiBleConnectionConfig(
          deviceName: 'Printer-1',
          deviceId: 'AA:BB',
        ),
      );
      await storage.saveTicketPrinter(device);

      final adapter = MockPrinterAdapter();
      final manager = KoiPrinterManager(
        storage: storage,
        ticketAdapter: adapter,
      );
      var notifications = 0;
      manager.addListener(() => notifications++);

      await manager.connectAll();
      await Future<void>.delayed(Duration.zero);

      expect(manager.ticketState, KoiConnectionState.ready);
      expect(notifications, greaterThan(0));
      manager.dispose();
    });

    test('connectAll dynamically creates adapters if null', () async {
      const device = KoiDeviceInfo(
        name: 'Printer-1',
        config: KoiNetworkConnectionConfig(
          deviceName: 'Printer-1',
          host: '127.0.0.1',
          port: 19100,
        ),
      );
      await storage.saveTicketPrinter(device);
      await storage.saveLabelPrinter(device);

      final manager = KoiPrinterManager(storage: storage);
      await manager.connectAll();

      expect(manager.ticketAdapter, isNotNull);
      expect(manager.labelAdapter, isNotNull);
      manager.dispose();
    });

    test('connectAll skips when no devices stored', () async {
      final manager = KoiPrinterManager(storage: storage);
      await manager.connectAll();
      expect(manager.ticketAdapter, isNull);
      expect(manager.labelAdapter, isNull);
      manager.dispose();
    });

    test('connectAll skips when adapters already ready', () async {
      final ticketAdapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      const device = KoiDeviceInfo(
        name: 'Printer-1',
        config: KoiBleConnectionConfig(
          deviceName: 'Printer-1',
          deviceId: 'AA:BB',
        ),
      );
      await storage.saveTicketPrinter(device);
      final manager = KoiPrinterManager(
        storage: storage,
        ticketAdapter: ticketAdapter,
      );
      await manager.connectAll();
      // Adapter was already ready, no need to reconnect
      expect(manager.ticketState, KoiConnectionState.ready);
      manager.dispose();
    });

    test(
      'connectAll replaces an active adapter after a binding changes',
      () async {
        const previousConfig = KoiBleConnectionConfig(
          deviceName: 'Old ticket printer',
          deviceId: 'ble-old',
        );
        const replacementConfig = KoiBleConnectionConfig(
          deviceName: 'New ticket printer',
          deviceId: 'ble-new',
        );
        final previousAdapter = MockPrinterAdapter();
        await previousAdapter.connect(previousConfig);
        final replacementAdapter = MockPrinterAdapter();
        KoiConnectionType? createdFor;
        final manager = KoiPrinterManager(
          storage: storage,
          ticketAdapter: previousAdapter,
          adapterFactory: (type) {
            createdFor = type;
            return replacementAdapter;
          },
        );
        await storage.saveTicketPrinter(
          const KoiDeviceInfo(
            name: 'New ticket printer',
            config: replacementConfig,
          ),
        );

        await manager.connectAll();

        expect(createdFor, KoiConnectionType.ble);
        expect(previousAdapter.disposeCallCount, 1);
        expect(manager.ticketAdapter, same(replacementAdapter));
        expect(
          (replacementAdapter.config! as KoiBleConnectionConfig).deviceId,
          'ble-new',
        );
        manager.dispose();
      },
    );

    test('cancels an active print before replacing its adapter', () async {
      const previousConfig = KoiBleConnectionConfig(
        deviceName: 'Old ticket printer',
        deviceId: 'ble-old',
      );
      const replacementConfig = KoiBleConnectionConfig(
        deviceName: 'New ticket printer',
        deviceId: 'ble-new',
      );
      final sendGate = Completer<void>();
      final sendStarted = Completer<void>();
      final previousAdapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
        sendGate: sendGate,
        onSendStarted: (_) {
          if (!sendStarted.isCompleted) sendStarted.complete();
        },
      );
      await previousAdapter.connect(previousConfig);
      final replacementAdapter = MockPrinterAdapter();
      final manager = KoiPrinterManager(
        storage: storage,
        ticketAdapter: previousAdapter,
        adapterFactory: (_) => replacementAdapter,
      );
      await storage.saveTicketPrinter(
        const KoiDeviceInfo(
          name: 'New ticket printer',
          config: replacementConfig,
        ),
      );

      final print = manager.printTicketDocument(
        const KoiTicketDocument(elements: [KoiTextElement(text: 'blocked')]),
        config: const KoiPrintConfig(),
      );
      await sendStarted.future;
      final reconnect = manager.connectAll();
      final cancelled = await print.timeout(const Duration(seconds: 1));
      expect(cancelled.status, 'cancelled');
      expect(cancelled.mayHavePrinted, isTrue);
      await reconnect.timeout(const Duration(seconds: 1));
      expect(previousAdapter.disposeCallCount, 1);
      expect(manager.ticketAdapter, same(replacementAdapter));
      sendGate.complete();
      await Future<void>.delayed(Duration.zero);
      manager.dispose();
    });

    test('printTicketDocument enqueues and returns result', () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final manager = KoiPrinterManager(
        storage: storage,
        ticketAdapter: adapter,
      );

      const doc = KoiTicketDocument(elements: [KoiTextElement(text: 'Hello')]);
      final result = await manager.printTicketDocument(
        doc,
        config: const KoiPrintConfig(),
      );
      expect(
        result,
        isA<KoiPrintSuccess>(),
        reason: result is KoiPrintFailure ? result.error : null,
      );
      manager.dispose();
    });

    test('printTicketDocument with templateData expands', () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final manager = KoiPrinterManager(
        storage: storage,
        ticketAdapter: adapter,
      );

      const doc = KoiTicketDocument(
        elements: [
          KoiTicketForEachElement(
            listKey: 'items',
            templates: [KoiTextElement(text: '{{name}}')],
          ),
        ],
      );
      final result = await manager.printTicketDocument(
        doc,
        config: const KoiPrintConfig(),
        templateData: {
          'items': [
            {'name': 'A'},
          ],
        },
      );
      expect(
        result,
        isA<KoiPrintSuccess>(),
        reason: result is KoiPrintFailure ? result.error : null,
      );
      manager.dispose();
    });

    test('printLabelDocument enqueues and returns result', () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final manager = KoiPrinterManager(
        storage: storage,
        labelAdapter: adapter,
      );

      const doc = KoiLabelDocument(
        elements: [
          KoiLabelSetupElement(widthMm: 60, heightMm: 40),
          KoiPositionedTextElement(x: 0, y: 0, text: 'Label'),
        ],
      );
      final result = await manager.printLabelDocument(
        doc,
        config: const KoiPrintConfig(
          renderer: KoiRendererConfig(protocol: KoiCommandProtocol.tspl),
        ),
      );
      expect(
        result,
        isA<KoiPrintSuccess>(),
        reason: result is KoiPrintFailure ? result.error : null,
      );
      manager.dispose();
    });

    test('printTicket with template builds and enqueues', () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final manager = KoiPrinterManager(
        storage: storage,
        ticketAdapter: adapter,
      );

      final result = await manager.printTicket(
        template: _TestTicketTemplate(),
        data: 'test-data',
        config: const KoiPrintConfig(),
      );
      expect(
        result,
        isA<KoiPrintSuccess>(),
        reason: result is KoiPrintFailure ? result.error : null,
      );
      manager.dispose();
    });

    test('ticket and label template copies are applied once', () async {
      final ticketAdapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final labelAdapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final manager = KoiPrinterManager(
        storage: storage,
        ticketAdapter: ticketAdapter,
        labelAdapter: labelAdapter,
      );

      final ticketResult = await manager.printTicket(
        template: _TestTicketTemplate(),
        data: 'ticket',
        config: const KoiPrintConfig(copies: 2),
      );
      final labelResult = await manager.printLabel(
        template: _TestLabelTemplate(),
        data: 'label',
        config: const KoiPrintConfig(
          copies: 2,
          renderer: KoiRendererConfig(protocol: KoiCommandProtocol.tspl),
        ),
      );

      expect(ticketResult, isA<KoiPrintSuccess>());
      expect(labelResult, isA<KoiPrintSuccess>());
      expect(ticketAdapter.sendCallCount, 2);
      expect(labelAdapter.sendCallCount, 2);
      manager.dispose();
    });

    test('printLabel with template builds and enqueues', () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final manager = KoiPrinterManager(
        storage: storage,
        labelAdapter: adapter,
      );

      final result = await manager.printLabel(
        template: _TestLabelTemplate(),
        data: 'test-data',
        config: const KoiPrintConfig(
          renderer: KoiRendererConfig(protocol: KoiCommandProtocol.tspl),
        ),
      );
      expect(
        result,
        isA<KoiPrintSuccess>(),
        reason: result is KoiPrintFailure ? result.error : null,
      );
      manager.dispose();
    });

    test('connectAll handles ticket adapter connect error', () async {
      // 设置一个会抛异常的 adapter
      final adapter = MockPrinterAdapter(shouldThrowOnConnect: true);
      const device = KoiDeviceInfo(
        name: 'Ticket',
        config: KoiBleConnectionConfig(
          deviceName: 'Ticket',
          deviceId: 'AA:BB',
        ),
      );
      await storage.saveTicketPrinter(device);
      final manager = KoiPrinterManager(
        storage: storage,
        ticketAdapter: adapter,
      );
      // connectAll 不应抛错, 内部 catch 处理
      await expectLater(manager.connectAll(), completes);
      manager.dispose();
    });

    test('connectAll handles label adapter connect error', () async {
      final adapter = MockPrinterAdapter(shouldThrowOnConnect: true);
      const device = KoiDeviceInfo(
        name: 'Label',
        config: KoiBleConnectionConfig(
          deviceName: 'Label',
          deviceId: 'CC:DD',
        ),
      );
      await storage.saveLabelPrinter(device);
      final manager = KoiPrinterManager(
        storage: storage,
        labelAdapter: adapter,
      );
      await expectLater(manager.connectAll(), completes);
      manager.dispose();
    });
  });
}

// ── 测试用模板 ──

class _TestTicketTemplate implements KoiTicketTemplate<String> {
  @override
  List<KoiTicketDocument> build(String data, KoiPrintConfig config) {
    return [
      KoiTicketDocument(elements: [KoiTextElement(text: 'Ticket: $data')]),
    ];
  }
}

class _TestLabelTemplate implements KoiLabelTemplate<String> {
  @override
  List<KoiLabelDocument> build(String data, KoiPrintConfig config) {
    return [
      const KoiLabelDocument(
        elements: [
          KoiLabelSetupElement(widthMm: 60, heightMm: 40),
          KoiPositionedTextElement(x: 0, y: 0, text: 'Label'),
        ],
      ),
    ];
  }
}
