import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/koi_printer_editor.dart';
import 'package:koi_printer_editor/services/remote_print_client.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../koi_printer/test/mock_printer_adapter.dart';

const Map<KoiCommandProtocol, String> _profiles = {
  KoiCommandProtocol.escPos: 'generic_network_80',
  KoiCommandProtocol.tspl: 'xprinter_xp_365b',
  KoiCommandProtocol.cpcl: 'gainscha_gp_3120tu',
  KoiCommandProtocol.zpl: 'zpl_203_tcp',
};
const KoiPaperSize _narrowTicket = KoiPaperSize.mm58;

KoiTemplateManifest _manifest(
  KoiCommandProtocol protocol, {
  bool invalid = false,
  bool wrongDpi = false,
}) {
  final source = KoiTemplateManifest(
    id: protocol.name,
    name: 'Offline proof',
    schema: const [KoiTemplateField(key: 'note', label: 'Note')],
    mockData: const {'note': ''},
    document: protocol == KoiCommandProtocol.escPos
        ? KoiTicketDocument(
            paperSize: KoiPaperSize.mm80,
            elements: [
              const KoiTextElement(text: 'FIRST{{note}}'),
              const KoiTextElement(text: 'SECOND'),
              if (invalid)
                const KoiBarcodeElement(
                  type: KoiBarcodeType.jan13,
                  data: '4006381333932',
                ),
            ],
          )
        : KoiLabelDocument(
            elements: [
              KoiLabelSetupElement(
                widthMm: 80,
                heightMm: 50,
                dpi: wrongDpi ? 300 : 203,
              ),
              const KoiPositionedTextElement(
                x: 24,
                y: 24,
                text: 'FIRST{{note}}',
              ),
              if (protocol == KoiCommandProtocol.zpl)
                const KoiLabelLineElement(x: 25, y: 60, width: 20, height: 2),
              const KoiLabelPrintElement(),
              const KoiPositionedTextElement(x: 24, y: 24, text: 'SECOND'),
              if (protocol == KoiCommandProtocol.zpl)
                const KoiLabelLineElement(x: 34, y: 60, width: 20, height: 2),
              if (invalid)
                const KoiPositionedQrCodeElement(
                  x: 635,
                  y: 24,
                  cellSize: 2,
                  data: 'AUDIT',
                ),
              const KoiLabelPrintElement(),
            ],
          ),
  );
  final legacy = source.toJson()
    ..remove('manifestVersion')
    ..remove('elementIds');
  return KoiTemplateManifest.fromJson(legacy);
}

// Expected byte fragments are from the manuals, independent of either path.
(KoiPrintDocument, String) _protocolFixture(KoiCommandProtocol protocol) =>
    switch (protocol) {
      KoiCommandProtocol.tspl => (
        const KoiLabelDocument(
          elements: [
            KoiLabelSetupElement(widthMm: 50, heightMm: 25),
            KoiPositionedTextElement(
              x: 10,
              y: 10,
              text: '@1',
              font: '3',
              tsplDeviceExpression: true,
            ),
            KoiLabelPrintElement(),
          ],
        ),
        'TEXT 10,10,"3",0,1,1,@1\r\n',
      ),
      KoiCommandProtocol.zpl => (
        const KoiLabelDocument(
          elements: [
            KoiLabelSetupElement(
              widthMm: 80,
              heightMm: 50,
              zplBarcodeHeight: 193,
            ),
            KoiPositionedBarcodeElement(
              x: 40,
              y: 40,
              data: '1234',
              readable: 0,
              inheritZplHeight: true,
            ),
            KoiLabelPrintElement(),
          ],
        ),
        '^BY2,2.0,193^BCN,,N,N,N,N',
      ),
      KoiCommandProtocol.cpcl => (
        const KoiLabelDocument(
          elements: [
            KoiLabelSetupElement(
              widthMm: 50,
              heightMm: 25,
              cpclSensor: KoiCpclSensor.bar,
              cpclSensorThreshold: 0,
            ),
            KoiLabelPrintElement(),
          ],
        ),
        'BAR-SENSE 0\r\n',
      ),
      KoiCommandProtocol.escPos => (
        const KoiTicketDocument(
          paperSize: _narrowTicket,
          elements: [
            KoiBarcodeElement(data: '{C0012'),
          ],
        ),
        '\x1d\x6b\x49\x06{C0012',
      ),
    };

