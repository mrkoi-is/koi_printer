import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

import 'mock_printer_adapter.dart';

const profile = KoiPrinterProfile(
  id: 'test',
  name: 'Test',
  vendor: 'TSC',
  protocols: [KoiCommandProtocol.tspl],
  connections: [KoiConnectionType.ble],
);
const KoiCompatibilityMode strict = KoiCompatibilityMode.strict;
const KoiCompatibilityMode compatible = KoiCompatibilityMode.compatible;

KoiLabelDocument label(String text, {bool expression = true}) =>
    KoiLabelDocument(
      elements: [
        const KoiLabelSetupElement(widthMm: 50, heightMm: 25),
        KoiPositionedTextElement(
          x: 5,
          y: 10,
          font: '3',
          text: text,
          tsplDeviceExpression: expression,
        ),
        const KoiLabelPrintElement(),
      ],
    );

KoiFirmwareBinding version(
  String value, {
  String id = 'ABC',
  bool automatic = false,
}) => KoiFirmwareBinding(
  deviceId: id,
  profileId: 'test',
  version: value,
  source: automatic ? KoiFirmwareSource.device : KoiFirmwareSource.manual,
  confirmedAt: DateTime.utc(2026),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('TSPL EZ documented version boundaries are independent', () {
    for (final (element, min) in <(KoiLabelElement, int)>[
      (const KoiLabelEllipseElement(x: 0, y: 0, width: 40, height: 30), 91),
      (
        const KoiPositionedTextElement(
          x: 1,
          y: 1,
          text: 'ABC',
          font: '3',
          tsplAlignment: 1,
        ),
        73,
      ),
      (
        const KoiLabelBlockTextElement(
          x: 1,
          y: 1,
          width: 100,
          height: 50,
          text: 'ABC',
          align: 2,
        ),
        73,
      ),
      for (final font in [
        '1.EFT',
        '2.EFT',
        '3.EFT',
        '4.EFT',
        '5.EFT',
        'A.FNT',
        'B.FNT',
        'D.FNT',
        'E8.FNT',
        'F.FNT',
        'G.FNT',
        'H8.FNT',
        'GS.FNT',
      ])
        (KoiPositionedTextElement(x: 1, y: 1, text: 'ABC', font: font), 80),
    ]) {
      Iterable<String> errors(String v, KoiCompatibilityMode mode) =>
          koiCompatibilityIssues(
            KoiLabelDocument(elements: [element]),
            KoiCommandProtocol.tspl,
            mode: mode,
            profileId: 'test',
            firmware: version(v),
          ).where((d) => d.isError).map((d) => d.code);
      expect(errors('V6.${min - 1} EZ', compatible), ['unsupportedFirmware']);
      expect(errors('V6.$min EZ', strict), isEmpty);
      expect(errors('V6.$min.1EZ', strict), isEmpty);
      expect(errors('VA1.97', strict), ['unknownFirmware']);
      expect(errors('VA1.97', compatible), isEmpty);
    }
  });
  late MockPrinterAdapter adapter;
  late KoiPrintJobQueue queue;
  setUp(() {
    adapter = MockPrinterAdapter(initialState: KoiConnectionState.ready);
    queue = KoiPrintJobQueue(adapter: adapter);
    addTearDown(adapter.dispose);
    addTearDown(queue.close);
  });
  Future<KoiPrintResult> send(String field, KoiCompatibilityMode mode) =>
      queue.submit(
        KoiPrintRequest(
          documents: [label('@1'), label(field)],
          options: KoiPrintOptions(
            protocol: KoiCommandProtocol.tspl,
            previewDifferencesConfirmed: true,
            compatibility: mode,
          ),
        ),
        profile: profile,
      );
  test(
    'Strict preview confirmation is separate from firmware support',
    () async {
      queue.bindFirmware(version('V6.74 EZ'));
      final job = KoiPrintRequest(
        documents: [label('@56')],
        options: const KoiPrintOptions(
          protocol: KoiCommandProtocol.tspl,
          compatibility: strict,
        ),
      );
      final refused = await queue.submit(job, profile: profile);
      expect(refused.diagnostics.last.code, 'previewConfirmationRequired');
      expect(adapter.sentChunks, isEmpty);
      final approved = await queue.submit(
        KoiPrintRequest(
          documents: job.documents,
          options: job.options.copyWith(previewDifferencesConfirmed: true),
        ),
        profile: profile,
      );
      expect(approved.status, 'transferred');
      expect(
        approved.diagnostics.any((d) => d.code == 'previewFontDifference'),
        isTrue,
      );
      final original = adapter.sentChunks.single;
      await queue.submit(
        KoiPrintRequest(documents: job.documents),
        profile: profile,
      );
      expect(adapter.sentChunks.last, original);
    },
  );
  for (final mode in KoiCompatibilityMode.values) {
    test(
      'Older firmware rejects entire job before first write: $mode',
      () async {
        queue.bindFirmware(version('V6.73 EZ'));
        final result = await send('@55+"-"+@56', mode);
        expect(result.diagnostics.last.code, 'unsupportedFirmware');
        expect(adapter.sentChunks, isEmpty);
      },
    );
    test('Unknown firmware and expression literals: $mode', () async {
      queue.bindFirmware(version('V6.74 OTHER'));
      final result = await send('@60', mode);
      expect(
        result.diagnostics.any((d) => d.code == 'unknownFirmware'),
        isTrue,
      );
      expect(adapter.sentChunks.isEmpty, mode == strict);
      expect((await send('"@60"+@50', mode)).status, 'transferred');
    });
  }
  test('TSC 3.0 page 269 covers both sides of each counter boundary', () {
    for (final (v, last) in [
      ('V6.36 EZ', 50),
      ('V6.37 EZ', 55),
      ('V6.73 EZ', 55),
      ('V6.74 EZ', 60),
    ]) {
      for (var i = 50; i <= 60; i++) {
        final issues = koiCompatibilityIssues(
          label('@$i'),
          KoiCommandProtocol.tspl,
          mode: strict,
          profileId: 'test',
          firmware: version(v),
        );
        expect(
          issues.where((d) => d.isError).isEmpty,
          i <= last,
          reason: '$v @$i',
        );
      }
    }
  });
  test('Device observations take priority until identity changes', () async {
    queue
      ..bindFirmware(version('V6.73 EZ'))
      ..bindFirmware(version('V6.74 EZ', automatic: true));
    expect(() => queue.bindFirmware(version('V6.73 EZ')), throwsStateError);
    expect((await send('@56', strict)).status, 'transferred');
    expect(
      () => queue.bindFirmware(version('V6.74 EZ', id: 'other')),
      throwsStateError,
    );
    expect(
      (await send('@56', strict)).diagnostics.last.code,
      'unknownFirmware',
    );
  });
  for (final local in KoiCompatibilityMode.values) {
    for (final type in ['print', 'printStrict']) {
      test(
        'Receiver $local and sender $type select strongest policy',
        () async {
          final controller = KoiRemotePrintController(
            compatibility: local,
            submit: (r) => queue.submit(r, profile: profile),
            cancel: (_) async {},
          );
          final replies = <Map<String, dynamic>>[];
          final job = {
            'protocolVersion': 2,
            'requestId': 'id',
            'type': type,
            'manifest': KoiTemplateManifest(
              id: 'sample',
              name: 'sample',
              document: label('@56'),
            ).toJson(),
            'options': {'protocol': 'tspl', 'firmware': 'V6.74 EZ'},
          };
          await controller.handle(job, replies.add);
          final allowed = local == compatible && type == 'print';
          expect(adapter.sentChunks.isNotEmpty, allowed);
          expect(replies.last['status'], allowed ? 'transferred' : 'failed');
          final count = adapter.sentChunks.length;
          await controller.handle({
            ...job,
            'type': type == 'print' ? 'printStrict' : 'print',
          }, replies.add);
          expect(replies.last['error'], 'requestId conflict');
          await controller.handle({...job, 'type': 'status'}, replies.add);
          expect(replies.last['status'], allowed ? 'transferred' : 'failed');
          expect(adapter.sentChunks.length, count);
        },
      );
    }
  }
}
