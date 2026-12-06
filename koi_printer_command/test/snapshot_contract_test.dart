import 'dart:typed_data';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

void main() {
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