void main() {
  testWidgets('explicit 80 mm paper fails preview and SDK on a 384 dot head', (
    tester,
  ) async {
    const profile = KoiPrinterProfile(
      id: 'narrow',
      name: 'Narrow',
      vendor: 'Audit',
      protocols: [KoiCommandProtocol.escPos],
      connections: [KoiConnectionType.ble],
      paperWidthMm: 58,
      dotsPerLine: 384,
    );
    final state = EditorState()
      ..loadManifest(
        const KoiTemplateManifest(
          id: 'wide',
          name: 'Wide',
          document: KoiTicketDocument(
            paperSize: KoiPaperSize.mm80,
            elements: [KoiTextElement(text: 'wide paper sample')],
          ),
        ),
      )
      ..setPreviewProfile(profile)
      ..togglePreviewMode();
    addTearDown(state.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: const MaterialApp(home: Scaffold(body: CenterCanvas())),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('exceeds printer printable width'),
      findsOneWidget,
    );
    expect(find.text('wide paper sample'), findsNothing);
    final adapter = MockPrinterAdapter(initialState: KoiConnectionState.ready);
    final queue = KoiPrintJobQueue(adapter: adapter);
    addTearDown(adapter.dispose);
    addTearDown(queue.close);
    final result = await queue.submit(
      KoiPrintRequest(documents: [state.document]),
      profile: profile,
    );
    expect(
      (result as KoiPrintFailure).error,
      contains('exceeds printer printable width'),
    );
    final issue = result.diagnostics.single;
    expect(issue.code, 'paperWidth');
    expect(issue.property, 'paperSize');
    expect(find.text(issue.toString()), findsOneWidget);
    final receiver = KoiRemotePrintController(
      submit: (request) => queue.submit(request, profile: profile),
      cancel: queue.cancel,
    );
    final replies = <Map<String, dynamic>>[];
    await receiver.handle({
      'protocolVersion': 2,
      'type': 'print',
      'requestId': 'wide',
      'manifest': state.manifest.toJson(),
      'options': {'protocol': 'escPos', 'expectedProfileId': profile.id},
    }, replies.add);
    expect(replies.last['status'], 'failed');
    expect(replies.last['bytesSent'], 0);
    final wire = (replies.last['diagnostics'] as List).single as Map;
    expect(wire['code'], issue.code);
    expect(wire['path'], issue.path);
    expect(wire['property'], issue.property);
    expect(adapter.sendCallCount, 0);
  });

  for (final (protocol, model) in _profiles.entries.map(
    (e) => (e.key, e.value),
  )) {
    testWidgets('${protocol.name} preview, SDK and remote agree offline', (
      tester,
    ) async {
      final manifest = _manifest(protocol);
      final invalid = _manifest(protocol, invalid: true);
      final esc = protocol == KoiCommandProtocol.escPos;
      final profiles = KoiPrinterProfileDb();
      await tester.runAsync(profiles.loadFromAsset);
      final profile = profiles.findById(model)!;
      final state = EditorState()
        ..loadManifest(manifest)
        ..setTargetProtocol(protocol)
        ..setPreviewProfile(profile)
        ..togglePreviewMode();
      if (esc) state.updatePaperSize(_narrowTicket);
      addTearDown(state.dispose);

      Future<void> renderPreview() async {
        await tester.runAsync(() async {
          await tester.pumpWidget(
            ChangeNotifierProvider.value(
              value: state,
              child: const MaterialApp(home: Scaffold(body: CenterCanvas())),
            ),
          );
          for (final future
              in tester.allWidgets.whereType<FutureBuilder<dynamic>>().map(
                (w) => w.future,
              )) {
            if (future != null) {
              await future.timeout(const Duration(seconds: 10));
            }
          }
        });
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      await renderPreview();
      expect(find.textContaining('预览错误'), findsNothing);
      if (protocol == KoiCommandProtocol.zpl) {
        expect(find.byType(Image), findsWidgets);
      } else {
        expect(find.textContaining('FIRST'), findsWidgets);
      }
      if (esc) expect(find.textContaining('SECOND'), findsWidgets);

      late KoiDiagnostic expectedIssue;
      KoiDiagnostic? dpiIssue;
      final invalidCode = switch (protocol) {
        KoiCommandProtocol.escPos => 'barcodeChecksum',
        KoiCommandProtocol.zpl => 'encoding',
        _ => 'qrBounds',
      };
      await tester.runAsync(() async {
        final connection = esc || protocol == KoiCommandProtocol.zpl
            ? KoiConnectionType.network
            : KoiConnectionType.ble;
        MockPrinterAdapter adapter() => MockPrinterAdapter(
          initialState: KoiConnectionState.ready,
          connectionType: connection,
        );
        final direct = adapter();
        final remote = adapter();
        final directQueue = KoiPrintJobQueue(adapter: direct);
        final remoteQueue = KoiPrintJobQueue(adapter: remote);
        final controller = KoiRemotePrintController(
          submit: (request) => remoteQueue.submit(request, profile: profile),
          cancel: remoteQueue.cancel,
        );
        final transport = await HttpServer.bind(
          InternetAddress.loopbackIPv4,
          0,
        );
        final sockets = <WebSocket>[];
        final captures = <String, Object?>{};
        final frames = <Map<String, dynamic>>[];
        final server = transport.listen((http) async {
          final socket = await WebSocketTransformer.upgrade(http);
          sockets.add(socket);
          void reply(Map<String, dynamic> result) {
            if (socket.readyState == WebSocket.open) {
              socket.add(jsonEncode(result));
            }
          }

          socket.listen((raw) async {
            final frame = jsonDecode(raw as String) as Map<String, dynamic>;
            frames.add(frame);
            await controller.handle(frame, reply);
          }, onDone: () => controller.detach(reply));
        });
        final client = KoiRemotePrintClient();
        Future<KoiPrintResult> sdk(KoiTemplateManifest source, int copies) =>
            directQueue.submit(
              KoiPrintRequest(
                documents: [source.document],
                data: source.mockData,
                expectedProfileId: profile.id,
                options: KoiPrintOptions(
                  protocol: protocol,
                  copies: copies,
                  paperSize: esc ? _narrowTicket : null,
                ),
              ),
              profile: profile,
            );
        Future<Map<String, dynamic>> send(
          KoiTemplateManifest source,
          int copies,
          String id,
        ) => client.send(
          Uri.parse('ws://127.0.0.1:${transport.port}'),
          source,
          protocol: protocol,
          copies: copies,
          expectedProfileId: profile.id,
          paperSize: esc ? _narrowTicket : null,
          requestId: id,
        );

        try {
          final expected = await sdk(manifest, 2);
          final actual = await send(esc ? manifest : state.manifest, 2, 'good');
          captures['goodReceipt'] = actual;
          captures['sdkChunks'] = direct.sentChunks;
          captures['remoteChunks'] = remote.sentChunks;
          expect(
            expected,
            isA<KoiPrintSuccess>(),
            reason: '${expected.diagnostics}',
          );
          expect(actual['status'], 'transferred', reason: '$actual');
          expect(actual['bytesSent'], expected.bytesSent);
          expect(remote.sentChunks, direct.sentChunks);
          final jobs = direct.sentChunks
              .map((chunks) => latin1.decode(chunks.expand((c) => c).toList()))
              .toList();
          if (esc) {
            expect(jobs, hasLength(2));
            expect(
              jobs.every(
                (job) =>
                    job.indexOf('FIRST') < job.indexOf('SECOND') &&
                    job.contains('FIRST'),
              ),
              isTrue,
            );
          } else {
            expect(jobs, hasLength(4));
            final (first, second) = protocol == KoiCommandProtocol.zpl
                ? ('^FO25,60', '^FO34,60')
                : ('FIRST', 'SECOND');
            for (final (index, job) in jobs.indexed) {
              expect(job, contains(index.isEven ? first : second));
              expect(job, isNot(contains(index.isEven ? second : first)));
            }
          }
          final sends = direct.sendCallCount;
          final badSdk = await sdk(invalid, 2);
          final badRemote = await send(invalid, 2, 'bad');
          captures['badReceipt'] = badRemote;
          expect(badSdk.bytesSent, 0);
          expect(badRemote['bytesSent'], 0);
          expect(badRemote['status'], 'failed');
          final issues = (badRemote['diagnostics'] as List)
              .cast<Map<String, dynamic>>();
          final sdkIssue = badSdk.diagnostics.singleWhere(
            (issue) => issue.code == invalidCode,
          );
          final wireIssue = issues.singleWhere(
            (issue) => issue['code'] == invalidCode,
          );
          expectedIssue = sdkIssue;
          expect(wireIssue['path'], sdkIssue.path);
          expect(wireIssue['property'], sdkIssue.property);
          expect(wireIssue['message'], sdkIssue.message);
          if (protocol == KoiCommandProtocol.tspl ||
              protocol == KoiCommandProtocol.cpcl) {
            expect(sdkIssue.path, 'documents[0].pages[1].elements[2]');
          }
          if (!esc) {
            final mismatch = _manifest(protocol, wrongDpi: true);
            final dpiSdk = await sdk(mismatch, 1);
            final dpiRemote = await send(mismatch, 1, 'dpi');
            dpiIssue = dpiSdk.diagnostics.single;
            expect(dpiSdk.diagnostics.single.code, 'dpiMismatch');
            expect(
              (dpiRemote['diagnostics'] as List)
                  .cast<Map<String, dynamic>>()
                  .single['code'],
              'dpiMismatch',
            );
          }
          expect(direct.sendCallCount, sends);
          expect(remote.sendCallCount, sends);
          final (document, fragment) = _protocolFixture(protocol);
          final editor = EditorState()
            ..loadManifest(
              KoiTemplateManifest(
                id: 'conformance',
                name: 'Control',
                document: document,
              ),
            )
            ..setTargetProtocol(protocol)
            ..setPreviewProfile(profile);
          if (protocol == KoiCommandProtocol.tspl) {
            editor.setTsplPreviewValue('@1', '0007');
          }
          final saved = editor.manifest.toJsonString();
          editor.dispose();
          expect(saved, isNot(contains('0007')));
          final restored = KoiTemplateManifest.fromJsonString(saved);
          final output = await sdk(restored, 1);
          expect(
            output,
            isA<KoiPrintSuccess>(),
            reason: '${output.diagnostics}',
          );
          final receipt = await send(restored, 1, 'conformance');
          expect(receipt['status'], 'transferred', reason: '$receipt');
          for (final adapter in [direct, remote]) {
            expect(adapter.sendCallCount, sends + 1);
            final wire = latin1.decode(
              adapter.sentChunks.last.expand((c) => c).toList(),
            );
            expect(wire, contains(fragment));
            if (protocol == KoiCommandProtocol.tspl) {
              expect(wire, isNot(contains('0007')));
            }
          }
        } on Object {
          if (Platform.environment['KOI_PRINTER_EVIDENCE_DIR']
              case final path?) {
            final output = Directory(path)..createSync(recursive: true);
            File('${output.path}/${protocol.name}-entry-points.json')
                .writeAsStringSync(
                  const JsonEncoder.withIndent('  ').convert({
                    'frames': frames,
                    ...captures,
                  }),
                );
          }
          rethrow;
        } finally {
          await client.close();
          await Future.wait(sockets.map((socket) => socket.close()));
          await transport.close(force: true);
          await server.cancel();
          await directQueue.close();
          await remoteQueue.close();
          await direct.dispose();
          await remote.dispose();
        }
      });

      state.loadManifest(invalid);
      await renderPreview();
      expect(find.text(expectedIssue.toString()), findsOneWidget);
      if (!esc) {
        state.loadManifest(_manifest(protocol, wrongDpi: true));
        await renderPreview();
        expect(find.text(dpiIssue!.toString()), findsOneWidget);
      }
    });
  }
}
