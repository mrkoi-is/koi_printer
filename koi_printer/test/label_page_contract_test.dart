import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

import 'mock_printer_adapter.dart';

const _setup = KoiLabelSetupElement(widthMm: 40, heightMm: 30);
const _text = KoiPositionedTextElement(x: 10, y: 10, text: 'A');
const _print = KoiLabelPrintElement();

void main() {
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
