import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'mock_printer_adapter.dart';

const _zpl = KoiPrintOptions(protocol: KoiCommandProtocol.zpl);
const _setup = KoiLabelSetupElement(widthMm: 80, heightMm: 50);
const _profile = KoiPrinterProfile(
  id: 'test-zpl-tcp',
  name: 'ZPL loopback',
  vendor: '',
  protocols: [KoiCommandProtocol.zpl],
  connections: [KoiConnectionType.network],
  dotsPerLine: 832,
  supportsCut: false,
);

KoiLabelDocument _label(String text, {int copies = 1}) => KoiLabelDocument(
  elements: [
    _setup,
    KoiPositionedTextElement(x: 15, y: 10, text: text),
    KoiLabelPrintElement(copies: copies),
  ],
);

class _SessionAdapter extends MockPrinterAdapter {
  _SessionAdapter({super.initialState = KoiConnectionState.ready})
    : super(connectionType: KoiConnectionType.network);

  @override
  int sessionId = 1;

  @override
  Future<void> connect(KoiConnectionConfig config) async {
    await super.connect(config);
    sessionId++;
  }
}

List<String> _writes(MockPrinterAdapter adapter) => [
  for (final chunks in adapter.sentChunks)
    String.fromCharCodes(chunks.expand((bytes) => bytes)),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _SessionAdapter adapter;

  setUp(() {
    adapter = _SessionAdapter();
    addTearDown(adapter.dispose);
  });

  test(
    'profile auto-selects ZPL and applies only the queue copy count',
    () async {
      final queue = KoiPrintJobQueue(adapter: adapter);
      addTearDown(queue.close);
      final profile = KoiPrinterProfile.fromJson(_profile.toJson());
      final result = await queue.submit(
        KoiPrintRequest(
          documents: [_label('COPY', copies: 3)],
          options: const KoiPrintOptions(copies: 2),
        ),
        profile: profile,
      );
      expect(result, isA<KoiPrintSuccess>(), reason: '${result.diagnostics}');
      expect(_writes(adapter), hasLength(2));
      for (final write in _writes(adapter)) {
        expect('^XA'.allMatches(write), hasLength(1));
        expect('^XZ'.allMatches(write), hasLength(1));
        expect(write, contains('^PW640'));
        expect(write, isNot(contains('^PQ3')));
      }
    },
  );

  test(
    'rejects an incompatible profile before any page preparation',
    () async {
      var preparationCount = 0;
      final queue = KoiPrintJobQueue(
        adapter: adapter,
        prepareZplLabel: (label) async {
          preparationCount++;
          return label;
        },
      );
      addTearDown(queue.close);
      final request = KoiPrintRequest(
        documents: [_label('TEST')],
        options: _zpl,
      );
      final wrongDpi = await queue.submit(
        request,
        profile: _profile.copyWith(dpi: 300),
      );
      expect(wrongDpi.diagnostics.single.code, 'dpiMismatch');
      final narrow = await queue.submit(
        request,
        profile: _profile.copyWith(dotsPerLine: 639),
      );
      expect(narrow, isA<KoiPrintFailure>());
      expect(narrow.diagnostics, isNotEmpty);
      expect(preparationCount, isZero);
      expect(adapter.sentChunks, isEmpty);
    },
  );

  test(
    'raw ZPL preserves frames and does not invoke host preparation',
    () async {
      const raw = '^XA^FO15,10^A0N,24,12^FDRAW^FS^PQ3^XZ';
      final queue = KoiPrintJobQueue(
        adapter: adapter,
        prepareZplLabel: (_) async => throw StateError('raw was prepared'),
      );
      addTearDown(queue.close);
      const document = KoiLabelDocument(
        elements: [_setup, KoiRawCommandElement(raw)],
      );
      final invalid = await queue.submit(
        KoiPrintRequest(
          documents: [document],
          options: _zpl.copyWith(copies: 2),
        ),
        profile: _profile,
      );
      expect(invalid.diagnostics.single.property, 'copies');
      expect(_writes(adapter), isEmpty);
      final result = await queue.submit(
        KoiPrintRequest(documents: [document], options: _zpl),
        profile: _profile,
      );
      expect(result, isA<KoiPrintSuccess>(), reason: '${result.diagnostics}');
      expect(_writes(adapter), [raw]);
    },
  );

  test('prepares frozen pages in acceptance order before writing', () async {
    final firstPagePreparing = Completer<void>();
    final release = Completer<void>();
    final preparedTexts = <String>[];
    final queue = KoiPrintJobQueue(
      adapter: adapter,
      prepareZplLabel: (page) async {
        final text = page.elements
            .whereType<KoiPositionedTextElement>()
            .single
            .text;
        preparedTexts.add(text);
        if (text == 'FIRST') {
          firstPagePreparing.complete();
          await release.future;
        }
        return page;
      },
    );
    addTearDown(queue.close);
    final nested = {'name': 'SNAPSHOT'};
    final documents = <KoiLabelDocument>[
      _label('FIRST'),
      _label('{{nested.name}}'),
    ];
    final first = queue.submit(
      KoiPrintRequest(
        documents: documents,
        data: {'nested': nested},
        options: _zpl,
      ),
    );
    await firstPagePreparing.future;
    documents[1] = _label('REPLACED');
    nested['name'] = 'MUTATED';
    final second = queue.submit(
      KoiPrintRequest(documents: [_label('NEXT')], options: _zpl),
    );
    expect(_writes(adapter), isEmpty);
    expect(preparedTexts, ['FIRST']);
    release.complete();
    for (final result in await Future.wait([first, second])) {
      expect(result, isA<KoiPrintSuccess>(), reason: '${result.diagnostics}');
    }
    expect(preparedTexts, ['FIRST', 'SNAPSHOT', 'NEXT']);
    expect(_writes(adapter), hasLength(3));
  });

  test('cancel during host preparation leaves the connection ready', () async {
    final entered = Completer<void>();
    final blocked = Completer<KoiLabelDocument>();
    final queue = KoiPrintJobQueue(
      adapter: adapter,
      prepareZplLabel: (_) {
        entered.complete();
        return blocked.future;
      },
    );
    addTearDown(queue.close);
    final result = queue.submit(
      KoiPrintRequest(
        jobId: 'cancel',
        documents: [_label('STOP')],
        options: _zpl,
      ),
    );
    await entered.future;
    await queue.cancel('cancel');
    expect((await result).status, 'cancelled');
    await queue.waitUntilIdle();
    expect(adapter.isReady, isTrue);
    expect(_writes(adapter), isEmpty);
    blocked.complete(_label('STOP'));
  });

  test(
    'reconnect during host preparation never writes to the new session',
    () async {
      final entered = Completer<void>();
      final blocked = Completer<KoiLabelDocument>();
      final queue = KoiPrintJobQueue(
        adapter: adapter,
        prepareZplLabel: (_) {
          entered.complete();
          return blocked.future;
        },
      );
      addTearDown(queue.close);
      final label = _label('OLD');
      final result = queue.submit(
        KoiPrintRequest(documents: [label], options: _zpl),
      );
      await entered.future;
      adapter.sessionId++;
      blocked.complete(label);
      expect((await result).status, 'cancelled');
      expect(_writes(adapter), isEmpty);
    },
  );

  test('a late page preparation failure sends no part of the job', () async {
    var prepared = 0;
    final queue = KoiPrintJobQueue(
      adapter: adapter,
      prepareZplLabel: (page) async {
        if (++prepared == 2) throw const FormatException('Invalid raster');
        return page;
      },
    );
    addTearDown(queue.close);
    final result = await queue.submit(
      KoiPrintRequest(
        documents: [_label('FIRST'), _label('SECOND')],
        options: _zpl,
      ),
    );
    expect(prepared, 2);
    expect(result, isA<KoiPrintFailure>());
    expect(result.diagnostics.single.code, 'encoding');
    expect(result.diagnostics.single.path, 'documents[1].pages[0]');
    expect(result.bytesSent, isZero);
    expect(_writes(adapter), isEmpty);
  });

  test(
    'the public single-printer service renders implicit ZPL labels',
    () async {
      final serviceAdapter = _SessionAdapter();
      final service = KoiPrinterService(
        protocol: KoiCommandProtocol.zpl,
        connectionType: KoiConnectionType.network,
        adapter: serviceAdapter,
      );
      addTearDown(service.dispose);
      final result = await service.print(
        const KoiLabelDocument(
          elements: [
            _setup,
            KoiPositionedTextElement(x: 15, y: 10, text: 'SERVICE'),
          ],
        ),
      );
      expect(result, isA<KoiPrintSuccess>(), reason: '${result.diagnostics}');
      final write = _writes(serviceAdapter).single;
      expect(write, startsWith('^XA'));
      expect(write.trimRight(), endsWith('^XZ'));
    },
  );

  test(
    'the manager rebinds a selected ZPL profile at the same endpoint',
    () async {
      SharedPreferences.setMockInitialValues({});
      final storage = KoiPrinterStorage(await SharedPreferences.getInstance());
      final profiles = KoiPrinterProfileDb()..addProfile(_profile);
      final managerAdapter = _SessionAdapter(
        initialState: KoiConnectionState.disconnected,
      );
      final manager = KoiPrinterManager(
        storage: storage,
        profileDb: profiles,
        adapterFactory: (_) => managerAdapter,
      );
      addTearDown(manager.close);
      const device = KoiDeviceInfo(
        name: 'Test',
        config: KoiNetworkConnectionConfig(
          deviceName: 'Test',
          host: '127.0.0.1',
        ),
      );
      await storage.saveLabelPrinter(device);
      await manager.connectAll();
      final oldSession = managerAdapter.sessionId;
      expect(manager.labelProfile, isNull);

      await storage.saveLabelPrinter(device.copyWith(profileId: _profile.id));
      await manager.connectAll();
      expect(manager.labelProfile, same(_profile));
      expect(managerAdapter.sessionId, greaterThan(oldSession));
      expect(managerAdapter.connectCallCount, 2);

      final config = manager.configFromPreferences(
        profile: manager.labelProfile,
        deviceRole: KoiDeviceRole.labelDesktop,
      );
      expect(config.renderer.protocol, KoiCommandProtocol.zpl);
      expect(config.cutBehavior, KoiCutBehavior.noCut);
      final result = await manager.printLabelDocument(
        _label('MANAGER'),
        config: config,
      );
      expect(result, isA<KoiPrintSuccess>(), reason: '${result.diagnostics}');
      expect(_writes(managerAdapter).single, startsWith('^XA'));
    },
  );
}
