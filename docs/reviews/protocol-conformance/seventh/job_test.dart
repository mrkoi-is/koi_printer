import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

import '../../../../koi_printer/test/mock_printer_adapter.dart';

const profile = KoiPrinterProfile(
  id: 'z',
  name: 'ZT610',
  vendor: 'Zebra',
  protocols: [KoiCommandProtocol.cpcl, KoiCommandProtocol.zpl],
  connections: [KoiConnectionType.ble],
);
const setup = KoiLabelSetupElement(widthMm: 40, heightMm: 40);
const key = 'media.small_label.enhanced_length_calibration';

class Session extends MockPrinterAdapter {
  Session() : super(initialState: KoiConnectionState.ready);
  int generation = 0;
  @override
  int get sessionId => generation;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final builds = File(Platform.environment['KOI_ZT610']!)
      .readAsLinesSync()
      .skip(1)
      .map((r) => r.split('\t'))
      .toList();
  late Session adapter;
  late KoiPrintJobQueue queue;
  setUp(() {
    adapter = Session();
    queue = KoiPrintJobQueue(adapter: adapter);
  });
  tearDown(() async {
    await queue.close();
    await adapter.dispose();
  });
  KoiFirmwareBinding bind(
    String version, {
    KoiFirmwareSource source = KoiFirmwareSource.device,
  }) => KoiFirmwareBinding(
    deviceId: 'local',
    profileId: 'z',
    model: 'ZT610',
    version: version,
    confirmedAt: DateTime.utc(2026),
    source: source,
  );
  for (final cmd in [
    '! U1 getvar "$key"',
    '! U1 setvar "$key" "enabled"',
    '! U1 setvar "$key" "disabled"',
  ]) {
    final doc = KoiLabelDocument(
      elements: [
        setup,
        const KoiLabelPrintElement(),
        KoiRawCommandElement(cmd),
      ],
    );
    test('CPCL $cmd preview and job agree in both modes', () async {
      for (final row in builds) {
        final fw = bind(row[1]);
        queue.bindFirmware(fw);
        for (final mode in KoiCompatibilityMode.values) {
          adapter.sentChunks.clear();
          final opts = KoiPrintOptions(
            protocol: KoiCommandProtocol.cpcl,
            compatibility: mode,
            previewDifferencesConfirmed: true,
          );
          final preview = await KoiPreviewRenderer.prepare(
            document: doc,
            options: opts,
            profile: profile,
            firmware: fw,
          );
          final job = await queue.submit(
            KoiPrintRequest(documents: [doc], options: opts),
            profile: profile,
          );
          final allowed =
              row.last == 'introduced' &&
              mode == KoiCompatibilityMode.compatible;
          expect(
            preview.pages.isNotEmpty,
            allowed,
            reason: '${row[1]} ${preview.diagnostics.map((d) => d.message)}',
          );
          expect(job is KoiPrintSuccess, allowed);
          for (final diagnostics in [job.diagnostics, preview.diagnostics]) {
            expect(
              diagnostics
                  .where((d) => d.code == 'unsupportedFirmware')
                  .map((d) => d.path),
              [if (row.last == 'before') 'documents[0].elements[2]'],
            );
            expect(
              diagnostics.singleWhere((d) => d.code == 'unverifiedRaw').isError,
              mode == KoiCompatibilityMode.strict,
            );
          }
          if (allowed) {
            expect(
              KoiPreviewRenderer.deviceActions(
                preview.pages.single,
                labelProtocol: KoiCommandProtocol.cpcl,
              ),
              ['原始指令的设备效果未模拟'],
            );
            expect(
              ascii.decode(
                adapter.sentChunks.expand((j) => j).expand((c) => c).toList(),
              ),
              endsWith('PRINT\r\n$cmd\r\n'),
            );
          } else {
            expect(adapter.sentChunks, isEmpty);
          }
        }
      }
    });
    test('CPCL $cmd session binding precedence and expiry', () async {
      final job = KoiPrintRequest(
        documents: [doc],
        options: const KoiPrintOptions(protocol: KoiCommandProtocol.cpcl),
      );
      final newer = bind('V96.21.38Z', source: KoiFirmwareSource.manual);
      queue.bindFirmware(newer);
      queue.bindFirmware(bind('V96.21.37Z'));
      expect(() => queue.bindFirmware(newer), throwsStateError);
      expect(await queue.submit(job, profile: profile), isA<KoiPrintFailure>());
      expect(adapter.sentChunks, isEmpty);
      adapter.generation++;
      final unknown = await queue.submit(job, profile: profile);
      expect(
        unknown.diagnostics.any(
          (d) => d.code == 'unknownFirmware' && !d.isError,
        ),
        isTrue,
      );
      queue.bindFirmware(newer);
      final confirmed = await queue.submit(job, profile: profile);
      expect(confirmed, isA<KoiPrintSuccess>());
      expect(
        confirmed.diagnostics.any((d) => d.code == 'unknownFirmware'),
        isFalse,
      );
    });
  }
  test('ZPL field content resembling SGD remains literal', () async {
    const raw = '^XA^FO4,4^FD! U1 getvar "$key"^FS^XZ';
    const doc = KoiLabelDocument(elements: [setup, KoiRawCommandElement(raw)]);
    const options = KoiPrintOptions(protocol: KoiCommandProtocol.zpl);
    final old = bind('V96.21.37Z');
    queue.bindFirmware(old);
    final preview = await KoiPreviewRenderer.prepare(
      document: doc,
      options: options,
      profile: profile,
      firmware: old,
    );
    expect(preview.pages, hasLength(1));
    expect(preview.diagnostics.single.code, 'unverifiedRaw');
    final sent = await queue.submit(
      KoiPrintRequest(documents: [doc], options: options),
      profile: profile,
    );
    expect(sent, isA<KoiPrintSuccess>());
    expect(
      ascii
          .decode(adapter.sentChunks.expand((j) => j).expand((c) => c).toList())
          .trim(),
      raw,
    );
  });
}
