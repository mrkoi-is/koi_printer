import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

import 'mock_printer_adapter.dart';

const _setup = KoiLabelSetupElement(widthMm: 40, heightMm: 30);
const _text = KoiPositionedTextElement(x: 10, y: 10, text: 'A');
const _print = KoiLabelPrintElement();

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

  List<String> writes() => [
    for (final chunks in adapter.sentChunks)
      String.fromCharCodes(chunks.expand((bytes) => bytes)),
  ];

  for (final protocol in [KoiCommandProtocol.cpcl, KoiCommandProtocol.tspl]) {
    final cpcl = protocol == KoiCommandProtocol.cpcl;
    final trigger = cpcl ? 'PRINT' : 'PRINT 1';
    test(
      '$protocol completes structured labels without an explicit PRINT',
      () async {
        const doc = KoiLabelDocument(elements: [_setup, _text]);
        final result = await queue.submit(
          KoiPrintRequest(
            documents: [doc],
            options: KoiPrintOptions(protocol: protocol),
          ),
        );
        expect(
          result.status,
          'transferred',
          reason: result.diagnostics.join('\n'),
        );
        expect(writes().single.trimRight(), endsWith(trigger));
        expect(doc.elements, hasLength(2));
        final direct = KoiPrinterFactory.createRenderer(protocol).render(doc);
        expect(
          String.fromCharCodes(direct.expand((chunk) => chunk)),
          writes().single,
        );
      },
    );

    test('$protocol starts a fresh page for each loop item', () async {
      const loop = KoiLabelForEachElement(
        listKey: 'items',
        templates: [
          KoiPositionedTextElement(x: 10, y: 10, text: '{{name}}'),
          _print,
        ],
      );
      const doc = KoiLabelDocument(elements: [_setup, loop]);
      final result = await queue.submit(
        KoiPrintRequest(
          documents: [doc],
          data: const {
            'items': [
              {'name': 'first'},
              {'name': 'second'},
            ],
          },
          options: KoiPrintOptions(protocol: protocol),
        ),
      );
      expect(
        result.status,
        'transferred',
        reason: result.diagnostics.join('\n'),
      );
      final captured = writes();
      expect(captured, hasLength(2));
      for (final (i, name) in ['first', 'second'].indexed) {
        final lines = captured[i].trimRight().split('\r\n');
        expect(lines.first, startsWith(cpcl ? '! 0 200 200 ' : 'SIZE '));
        expect(lines.where((line) => line == trigger), hasLength(1));
        if (!cpcl) expect(lines.indexOf('CLS'), lessThan(lines.length - 2));
        expect(captured[i], contains(name));
        expect(captured[1 - i], isNot(contains(name)));
        expect(lines.last, trigger);
      }
    });

    test(
      '$protocol rejects setup-only jobs without writing a first good label',
      () async {
        final result = await queue.submit(
          KoiPrintRequest(
            documents: const [
              KoiLabelDocument(elements: [_setup, _text]),
              KoiLabelDocument(elements: [_setup]),
            ],
            options: KoiPrintOptions(protocol: protocol),
          ),
        );
        expect(result, isA<KoiPrintFailure>());
        expect(result.bytesSent, isZero);
        expect(writes(), isEmpty);
      },
    );
  }

  for (final protocol in [KoiCommandProtocol.cpcl, KoiCommandProtocol.zpl]) {
    test('$protocol omits default cut but rejects explicit cut', () async {
      final config = KoiPrintConfig(
        renderer: KoiRendererConfig(protocol: protocol),
      ).copyWith(headerEmptyLines: 1);
      const label = KoiLabelDocument(elements: [_setup, _text, _print]);
      final implicit = await queue.enqueue(
        KoiPrintJob(documents: [label], config: config),
      );
      expect(implicit, isA<KoiPrintSuccess>());
      expect(implicit.diagnostics.single.code, 'cutOmitted');
      expect(writes(), hasLength(1));
      expect(writes().single, isNot(contains('CUT')));

      final explicit = await queue.enqueue(
        KoiPrintJob(
          documents: [label],
          config: config.copyWith(cutBehavior: KoiCutBehavior.cutPerCopy),
        ),
      );
      expect(explicit, isA<KoiPrintFailure>());
      expect(explicit.bytesSent, isZero);

      final explicitElement = await queue.enqueue(
        KoiPrintJob(
          documents: const [
            KoiLabelDocument(
              elements: [_setup, _text, KoiLabelCutElement(), _print],
            ),
          ],
          config: config,
        ),
      );
      expect(explicitElement, isA<KoiPrintFailure>());
      expect(explicitElement.bytesSent, isZero);
      expect(writes(), hasLength(1));
    });
  }

  test(
    'CPCL direct rendering honors each page quantity and postfeed before PRINT',
    () {
      final result = const KoiCpclRenderer().render(
        const KoiLabelDocument(
          elements: [
            _setup,
            _text,
            KoiLabelPrintElement(copies: 2),
            KoiLabelFeedElement(dots: 20),
            KoiPositionedTextElement(x: 0, y: 0, text: 'B'),
            KoiLabelPrintElement(copies: 3),
          ],
        ),
      )..throwIfInvalid();
      final output = String.fromCharCodes(result.expand((chunk) => chunk));
      expect(output, contains('! 0 200 200 240 2\r\n'));
      expect(
        output,
        contains('POSTFEED 20\r\nFORM\r\nPRINT\r\n! 0 200 200 240 3\r\n'),
      );
    },
  );

  test(
    'CPCL head width blocks an out-of-bounds QR in SDK and remote jobs',
    () async {
      const profile = KoiPrinterProfile(
        id: 'cpcl-576',
        name: 'CPCL 576',
        vendor: 'Test',
        protocols: [KoiCommandProtocol.cpcl],
        connections: [KoiConnectionType.ble],
      );
      const setup = KoiLabelSetupElement(widthMm: 80, heightMm: 50);
      const qr = KoiPositionedQrCodeElement(
        x: 560,
        y: 20,
        data: 'AUDIT',
        cellSize: 2,
      );
      const doc = KoiLabelDocument(elements: [setup, _text, _print, qr]);
      const options = KoiPrintOptions(protocol: KoiCommandProtocol.cpcl);
      Future<KoiPrintResult> submit(KoiPrintRequest request) =>
          queue.submit(request, profile: profile);

      final local = await submit(
        KoiPrintRequest(documents: [doc], options: options),
      );
      expect(local.diagnostics.single.code, 'qrBounds');
      expect(
        local.diagnostics.single.path,
        'documents[0].pages[1].elements[1]',
      );

      final controller = KoiRemotePrintController(
        submit: submit,
        cancel: queue.cancel,
      );
      final responses = <Map<String, dynamic>>[];
      await controller.handle({
        'protocolVersion': 2,
        'type': 'print',
        'requestId': 'cpcl-wide-qr',
        'manifest': const KoiTemplateManifest(
          id: 'width',
          name: 'Width',
          document: doc,
        ).toJson(),
        'options': {'protocol': 'cpcl', 'expectedProfileId': profile.id},
      }, responses.add);
      expect(responses.last['phase'], 'rejected');
      expect(responses.last['bytesSent'], 0);
      expect(
        responses.last['diagnostics'],
        contains(containsPair('code', 'qrBounds')),
      );
      expect(adapter.sendCallCount, 0);

      final valid = KoiLabelDocument(elements: [setup, qr.copyWith(x: 526)]);
      final output = await submit(
        KoiPrintRequest(documents: [valid], options: options),
      );
      expect(output.status, 'transferred');
      expect(writes().single, contains('PAGE-WIDTH 576\r\n'));
      expect(writes().single, contains('BARCODE QR 526 20 M 2 U 2\r\n'));
    },
  );

  test(
    'label raw PRINT owns framing and is never implicitly replayed',
    () async {
      const doc = KoiLabelDocument(
        elements: [
          _setup,
          _text,
          KoiRawCommandElement('PRINT 1,1'),
        ],
      );
      final result = await queue.submit(KoiPrintRequest(documents: [doc]));
      expect(result.status, 'transferred');
      expect(
        writes().single
            .trimRight()
            .split('\r\n')
            .where((line) => line.startsWith('PRINT')),
        ['PRINT 1,1'],
      );
      const mixed = KoiLabelDocument(
        elements: [_setup, _text, _print, KoiRawCommandElement('PRINT 1,1')],
      );
      expect(const KoiTsplRenderer().render(mixed).isValid, isFalse);
    },
  );

  test('raw TSPL printing omits only implicit extra cuts', () async {
    const doc = KoiLabelDocument(
      elements: [_setup, _text, KoiRawCommandElement('PRINT 1,1')],
    );
    const config = KoiPrintConfig(
      renderer: KoiRendererConfig(protocol: KoiCommandProtocol.tspl),
    );
    final legacy = await queue.enqueue(
      KoiPrintJob(documents: const [doc], config: config),
    );
    final modern = await queue.submit(
      KoiPrintRequest(documents: const [doc]),
      userCutBehavior: KoiCutBehavior.cutPerCopy,
    );
    for (final result in [legacy, modern]) {
      expect(result, isA<KoiPrintSuccess>());
      expect(
        result.diagnostics.map((d) => (d.code, d.isError)),
        [('unverifiedRaw', false), ('cutOmitted', false)],
      );
    }
    expect(writes(), hasLength(2));
    expect(
      writes().every((one) => one.trimRight().endsWith('PRINT 1,1')),
      isTrue,
    );
    expect(writes().any((one) => one.contains('CUT')), isFalse);

    final override = await queue.enqueue(
      KoiPrintJob(
        documents: const [doc],
        config: config.copyWith(cutBehavior: KoiCutBehavior.cutPerCopy),
      ),
    );
    expect(override, isA<KoiPrintFailure>());
    expect(override.bytesSent, isZero);
    expect(writes(), hasLength(2));
  });

  test(
    'legacy ESC/POS cut defaults defer to authored cutter commands',
    () async {
      const before = KoiTextElement(text: 'BEFORE-CUT');
      const after = KoiTextElement(text: 'AFTER-CUT');
      const authored = KoiTicketDocument(
        elements: [
          before,
          KoiCutElement(mode: KoiCutMode.partial, feedLines: 0),
          after,
        ],
      );
      const ordinary = KoiTicketDocument(elements: [before, after]);
      const config = KoiPrintConfig();

      Future<KoiPrintResult> enqueue(
        KoiTicketDocument ticket,
        KoiPrintConfig config,
      ) => queue.enqueue(KoiPrintJob(documents: [ticket], config: config));

      expect(await enqueue(authored, config), isA<KoiPrintSuccess>());
      expect(await enqueue(ordinary, config), isA<KoiPrintSuccess>());
      expect(
        await enqueue(
          authored,
          config.copyWith(cutBehavior: KoiCutBehavior.noCut),
        ),
        isA<KoiPrintSuccess>(),
      );
      final plain = writes();
      expect(plain[0], isNot(contains('\x1dV0')));
      expect(
        plain[0].indexOf('\x1dV1'),
        greaterThan(plain[0].indexOf('BEFORE-CUT')),
      );
      expect(
        plain[0].indexOf('\x1dV1'),
        lessThan(plain[0].indexOf('AFTER-CUT')),
      );
      expect(
        plain[1].indexOf('\x1dV0'),
        greaterThan(plain[1].indexOf('AFTER-CUT')),
      );
      expect(plain[2], isNot(contains('\x1dV')));
    },
  );

  test('explicit CPCL legacy cut is placed inside the final session', () async {
    final result = await queue.submit(
      KoiPrintRequest(
        documents: const [
          KoiLabelDocument(
            elements: [
              _setup,
              _text,
              _print,
              KoiRawCommandElement('! U1 BEEP 1'),
            ],
          ),
        ],
        options: const KoiPrintOptions(
          protocol: KoiCommandProtocol.cpcl,
          copies: 2,
          cutBehavior: KoiCutBehavior.cutAtEnd,
        ),
      ),
      renderer: const KoiCpclRenderer(allowLegacyCut: true),
    );
    expect(result.status, 'transferred');
    expect(writes(), hasLength(2));
    expect(writes().first, isNot(contains('CUT')));
    expect(writes().last, endsWith('CUT\r\nFORM\r\nPRINT\r\n! U1 BEEP 1\r\n'));
  });

  test(
    'ESC/POS cutAtEnd sends one cut across all documents and copies',
    () async {
      final result = await queue.submit(
        KoiPrintRequest(
          documents: const [
            KoiTicketDocument(elements: [KoiTextElement(text: 'A')]),
            KoiTicketDocument(elements: [KoiTextElement(text: 'B')]),
          ],
          options: const KoiPrintOptions(
            copies: 2,
            cutBehavior: KoiCutBehavior.cutAtEnd,
          ),
        ),
      );
      expect(result.status, 'transferred');
      expect(writes().map((write) => write.contains('\x1dV0')), [
        false,
        false,
        false,
        true,
      ]);
    },
  );
}
