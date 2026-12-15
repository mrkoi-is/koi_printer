import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

import '../../../../koi_printer/test/mock_printer_adapter.dart';
import '../fifth/paper_contract_test.dart' show capturePaper;

const model = KoiPrinterProfile(
  id: 'j',
  name: 'TM-J2000',
  vendor: 'Epson',
  protocols: [KoiCommandProtocol.escPos],
  connections: [KoiConnectionType.ble],
  escPosCapabilities: KoiEscPosCapabilities(apg1013: KoiEpsonApg1013.j2000),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const bad = [29, 40, 77, 2, 0, 1, 255];
  test('every partition and source offset for GS ( M', () async {
    final adapter = MockPrinterAdapter(initialState: KoiConnectionState.ready);
    final queue = KoiPrintJobQueue(adapter: adapter);
    addTearDown(adapter.dispose);
    addTearDown(queue.close);
    for (var mask = 0; mask < 64; mask++) {
      final parts = <List<int>>[[]];
      for (var i = 0; i < bad.length; i++) {
        parts.last.add(bad[i]);
        if (mask & (1 << i) != 0) parts.add([]);
      }
      for (final mode in KoiCompatibilityMode.values) {
        final options = KoiPrintOptions(
          compatibility: mode,
          previewDifferencesConfirmed: true,
        );
        final doc = KoiTicketDocument(
          elements: [
            const KoiRawBytesElement([]),
            KoiRawBytesElement([27, 64, ...parts.first]),
            for (final part in parts.skip(1)) KoiRawBytesElement(part),
          ],
        );
        final preview = await KoiPreviewRenderer.prepare(
          document: doc,
          profile: model,
          options: options,
        );
        expect(preview.pages, isEmpty);
        final failure = await queue.submit(
          KoiPrintRequest(documents: [doc], options: options),
          profile: model,
        );
        expect(failure, isA<KoiPrintFailure>());
        for (final records in [
          preview.diagnostics,
          (failure as KoiPrintFailure).diagnostics,
        ]) {
          final violation = records.singleWhere(
            (d) => d.code == 'unsupportedParameter',
          );
          expect(violation.path, 'documents[0].elements[1]');
          expect(violation.message, contains('字节偏移 2'));
        }
        expect(adapter.sentChunks, isEmpty);
      }
    }
  });
  test(
    'ESC * and GS v 0 data stays opaque for each density across mode policies',
    () async {
      for (final raster in [true, false]) {
        for (final density
            in raster ? [0, 1, 2, 3, 48, 49, 50, 51] : [0, 1, 32, 33]) {
          final bytes = [
            if (raster) ...[
              29,
              118,
              48,
              density,
              9,
              0,
              1,
              0,
            ] else ...[
              27,
              42,
              density,
              if (density < 32) 9 else 3,
              0,
            ],
            ...bad,
            0,
            0,
          ];
          final doc = KoiTicketDocument(
            elements: [
              for (final byte in bytes) KoiRawBytesElement([byte]),
            ],
          );
          for (final supported in [true, false]) {
            final profile = model.copyWith(
              escPosCapabilities: KoiEscPosCapabilities(
                imageModes: {
                  if (raster == supported)
                    KoiImageRenderMode.raster
                  else
                    KoiImageRenderMode.bitImage,
                },
                apg1013: KoiEpsonApg1013.j2000,
              ),
            );
            final preview = await KoiPreviewRenderer.prepare(
              document: doc,
              profile: profile,
            );
            final errors = preview.diagnostics.where((d) => d.isError);
            expect(preview.pages.isNotEmpty, supported);
            if (supported) {
              expect(errors, isEmpty);
              expect(
                const KoiEscPosRenderer()
                    .render(preview.pages.single)
                    .chunks
                    .single,
                [27, 64, 27, 116, 255, ...bytes],
              );
              expect(
                KoiPreviewRenderer.deviceActions(preview.pages.single),
                List.filled(bytes.length, '原始字节的设备效果未模拟'),
              );
            } else {
              expect(
                errors.single.message,
                contains(raster ? 'GS v 0' : 'ESC *'),
              );
            }
          }
        }
      }
    },
  );
  testWidgets('raw reset has a warning and no invented paper pixels', (
    tester,
  ) async {
    const text = KoiTextElement(text: 'AB');
    const paper = KoiTicketDocument(elements: [text]);
    final original = await capturePaper(
      tester,
      KoiCommandProtocol.escPos,
      paper,
    );
    for (var i = 0; i <= 2; i++) {
      const reset = [27, 64];
      final doc = KoiTicketDocument(
        elements: [
          KoiRawBytesElement(reset.sublist(0, i)),
          KoiRawBytesElement(reset.sublist(i)),
          text,
        ],
      );
      final preview = await KoiPreviewRenderer.prepare(
        document: doc,
        profile: model,
      );
      expect(
        preview.diagnostics.where((d) => d.code == 'unverifiedRaw'),
        hasLength(2),
      );
      final actual = await capturePaper(
        tester,
        KoiCommandProtocol.escPos,
        preview.pages.single,
      );
      expect((actual.width, actual.height), (original.width, original.height));
      expect(actual.argb, original.argb);
    }
  });
}
