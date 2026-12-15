import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'mock_printer_adapter.dart';

const _device = KoiBleConnectionConfig(deviceName: 'A', deviceId: 'one');
const _narrow = KoiPrinterProfile(
  id: 'narrow',
  name: 'A',
  vendor: 'Test',
  protocols: [KoiCommandProtocol.escPos],
  connections: [KoiConnectionType.ble],
  paperWidthMm: 58,
  dotsPerLine: 384,
);
const _ticket = KoiTicketDocument(
  elements: [KoiTextElement(text: '{{name}}')],
);
const _label = KoiLabelDocument(
  elements: [
    KoiLabelSetupElement(widthMm: 60, heightMm: 40),
    KoiPositionedTextElement(x: 0, y: 0, text: '{{name}}'),
  ],
);

class _SlowStatus extends MockPrinterAdapter {
  _SlowStatus() : super(initialState: KoiConnectionState.ready);
  final response = Completer<List<int>>();
  final started = Completer<void>();

  @override
  Future<KoiDeviceReply> sendAndReceive(
    List<int> bytes, {
    bool strict = false,
    Duration timeout = const Duration(seconds: 2),
  }) {
    if (!started.isCompleted) started.complete();
    return response.future.then(KoiDeviceReply.new);
  }
}

class _SlowDisposal extends MockPrinterAdapter {
  final release = Completer<void>();
  final started = Completer<void>();

  @override
  Future<void> dispose() async {
    if (!started.isCompleted) started.complete();
    await release.future;
    await super.dispose();
  }
}

class _SlowUnsubscribe extends MockPrinterAdapter {
  final release = Completer<void>();
  late final events = StreamController<KoiConnectionState>(
    onCancel: () => release.future,
  );

  @override
  Stream<KoiConnectionState> get stateStream => events.stream;
}

