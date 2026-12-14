// Regression requirements converted from the audit observation probes.
// Run from koi_printer_editor with flutter test --no-pub <absolute file>.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_connection/src/transport/koi_io.dart';
import 'package:koi_printer_connection/src/transport/koi_network_transport.dart';
import 'package:koi_printer_editor/state/editor_state.dart';
import 'package:koi_printer_editor/widgets/center_canvas.dart';
import 'package:koi_printer_editor/widgets/left_palette.dart';
import 'package:koi_printer_editor/widgets/right_inspector.dart';
import 'package:koi_printer_editor/widgets/utils/data_binding_field.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Uint8List blackPng(int width, int height) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(0, 0, 0));
  return Uint8List.fromList(img.encodePng(image));
}

void main() {
  test('C01 old chunks never cross to connection B', () async {
    final transport = ProbeTransport();
    final adapter = KoiNetworkAdapter(transport: transport);
    await adapter.connect(
      const KoiNetworkConnectionConfig(deviceName: 'A', host: 'a.local'),
    );
    final a = transport.connections.single;
    final started = Completer<void>();
    final release = Completer<void>();
    a.onWrite = (_) async {
      started.complete();
      await release.future;
    };
    final sending = expectLater(
      adapter.sendChunks([
        [1],
        [2],
      ]),
      throwsA(isA<KoiConnectionException>()),
    );
    await started.future;
    await adapter.connect(
      const KoiNetworkConnectionConfig(deviceName: 'B', host: 'b.local'),
    );
    release.complete();
    await sending;
    expect(a.writes, [
      [1],
    ]);
    expect(transport.connections.last.writes, isEmpty);
    await adapter.dispose();
  });

  test('C02 write timeout bounds a blocked writer', () async {
    final input = StreamController<List<int>>.broadcast();
    const deadline = Duration(milliseconds: 2);
    final router = KoiByteStreamRouter(writeTimeout: deadline)
      ..attach(input.stream);
    final release = Completer<void>();
    final writing = Completer<void>();
    try {
      final request = router.request(
        [1],
        (_) {
          writing.complete();
          return release.future;
        },
        timeout: const Duration(seconds: 10),
      );
      // Wait for the queued write, and distinguish its deadline from the
      // reply deadline and the test's own watchdog.
      final result = expectLater(
        request,
        throwsA(
          isA<TimeoutException>().having(
            (e) => e.duration,
            'write timeout',
            deadline,
          ),
        ),
      );
      await writing.future.timeout(const Duration(seconds: 2));
      await result.timeout(const Duration(seconds: 2));
    } finally {
      release.complete();
      await router.dispose();
      await input.close();
    }
  });

  test('C03 device errors are not ready', () async {
    final transport = ProbeTransport();
    final adapter = KoiNetworkAdapter(transport: transport);
    await adapter.connect(
      const KoiNetworkConnectionConfig(deviceName: 'A', host: 'a.local'),
    );
    final connection = transport.connections.single;
    connection.onWrite = (_) async {
      connection.responses.add([0x52]);
    };
    expect(KoiEscPosStatusQuery.parseOfflineCause(0x52).errorOccurred, isTrue);
    expect(await adapter.queryHardwareState(), KoiPrinterHardwareState.error);
    await adapter.dispose();
  });

  test('C04 dispose invalidates readiness', () async {
    final adapter = KoiNetworkAdapter(transport: ProbeTransport());
    await adapter.connect(
      const KoiNetworkConnectionConfig(deviceName: 'A', host: 'a.local'),
    );
    await adapter.dispose();
    expect(adapter.isReady, isFalse);
    expect(adapter.state, KoiConnectionState.disposed);
  });

  test('M01 ESC POS graphics declares width in dots', () {
    final bytes = const KoiEscPosRenderer()
        .render(
          KoiTicketDocument(
            elements: [
              KoiTicketImageElement(
                imageBytes: blackPng(16, 1),
                renderMode: KoiImageRenderMode.graphics,
              ),
            ],
          ),
        )
        .expand((x) => x)
        .toList();
    final offset = bytes.indexOf(0x4c); // GS ( L
    expect(bytes[offset + 9], 16); // should be 16 dots
    expect(bytes[offset + 13], 255);
  });

  test('M02 CPCL EG uses ASCII hexadecimal', () {
    final chunks = const KoiCpclRenderer().render(
      KoiLabelDocument(
        elements: [
          const KoiLabelSetupElement(widthMm: 40, heightMm: 30),
          KoiLabelImageElement(x: 0, y: 0, imageBytes: blackPng(8, 1)),
        ],
      ),
    );
    final image = chunks.singleWhere(
      (chunk) => String.fromCharCodes(chunk.take(3)) == 'EG ',
    );
    expect(String.fromCharCodes(image.take(11)), 'EG 1 1 0 0 ');
    expect(
      String.fromCharCodes(image.skip(11).take(2)),
      'FF',
    ); // EG requires ASCII 'FF' here
  });

  test('M03 JSON roundtrip preserves code page and custom dots', () {
    const before = KoiTicketDocument(
      elements: [],
      codePage: KoiCodePage.pc437,
      paperSize: KoiPaperSize(widthMm: 80, widthDots: 832),
    );
    final after =
        koiPrintDocumentFromJson(before.toJson()) as KoiTicketDocument;
    expect(after.codePage, KoiCodePage.pc437);
    expect(after.paperSize.widthDots, 832);
  });

  test('M04 default native QR supports Chinese payload', () {
    expect(
      const KoiEscPosRenderer()
          .render(
            const KoiTicketDocument(
              elements: [
                KoiQrCodeElement(data: '运单123'),
              ],
            ),
          )
          .isValid,
      isTrue,
    );
  });

  test('M05 long barcode is rejected before emitting bytes', () {
    final bytes = const KoiEscPosRenderer()
        .render(
          KoiTicketDocument(
            elements: [
              KoiBarcodeElement(data: 'A' * 254),
            ],
          ),
        )
        .expand((x) => x);
    expect(bytes, isEmpty); // Code128 prefix adds 2
  });

  test('M06 TSPL text rejects command delimiters', () {
    final chunks = const KoiTsplRenderer().render(
      const KoiLabelDocument(
        elements: [
          KoiLabelSetupElement(widthMm: 40, heightMm: 30),
          KoiPositionedTextElement(x: 0, y: 0, text: 'A"\r\nPRINT 9\r\n"B'),
        ],
      ),
    );
    expect(chunks.isValid, isFalse);
    expect(chunks.diagnostics.any((d) => d.code == 'invalidText'), isTrue);
  });

  test('M07 custom wide paper uses actual printable cells', () {
    final chunks = const KoiEscPosRenderer().render(
      KoiTicketDocument(
        paperSize: const KoiPaperSize(widthMm: 100, widthDots: 800),
        elements: [
          KoiTextRowElement(columns: [KoiTextColumn(text: 'A' * 70)]),
        ],
      ),
    );
    expect(chunks.expand((x) => x).where((x) => x == 65).length, 66);
  });

  test('P01 template substitution preserves barcode and QR configuration', () {
    const before = KoiLabelDocument(
      elements: [
        KoiPositionedBarcodeElement(
          x: 0,
          y: 0,
          data: '{{id}}',
          readable: 0,
          rotation: 90,
          narrow: 4,
          wide: 8,
        ),
        KoiPositionedQrCodeElement(
          x: 0,
          y: 0,
          data: '{{id}}',
          eccLevel: 'H',
          rotation: 90,
        ),
      ],
    );
    final after = const KoiTemplateEngine().expandLabel(before, {'id': '123'});
    final barcode = after.elements[0] as KoiPositionedBarcodeElement;
    final qr = after.elements[1] as KoiPositionedQrCodeElement;
    expect(
      [barcode.readable, barcode.rotation, barcode.narrow, barcode.wide],
      [0, 90, 4, 8],
    );
    expect([qr.eccLevel, qr.rotation], ['H', 90]);
  });

  test('P02 block text and PDF417 placeholders are substituted', () {
    const before = KoiLabelDocument(
      elements: [
        KoiLabelBlockTextElement(
          x: 0,
          y: 0,
          width: 100,
          height: 100,
          text: '{{id}}',
        ),
        KoiLabelPdf417Element(
          x: 0,
          y: 0,
          width: 100,
          data: '{{id}}',
        ),
      ],
    );
    final after = const KoiTemplateEngine().expandLabel(before, {'id': '123'});
    expect((after.elements[0] as KoiLabelBlockTextElement).text, '123');
    expect((after.elements[1] as KoiLabelPdf417Element).data, '123');
  });

  test('P03 nested loop is fully expanded', () {
    const before = KoiTicketDocument(
      elements: [
        KoiTicketForEachElement(
          listKey: 'orders',
          templates: [
            KoiTicketForEachElement(
              listKey: 'items',
              templates: [KoiTextElement(text: '{{name}}')],
            ),
          ],
        ),
      ],
    );
    final after = const KoiTemplateEngine().expandTicket(before, {
      'orders': [
        {
          'items': [
            {'name': 'A'},
          ],
        },
      ],
    });
    expect(after.elements.single, isA<KoiTextElement>());
  });

  test('P04 template expansion preserves ticket code page', () {
    final after = const KoiTemplateEngine().expandTicket(
      const KoiTicketDocument(elements: [], codePage: KoiCodePage.pc437),
      {},
    );
    expect(after.codePage, KoiCodePage.pc437);
  });

  test(
    'P05 wrong protocol and zero copies return validation failures',
    () async {
      final transport = ProbeTransport();
      final service = KoiPrinterService(
        protocol: KoiCommandProtocol.escPos,
        connectionType: KoiConnectionType.network,
        adapter: KoiNetworkAdapter(transport: transport),
      );
      await service.connect(
        const KoiNetworkConnectionConfig(deviceName: 'A', host: 'a.local'),
      );
      final mismatch = await service.print(
        const KoiLabelDocument(elements: [KoiLabelPrintElement()]),
      );
      final zeroCopies = await service.print(
        const KoiTicketDocument(elements: [KoiTextElement(text: 'A')]),
        copies: 0,
      );
      expect(mismatch, isA<KoiPrintFailure>());
      expect(zeroCopies, isA<KoiPrintFailure>());
      expect(transport.connections.single.writes, isEmpty);
      await service.dispose();
    },
  );

  testWidgets('P06 generic element editor preserves independent text styling', (
    tester,
  ) async {
    KoiTextElement? updated;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: KoiElementEditor<KoiTextElement>(
            element: const KoiTextElement(
              text: 'A',
              widthSize: KoiTextSize.size2,
              heightSize: KoiTextSize.size3,
              underlineStyle: KoiUnderlineStyle.thick,
            ),
            onChanged: (e) => updated = e,
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextFormField).first, 'B');
    expect(updated!.widthSize, KoiTextSize.size2);
    expect(updated!.heightSize, KoiTextSize.size3);
    expect(updated!.underlineStyle, KoiUnderlineStyle.thick);
  });

  test('E01 document dimensions and identity retained on manifest load', () {
    const manifest = KoiTemplateManifest(
      id: 'x',
      name: 'X',
      version: 7,
      document: KoiTicketDocument(
        name: 'doc',
        paperSize: KoiPaperSize.mm58,
        codePage: KoiCodePage.pc437,
        elements: [KoiTextElement(text: 'A')],
      ),
      groups: [KoiTemplateGroup(label: 'G')],
    );
    final state = EditorState();
    state.loadManifest(manifest, [
      EditorElement(
        id: 'a',
        element: const KoiTextElement(text: 'A'),
      ),
    ]);
    state.updatePaperWidthPx(280);
    final doc = state.document as KoiTicketDocument;
    expect(doc.paperSize, KoiPaperSize.mm58);
    expect(doc.codePage, KoiCodePage.pc437);
    expect(doc.name, 'doc');
    expect(state.manifest.version, 7);
    expect(
      state.manifest.resolvedGroups.single.elementIds,
      state.manifest.resolvedElementIds,
    );
    state.dispose();
  });

  test(
    'E02 copyWith preserves setup media, barcode, QR and image settings',
    () {
      final setup = const KoiLabelSetupElement(
        widthMm: 40,
        heightMm: 30,
        paperType: KoiLabelPaperType.blackMark,
        blackMarkMm: 5,
      ).copyWith(widthMm: 50);
      expect(setup.paperType, KoiLabelPaperType.blackMark);
      expect(setup.blackMarkMm, 5);
      final barcode = const KoiPositionedBarcodeElement(
        x: 0,
        y: 0,
        data: '123',
        rotation: 90,
        readable: 0,
      ).copyWith(x: 1);
      expect([barcode.rotation, barcode.readable], [90, 0]);
      final qr = const KoiPositionedQrCodeElement(
        x: 0,
        y: 0,
        data: '123',
        eccLevel: 'H',
        rotation: 90,
      ).copyWith(x: 1);
      expect([qr.eccLevel, qr.rotation], ['H', 90]);
      final image = KoiLabelImageElement(
        x: 0,
        y: 0,
        imageBytes: Uint8List(0),
        width: 50,
        threshold: 80,
        ditherMode: KoiImageDitherMode.floydSteinberg,
      ).copyWith(x: 1, width: null);
      expect(image.threshold, 80);
      expect(image.ditherMode, KoiImageDitherMode.floydSteinberg);
      expect(image.width, isNull);
    },
  );

  testWidgets('E03 ticket foreach preview shows all expanded items', (
    tester,
  ) async {
    final state = EditorState(
      initialElements: [
        EditorElement(
          id: 'loop',
          element: const KoiTicketForEachElement(
            listKey: 'items',
            templates: [KoiTextElement(text: '{{name}}')],
          ),
        ),
      ],
    );
    state.updateMockData({
      'items': [
        {'name': 'AAA'},
        {'name': 'BBB'},
      ],
    });
    state.togglePreviewMode();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(home: Scaffold(body: CenterCanvas())),
      ),
    );
    expect(find.text('AAA'), findsOneWidget);
    expect(find.text('BBB'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });

  testWidgets('E04 empty label foreach preview renders without exception', (
    tester,
  ) async {
    final state = EditorState(
      initialElements: [
        EditorElement(
          id: 'setup',
          element: const KoiLabelSetupElement(widthMm: 40, heightMm: 30),
        ),
        EditorElement(
          id: 'loop',
          element: const KoiLabelForEachElement(
            listKey: 'items',
            templates: [],
          ),
        ),
      ],
    );
    state.togglePreviewMode();
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(home: Scaffold(body: CenterCanvas())),
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });

  testWidgets('E05 unknown variable with nonempty schema remains editable', (
    tester,
  ) async {
    final state = EditorState();
    state.updateSchema([const KoiTemplateField(key: 'known', label: 'Known')]);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: MaterialApp(
          home: Scaffold(
            body: DataBindingField(text: '{{missing}}', onUpdate: (_) {}),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('未解析字段: missing'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });

  testWidgets(
    'E06 undo updates model but synchronizes numeric inspector text',
    (tester) async {
      final state = EditorState(
        initialElements: [
          EditorElement(
            id: 'box',
            element: const KoiLabelBoxElement(
              x: 10,
              y: 20,
              width: 30,
              height: 40,
            ),
          ),
        ],
      );
      state.selectElement('box');
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: state,
          child: const MaterialApp(home: Scaffold(body: RightInspector())),
        ),
      );
      final field = find.byType(TextFormField).first;
      await tester.enterText(field, '99');
      await tester.pump();
      state.undo();
      await tester.pump();
      expect((state.elements.single.element as KoiLabelBoxElement).x, 10);
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).first)
            .controller
            .text,
        '10',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      state.dispose();
    },
  );

  test(
    'P07 pending manager binding cannot create adapter after dispose',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      var created = 0;
      KoiPrinterAdapter? createdAdapter;
      final manager = KoiPrinterManager(
        storage: KoiPrinterStorage(prefs),
        adapterFactory: (_) {
          created++;
          return createdAdapter = KoiNetworkAdapter(
            transport: ProbeTransport(),
          );
        },
      );
      final connecting = manager.connectTicketPrinter(
        const KoiNetworkConnectionConfig(deviceName: 'A', host: 'a.local'),
      );
      manager.dispose();
      await expectLater(connecting, throwsA(isA<StateError>()));
      expect(created, 0);
      await createdAdapter?.dispose();
    },
  );

  testWidgets('E07 data source inserts a positioned label element', (
    tester,
  ) async {
    final state = EditorState()..setExplicitLabelMode(true);
    state.updateSchema([const KoiTemplateField(key: 'id', label: 'ID')]);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(home: Scaffold(body: LeftPalette())),
      ),
    );
    await tester.tap(find.text('数据源'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('插入文本到画布'));
    await tester.pump();
    expect(state.elements.first.element, isA<KoiLabelElement>());
    expect(state.elements.last.element, isA<KoiPositionedTextElement>());
    expect(state.document, isA<KoiLabelDocument>());
    await tester.pumpWidget(const SizedBox.shrink());
    state.dispose();
  });
}

class ProbeTransport implements KoiNetworkTransport {
  final connections = <ProbeConnection>[];
  @override
  Future<KoiNetworkConnection> connect(
    String host,
    int port, {
    required Duration timeout,
  }) async {
    final connection = ProbeConnection();
    connections.add(connection);
    return connection;
  }
}

class ProbeConnection implements KoiNetworkConnection {
  final responses = StreamController<List<int>>.broadcast();
  final writes = <List<int>>[];
  Future<void> Function(List<int>)? onWrite;
  @override
  Stream<List<int>> get input => responses.stream;
  @override
  Future<void> write(List<int> bytes) async {
    writes.add(List<int>.of(bytes));
    await onWrite?.call(bytes);
  }

  @override
  Future<void> flush() async {}
  @override
  Future<void> close() async {
    if (!responses.isClosed) await responses.close();
  }
}
