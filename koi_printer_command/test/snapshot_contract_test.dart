import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

void main() {
  test('prepared text stays an overlay when moved and snapshotted', () {
    final image = img.Image(width: 8, height: 1, numChannels: 4)
      ..setPixelRgba(0, 0, 0, 0, 0, 255);
    final png = img.encodePng(image);
    final original = KoiPreparedLabelTextImageElement(
      x: 12,
      y: 20,
      imageBytes: png,
    );
    const setup = KoiLabelSetupElement(widthMm: 40, heightMm: 30);
    final moved = original.translated(4, 5) as KoiPreparedLabelTextImageElement;
    expect((moved.x, moved.y), (16, 25));
    final job = koiSnapshotDocument(
      KoiLabelDocument(elements: [setup, original, moved]),
    ) as KoiLabelDocument;
    expect(job.elements.first, same(setup));
    final frozen = job.elements.last as KoiPreparedLabelTextImageElement;
    expect(frozen.imageBytes, png);
    expect(() => frozen.imageBytes[0] = 0, throwsUnsupportedError);
    png[0] = 0;
    expect(frozen.imageBytes[0], 0x89);
    for (final (oneIsBlack, ink) in [(false, '\x7f'), (true, '\x80')]) {
      final result = KoiTsplRenderer(bitmapOneIsBlack: oneIsBlack).render(job)
        ..throwIfInvalid();
      final wire = latin1.decode(result.expand((chunk) => chunk).toList());
      expect(wire, contains('BITMAP 12,20,1,1,1,$ink\r\n'));
      expect(wire, contains('BITMAP 16,25,1,1,1,$ink\r\n'));
    }
  });

  test('prepared text copy preserves and replaces image settings', () {
    final png = Uint8List.fromList([1]);
    final original = KoiPreparedLabelTextImageElement(
      x: 10,
      y: 20,
      imageBytes: png,
      width: 8,
      ditherMode: KoiImageDitherMode.floydSteinberg,
      threshold: 180,
    );
    final copy = original.copyWith();
    expect(
      (copy.x, copy.y, copy.width, copy.ditherMode, copy.threshold),
      (
        10,
        20,
        8,
        KoiImageDitherMode.floydSteinberg,
        180,
      ),
    );
    expect(copy.imageBytes, same(png));
    final updated = original.copyWith(
      width: null,
      ditherMode: KoiImageDitherMode.threshold,
      threshold: 90,
    );
    expect(
      (updated.width, updated.ditherMode, updated.threshold),
      (
        null,
        KoiImageDitherMode.threshold,
        90,
      ),
    );
  });

  test('invalid persisted fields report their document and element path', () {
    for (final value in <Map<String, dynamic>>[
      {
        'documentType': 'ticket',
        'elements': [
          {'type': 'text', 'text': 9},
        ],
      },
      {
        'documentType': 'label',
        'elements': [
          {'type': 'positionedText', 'x': 'wrong', 'y': 0, 'text': 'A'},
        ],
      },
      {
        'documentType': 'ticket',
        'elements': [
          {'type': 'text', 'align': 'unknown', 'text': 'A'},
        ],
      },
    ]) {
      expect(
        () => koiPrintDocumentFromJson(value),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'source path',
            contains('document: elements[0]'),
          ),
        ),
      );
    }
    expect(
      () => koiPrintDocumentFromJson({'documentType': 'ticket', 'elements': 2}),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'path',
          contains('elements'),
        ),
      ),
    );
  });
  test(
    'snapshot recursively owns collections, raw payloads and image bytes',
    () {
      final image = Uint8List.fromList([1, 2]);
      final raw = [3, 4];
      final qr = [5, 6];
      final elements = <KoiTicketElement>[
        const KoiTicketForEachElement(
          listKey: 'items',
          templates: [KoiTextElement(text: 'A')],
        ),
        const KoiTextRowElement(columns: [KoiTextColumn(text: 'Column')]),
        KoiTicketImageElement(imageBytes: image),
        KoiRawBytesElement(raw),
        KoiQrCodeElement(data: '', rawData: qr),
      ];
      final snapshot = koiSnapshotDocument(
        KoiTicketDocument(elements: elements),
      ) as KoiTicketDocument;
      elements.clear();
      image[0] = 9;
      raw[0] = 9;
      qr[0] = 9;
      expect(snapshot.elements, hasLength(5));
      expect((snapshot.elements[2] as KoiTicketImageElement).imageBytes, [
        1,
        2,
      ]);
      expect((snapshot.elements[3] as KoiRawBytesElement).bytes, [3, 4]);
      expect((snapshot.elements[4] as KoiQrCodeElement).rawData, [5, 6]);
      expect(snapshot.elements.clear, throwsUnsupportedError);
      expect(
        () =>
            (snapshot.elements[0] as KoiTicketForEachElement).templates.clear(),
        throwsUnsupportedError,
      );
      expect(
        () => (snapshot.elements[1] as KoiTextRowElement).columns.clear(),
        throwsUnsupportedError,
      );
      expect(
        () => (snapshot.elements[2] as KoiTicketImageElement).imageBytes[0] = 7,
        throwsUnsupportedError,
      );
    },
  );
  test(
    'snapshot label loops and nested template data reject external mutation',
    () {
      final image = Uint8List.fromList([1]);
      final label = koiSnapshotDocument(
        KoiLabelDocument(
          elements: [
            KoiLabelForEachElement(
              listKey: 'items',
              templates: [KoiLabelImageElement(x: 0, y: 0, imageBytes: image)],
            ),
          ],
        ),
      ) as KoiLabelDocument;
      image[0] = 7;
      expect(
        ((label.elements.single as KoiLabelForEachElement).templates.single
                as KoiLabelImageElement)
            .imageBytes,
        [1],
      );
      final data = <String, dynamic>{
        'rows': [
          <String, dynamic>{'name': 'A'},
        ],
      };
      final frozen = koiSnapshotValue(data)! as Map<String, dynamic>;
      (data['rows'] as List).clear();
      expect(frozen['rows'], hasLength(1));
      expect(() => (frozen['rows'] as List).clear(), throwsUnsupportedError);
    },
  );
  test('legacy defaults carry migration warnings and version 2 '
      'requires complete paper', () {
    final legacy = koiReadPrintDocument({
      'documentType': 'ticket',
      'paperSize': 80,
      'elements': <dynamic>[],
    });
    expect(legacy.diagnostics.map((d) => d.code), [
      'legacyPaperDots',
      'legacyCodePage',
    ]);
    expect(legacy.diagnostics.every((d) => !d.isError), isTrue);
    expect(
      () => koiReadPrintDocument({
        'documentVersion': 2,
        'documentType': 'ticket',
        'elements': <dynamic>[],
      }),
      throwsFormatException,
    );
  });
  test('an explicitly standard QR survives copy/JSON and outranks '
      'profile fallback', () {
    const element = KoiQrCodeElement(
      data: 'A',
      strategy: KoiQrRenderStrategy.normal,
    );
    final restored = koiTicketElementFromJson(
      koiTicketElementToJson(element.copyWith(data: 'B')),
    ) as KoiQrCodeElement;
    expect(restored.strategyExplicit, isTrue);
    final result = const KoiEscPosRenderer().render(
      KoiTicketDocument(elements: [restored]),
      context: const KoiRenderContext(qrStrategy: KoiQrRenderStrategy.img),
    )..throwIfInvalid();
    expect(result.expand((c) => c).join(','), contains('29,40,107'));
  });
}
