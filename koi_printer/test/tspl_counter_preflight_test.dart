import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:material_ui/material_ui.dart';

import 'mock_printer_adapter.dart';

const _field = KoiPositionedTextElement(
  x: 10,
  y: 10,
  font: '3',
  text: '@1',
  tsplDeviceExpression: true,
);
const _setup = KoiLabelSetupElement(widthMm: 50, heightMm: 25);
const _options = KoiPrintOptions(protocol: KoiCommandProtocol.tspl);

KoiLabelDocument _label(KoiPositionedTextElement field) => KoiLabelDocument(
  elements: [_setup, field, const KoiLabelPrintElement()],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MockPrinterAdapter adapter;
  late KoiPrintJobQueue queue;

  setUp(() {
    adapter = MockPrinterAdapter(initialState: KoiConnectionState.ready);
    queue = KoiPrintJobQueue(adapter: adapter);
    addTearDown(adapter.dispose);
    addTearDown(queue.close);
  });

  test('direct and remote jobs preserve literal and counter intent', () async {
    final literal = _label(_field.copyWith(tsplDeviceExpression: false));
    final variable = _label(_field);
    final result = await queue.submit(
      KoiPrintRequest(
        documents: [literal, variable],
        options: _options,
      ),
    );
    expect(result.status, 'transferred', reason: '${result.diagnostics}');
    final remote = KoiRemotePrintController(
      submit: queue.submit,
      cancel: (_) async {},
    );
    Future<Map<String, dynamic>> send(String id, KoiLabelDocument doc) async {
      final receipts = <Map<String, dynamic>>[];
      await remote.handle({
        'protocolVersion': 2,
        'requestId': id,
        'type': 'print',
        'manifest': KoiTemplateManifest(
          id: 'label',
          name: 'counter',
          document: doc,
        ).toJson(),
        'options': {'protocol': 'tspl'},
      }, receipts.add);
      return receipts.last;
    }

    expect((await send('literal', literal))['status'], 'transferred');
    expect((await send('literal', variable))['error'], 'requestId conflict');
    expect((await send('variable', variable))['status'], 'transferred');
    expect((await send('variable', variable))['status'], 'transferred');
    const expected = [
      'TEXT 10,10,"3",0,1,1,"@1"\r\n',
      'TEXT 10,10,"3",0,1,1,@1\r\n',
    ];
    expect(
      adapter.sentChunks.map(
        (page) =>
            page.map(ascii.decode).singleWhere((s) => s.startsWith('TEXT ')),
      ),
      [...expected, ...expected],
    );
  });

  test(
    'invalid TSPL expression stops preview, direct and remote output',
    () async {
      final doc = _label(_field.copyWith(text: '@61'));
      final prepared = await KoiPreviewRenderer.prepare(
        document: doc,
        options: _options,
      );
      expect(prepared.pages, isEmpty);
      expect(
        prepared.diagnostics.any((d) => d.code == 'invalidDeviceExpression'),
        isTrue,
      );
      final result = await queue.submit(
        KoiPrintRequest(
          documents: [_label(_field), doc],
          options: _options,
        ),
      );
      expect(result.status, 'failed');
      expect(
        result.diagnostics.any((d) => d.code == 'invalidDeviceExpression'),
        isTrue,
      );
      final remote = KoiRemotePrintController(
        submit: queue.submit,
        cancel: (_) async {},
      );
      final receipts = <Map<String, dynamic>>[];
      await remote.handle({
        'protocolVersion': 2,
        'requestId': 'invalid',
        'type': 'print',
        'manifest': KoiTemplateManifest(
          id: 'label',
          name: 'counter',
          document: doc,
        ).toJson(),
        'options': {'protocol': 'tspl'},
      }, receipts.add);
      expect(receipts.last['status'], 'failed');
      expect(adapter.sentChunks, isEmpty);
    },
  );

  test('wrong label protocol rejects counters even with host text', () async {
    for (final protocol in [KoiCommandProtocol.zpl, KoiCommandProtocol.cpcl]) {
      final result = await queue.submit(
        KoiPrintRequest(
          documents: [_label(_field.copyWith(font: 'TSS24.BF2'))],
          options: KoiPrintOptions(
            protocol: protocol,
            rasterizeLabelChinese: true,
          ),
        ),
      );
      expect(result.status, 'failed', reason: '$protocol');
      expect(
        result.diagnostics.any((d) => d.property == 'tsplDeviceExpression'),
        isTrue,
        reason: '${result.diagnostics}',
      );
      expect(adapter.sentChunks, isEmpty);
    }
  });

  testWidgets('mixed host label renders simulation without writing', (
    tester,
  ) async {
    const source = KoiLabelDocument(
      elements: [
        _setup,
        KoiPositionedTextElement(x: 10, y: 50, text: '中文'),
        _field,
        KoiLabelPrintElement(),
      ],
    );
    final saved = source.toJsonString();
    for (final simulated in [
      <String, String>{'@1': '0007'},
      <String, String>{},
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KoiPreviewRenderer.build(
              document: source,
              paperWidthPx: 200,
              rasterizeChinese: true,
              tsplPreviewValues: simulated,
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        await koiPrepareLabel(
          source,
          protocol: KoiCommandProtocol.tspl,
          rasterizeChinese: true,
        );
      });
      await tester.pumpAndSettle();
      expect(
        find.text(simulated.isEmpty ? '变量当前值由打印机决定' : '0007'),
        findsOneWidget,
      );
      expect(source.toJsonString(), saved);
      expect(adapter.sentChunks, isEmpty);
    }
  });
}