void main() {
  late KoiPrinterStorage storage;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = KoiPrinterStorage(await SharedPreferences.getInstance());
  });

  for (final ticket in [true, false]) {
    group(ticket ? 'receipt' : 'label', () {
      late KoiPrinterManager manager;
      late MockPrinterAdapter target;
      setUp(() {
        target = MockPrinterAdapter(initialState: KoiConnectionState.ready);
        manager = KoiPrinterManager(
          storage: storage,
          ticketAdapter: ticket ? target : null,
          labelAdapter: ticket ? null : target,
        );
        addTearDown(manager.close);
      });

      Future<KoiPrintResult> legacy(Map<String, dynamic> data) => ticket
          ? manager.printTicketDocument(
              _ticket,
              config: const KoiPrintConfig(),
              templateData: data,
            )
          : manager.printLabelDocument(
              _label,
              config: const KoiPrintConfig(
                renderer: KoiRendererConfig(protocol: KoiCommandProtocol.tspl),
              ),
              templateData: data,
            );

      test('legacy document printing expands only once', () async {
        final result = await legacy({'name': '{{literal}}'});
        expect(result, isA<KoiPrintSuccess>(), reason: '${result.diagnostics}');
        expect(
          String.fromCharCodes(target.sentChunks.single.expand((c) => c)),
          contains('{{literal}}'),
        );
      });

      test('legacy template failure carries the source location', () async {
        final result = await legacy({});
        expect((result as KoiPrintFailure).errorCode, 'template');
        expect(result.diagnostics.single.property, 'name');
        expect(
          result.diagnostics.single.path,
          ticket ? 'documents[0].elements[0]' : 'documents[0].elements[1]',
        );
        expect(target.sentChunks, isEmpty);
      });

      test(
        'close stops legacy submission before asynchronous cleanup',
        () async {
          final closing = manager.close();
          await expectLater(legacy({'name': 'blocked'}), throwsStateError);
          await closing;
          expect(target.sentChunks, isEmpty);
        },
      );

      test(
        'replacing a borrowed adapter invalidates a pending status',
        () async {
          final old = _SlowStatus();
          addTearDown(old.dispose);
          final select = ticket
              ? manager.setTicketAdapter
              : manager.setLabelAdapter;
          select(old);
          final status = ticket
              ? manager.checkTicketStatus()
              : manager.checkLabelStatus(protocol: KoiCommandProtocol.cpcl);
          await old.started.future;
          select(target);
          old.response.complete([if (ticket) 0x12 else 0]);
          expect(await status, KoiPrinterHardwareState.unknown);
          expect(old.disposeCallCount, 0);
        },
      );

      test(
        'queries during disconnect never issue commands on the old target',
        () async {
          final old = _SlowStatus();
          (ticket ? manager.setTicketAdapter : manager.setLabelAdapter)(old);
          final stopping = manager.disconnectAll();
          final status = ticket
              ? manager.checkTicketStatus()
              : manager.checkLabelStatus(protocol: KoiCommandProtocol.cpcl);
          old.response.complete([if (ticket) 0x12 else 0]);
          await stopping;
          expect(await status, KoiPrinterHardwareState.unknown);
          expect(old.started.isCompleted, isFalse);
        },
      );
    });
  }

  test('a ready constructor adapter enforces its profile width', () async {
    final adapter = MockPrinterAdapter();
    await adapter.connect(_device);
    final manager = KoiPrinterManager(
      storage: storage,
      profileDb: KoiPrinterProfileDb()..addProfile(_narrow),
      ticketAdapter: adapter,
    );
    addTearDown(manager.close);
    final result = await manager.submit(
      KoiPrintRequest(
        documents: [
          _ticket.copyWith(paperSize: KoiPaperSize.mm80),
        ],
        data: const {'name': 'wide'},
      ),
    );
    expect(result, isA<KoiPrintFailure>());
    expect(result.diagnostics.single.code, 'paperWidth');
    expect(adapter.sentChunks, isEmpty);
    expect(manager.ticketProfile, same(_narrow));
  });

  test(
    'close joins detached state subscriptions without disposing their owner',
    () async {
      final previous = _SlowUnsubscribe();
      addTearDown(previous.dispose);
      addTearDown(previous.events.close);
      final manager = KoiPrinterManager(
        storage: storage,
        labelAdapter: previous,
      )..setLabelAdapter(MockPrinterAdapter());
      var closed = false;
      final closing = manager.close().then((_) => closed = true);
      await Future<void>.delayed(Duration.zero);
      final finishedEarly = closed;
      previous.release.complete();
      await closing;
      expect(finishedEarly, isFalse);
      expect(previous.disposeCallCount, isZero);
    },
  );

  test(
    'invalid rebind preserves an existing adapter and its profile',
    () async {
      final adapter = MockPrinterAdapter();
      final manager = KoiPrinterManager(
        storage: storage,
        profileDb: KoiPrinterProfileDb()..addProfile(_narrow),
        ticketAdapter: adapter,
        adapterFactory: (_) =>
            throw StateError('must validate before replacing'),
      );
      addTearDown(manager.close);
      await manager.connectTicketPrinter(_device);
      await expectLater(
        manager.connectTicketPrinter(_device.copyWith(mtu: 22)),
        throwsA(isA<KoiConnectionException>()),
      );
      expect(adapter.disposeCallCount, 0);
      expect(manager.ticketProfile, same(_narrow));
      expect(manager.ticketAdapter, same(adapter));
      expect(adapter.isReady, isTrue);
    },
  );

  test(
    'manual replacement retires a factory adapter and close awaits cleanup',
    () async {
      final old = _SlowDisposal();
      final manager = KoiPrinterManager(
        storage: storage,
        adapterFactory: (_) => old,
      );
      addTearDown(manager.close);
      await manager.connectTicketPrinter(_device);
      manager.setTicketAdapter(MockPrinterAdapter());
      var closed = false;
      final closing = manager.close().then((_) => closed = true);
      await Future<void>.delayed(Duration.zero);
      final started = old.started.isCompleted;
      final closedEarly = closed;
      old.release.complete();
      await closing;
      expect(started, isTrue);
      expect(closedEarly, isFalse);
      expect(old.disposeCallCount, 1);
    },
  );

  for (final protocol in [KoiCommandProtocol.tspl, KoiCommandProtocol.cpcl]) {
    test('label preferences select $protocol from the profile', () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final manager = KoiPrinterManager(
        storage: storage,
        labelAdapter: adapter,
      );
      addTearDown(manager.close);
      final config = manager.configFromPreferences(
        deviceRole: KoiDeviceRole.labelPortable,
        profile: _narrow.copyWith(
          protocols: [KoiCommandProtocol.escPos, protocol],
        ),
      );
      expect(config.renderer.protocol, protocol);
      final result = await manager.printLabelDocument(
        _label,
        config: config,
        templateData: const {'name': 'Label'},
      );
      expect(result, isA<KoiPrintSuccess>(), reason: '${result.diagnostics}');
      final wire = String.fromCharCodes(
        adapter.sentChunks.single.expand((c) => c),
      );
      expect(
        wire,
        startsWith(protocol == KoiCommandProtocol.tspl ? 'SIZE ' : '! '),
      );
    });
  }
}
