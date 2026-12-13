import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:material_ui/material_ui.dart';

import 'mock_printer_adapter.dart';

const _setup = KoiLabelSetupElement(widthMm: 80, heightMm: 50);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('CPCL native and preview text rotate counterclockwise together', () {
    for (final (rotation, expectedY) in [(90, -1.0), (270, 1.0)]) {
      final fields = <KoiLabelElement>[
        KoiPositionedTextElement(x: 80, y: 80, text: 'F', rotation: rotation),
        KoiLabelBlockTextElement(
          x: 80,
          y: 80,
          width: 60,
          height: 80,
          space: 4,
          text: 'F\nL',
          rotation: rotation,
        ),
      ];
      for (final field in fields) {
        final preview = KoiPreviewRenderer.renderPositionedElement(
          field,
          Colors.black,
          1,
          protocol: KoiCommandProtocol.cpcl,
        ) as Positioned;
        expect(
          (preview.child as Transform).transform.entry(1, 0),
          closeTo(expectedY, 0.001),
        );
        final result = const KoiCpclRenderer().render(
          KoiLabelDocument(
            elements: [_setup, field, const KoiLabelPrintElement()],
          ),
        );
        final lines = result.chunks.map(ascii.decode);
        expect(lines, contains('TEXT$rotation 7 0 80 80 F\r\n'));
        if (field is KoiLabelBlockTextElement) {
          final nextX = rotation == 90 ? 108 : 52;
          expect(lines, contains('TEXT$rotation 7 0 $nextX 80 L\r\n'));
        }
      }
    }
  });

  test(
    'TSPL keeps existing two-sided alignment and composes text over a box',
    () async {
      const field = KoiLabelBlockTextElement(
        x: 10,
        y: 12,
        width: 87,
        height: 110,
        space: 2,
        align: 3,
        text: 'A B C D E F G H I\nEND',
      );
      const doc = KoiLabelDocument(
        elements: [
          _setup,
          KoiLabelBoxElement(x: 9, y: 12, width: 92, height: 110),
          field,
          KoiLabelPrintElement(),
        ],
      );
      final prepared = await koiPrepareLabel(
        doc,
        protocol: KoiCommandProtocol.tspl,
      );
      expect(doc.elements[2], same(field));
      final graphic = prepared.elements[2] as KoiPreparedLabelTextImageElement;
      final normalized = koiNormalizeImage(graphic.imageBytes);
      expect(normalized.width, 87);
      expect(normalized.height, greaterThan(24));
      for (final oneIsBlack in [false, true]) {
        final output = KoiTsplRenderer(bitmapOneIsBlack: oneIsBlack)
            .render(prepared);
        expect(output.isValid, isTrue, reason: '${output.diagnostics}');
        expect(
          output.chunks.map(latin1.decode),
          containsAllInOrder([
            startsWith('BOX '),
            startsWith('BITMAP 10,12,11,'),
            startsWith('PRINT '),
          ]),
        );
        final bytes = output.chunks.singleWhere(
          (chunk) => latin1.decode(chunk).startsWith('BITMAP '),
        );
        final prefix = ascii.encode('BITMAP 10,12,11,${normalized.height},1,');
        expect(bytes.take(prefix.length), orderedEquals(prefix));
        final ink = <bool>[];
        final expected = <bool>[];
        for (var y = 0; y < normalized.height; y++) {
          for (var x = 0; x < 88; x++) {
            final set =
                (bytes[prefix.length + y * 11 + x ~/ 8] & (128 >> (x % 8))) !=
                0;
            ink.add(set == oneIsBlack);
            expected.add(x < 87 && normalized.getPixel(x, y).luminance == 0);
          }
        }
        expect(ink, contains(true));
        expect(ink, orderedEquals(expected));
      }
    },
  );

  test('profile-selected host Chinese works on TSPL and CPCL', () async {
    for (final protocol in [KoiCommandProtocol.tspl, KoiCommandProtocol.cpcl]) {
      final renderer = switch (protocol) {
        KoiCommandProtocol.tspl => const KoiTsplRenderer(),
        _ => const KoiCpclRenderer(),
      };
      for (final (dpi, rotation) in [(203, 90), (300, 270)]) {
        const text = KoiPositionedTextElement(x: 100, y: 110, text: '沪 A1');
        final doc = KoiLabelDocument(
          elements: [
            _setup.copyWith(dpi: dpi),
            text.copyWith(rotation: rotation),
            const KoiPositionedTextElement(x: 20, y: 20, text: 'ASCII'),
          ],
        );
        final withoutFallback = await koiPrepareLabel(doc, protocol: protocol);
        expect(withoutFallback.elements[1], isA<KoiPositionedTextElement>());
        final prepared = await koiPrepareLabel(
          doc,
          protocol: protocol,
          rasterizeChinese: true,
        );
        expect(prepared.elements[1], isA<KoiPreparedLabelTextImageElement>());
        expect(prepared.elements[2], same(doc.elements[2]));
        final result = renderer.render(prepared);
        expect(result.isValid, isTrue, reason: '${result.diagnostics}');
        expect(
          result.chunks.map(latin1.decode),
          contains(
            startsWith(
              protocol == KoiCommandProtocol.tspl ? 'BITMAP ' : 'EG ',
            ),
          ),
        );
        if (protocol == KoiCommandProtocol.cpcl) {
          final graphic =
              prepared.elements[1] as KoiPreparedLabelTextImageElement;
          final pixels = koiNormalizeImage(graphic.imageBytes);
          final command = result.chunks
              .map(ascii.decode)
              .singleWhere(
                (line) => line.startsWith('EG '),
              );
          final fields = command.trimRight().split(' ');
          final rowBytes = int.parse(fields[1]);
          expect(int.parse(fields[2]), pixels.height);
          final expected = List<int>.filled(rowBytes * pixels.height, 0);
          for (var y = 0; y < pixels.height; y++) {
            for (var x = 0; x < pixels.width; x++) {
              if (pixels.getPixel(x, y).luminance == 0) {
                expected[y * rowBytes + (x ~/ 8)] |= 0x80 >> (x % 8);
              }
            }
          }
          expect(expected.any((byte) => byte != 0), isTrue);
          expect(
            fields[5],
            expected
                .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
                .join()
                .toUpperCase(),
          );
        }
      }
    }
  });

  test('legacy TSPL justify prepares device-resident font fields', () async {
    const block = KoiLabelBlockTextElement(
      x: 10,
      y: 10,
      width: 152,
      height: 60,
      text: 'A B',
      align: 3,
    );
    for (final (font, height) in [('1', 12), ('WAREHOUSE.TTF', 24)]) {
      final doc = KoiLabelDocument(
        elements: [
          _setup,
          block.copyWith(font: font),
        ],
      );
      final prepared = await koiPrepareLabel(
        doc,
        protocol: KoiCommandProtocol.tspl,
      );
      final graphic = prepared.elements[1] as KoiPreparedLabelTextImageElement;
      expect(koiNormalizeImage(graphic.imageBytes).height, height);
      expect(const KoiTsplRenderer().render(prepared).isValid, isTrue);
      expect((doc.elements[1] as KoiLabelBlockTextElement).font, font);
    }
  });

  testWidgets('public TSPL preview uses the shared host bitmap for justify', (
    tester,
  ) async {
    const document = KoiLabelDocument(
      elements: [
        _setup,
        KoiLabelBlockTextElement(
          x: 10,
          y: 10,
          width: 99,
          height: 104,
          text: 'A B C D E F G',
          align: 3,
        ),
      ],
    );
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: KoiPreviewRenderer.build(
            document: document,
            paperWidthPx: 320,
          ),
        ),
      );
      final preparation = tester.widget<FutureBuilder<KoiLabelDocument>>(
        find.byType(FutureBuilder<KoiLabelDocument>),
      );
      await preparation.future;
    });
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
  });

  test('SDK keeps native and host TSPL pages in request order', () async {
    final adapter = MockPrinterAdapter(initialState: KoiConnectionState.ready);
    final queue = KoiPrintJobQueue(adapter: adapter);
    addTearDown(adapter.dispose);
    addTearDown(queue.close);
    const host = KoiLabelBlockTextElement(
      x: 10,
      y: 10,
      width: 100,
      height: 96,
      text: 'A B C D E F',
      align: 3,
    );
    KoiLabelDocument label(KoiLabelElement field) =>
        KoiLabelDocument(elements: [_setup, field]);
    final result = await queue.submit(
      KoiPrintRequest(
        documents: [
          label(const KoiPositionedTextElement(x: 10, y: 10, text: 'FIRST')),
          label(host),
          label(const KoiPositionedTextElement(x: 10, y: 10, text: 'LAST')),
        ],
        options: const KoiPrintOptions(protocol: KoiCommandProtocol.tspl),
      ),
    );
    expect(result.status, 'transferred', reason: '${result.diagnostics}');
    final pages = adapter.sentChunks.map(
      (chunks) => latin1.decode(chunks.expand((chunk) => chunk).toList()),
    );
    expect(
      pages,
      orderedEquals([
        contains('FIRST'),
        contains('BITMAP 10,10,'),
        contains('LAST'),
      ]),
    );
  });

  test('SDK preserves raw TSPL PRINT after a prepared justify field', () async {
    final adapter = MockPrinterAdapter(initialState: KoiConnectionState.ready);
    final queue = KoiPrintJobQueue(adapter: adapter);
    addTearDown(adapter.dispose);
    addTearDown(queue.close);
    const document = KoiLabelDocument(
      elements: [
        _setup,
        KoiLabelBlockTextElement(
          x: 10,
          y: 10,
          width: 100,
          height: 96,
          text: 'A B C D E F',
          align: 3,
        ),
        KoiRawCommandElement('PRINT 1,1'),
      ],
    );
    final result = await queue.submit(
      KoiPrintRequest(
        documents: const [document],
        options: const KoiPrintOptions(protocol: KoiCommandProtocol.tspl),
      ),
    );
    expect(result.status, 'transferred', reason: '${result.diagnostics}');
    final commands = adapter.sentChunks.single.map(latin1.decode);
    expect(commands, contains(startsWith('BITMAP 10,10,')));
    expect(commands.where((line) => line.startsWith('PRINT ')), [
      'PRINT 1,1\r\n',
    ]);
    expect(commands.last, 'PRINT 1,1\r\n');
  });

  test(
    'SDK rejects a later invalid host label before any device write',
    () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final queue = KoiPrintJobQueue(adapter: adapter);
      addTearDown(adapter.dispose);
      addTearDown(queue.close);
      const block = KoiLabelBlockTextElement(
        x: 10,
        y: 10,
        width: 100,
        height: 96,
        text: 'A B',
        align: 3,
      );
      final result = await queue.submit(
        KoiPrintRequest(
          documents: [
            const KoiLabelDocument(elements: [_setup, block]),
            KoiLabelDocument(
              elements: [
                _setup,
                block.copyWith(text: '\u{10FFFF}'),
              ],
            ),
          ],
          options: const KoiPrintOptions(protocol: KoiCommandProtocol.tspl),
        ),
      );
      expect(result.status, 'failed');
      expect(result.bytesSent, 0);
      expect(adapter.sentChunks, isEmpty);
      expect(
        result.diagnostics.any((item) => item.code == 'missingGlyph'),
        isTrue,
      );
    },
  );
}
