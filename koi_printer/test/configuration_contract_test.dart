import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

import 'mock_printer_adapter.dart';

void main() {
  test(
    'QR encoding resolves job over explicit element over model default',
    () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final queue = KoiPrintJobQueue(adapter: adapter);
      final profile = KoiPrinterProfile.fromJson({
        'id': 'zk',
        'name': 'ZK',
        'protocols': ['escPos'],
        'bestQrStrategy': 'zk',
        'qrEncoding': 'gbk',
      });
      const automatic = KoiQrCodeElement(data: '中文');
      expect(automatic.copyWith(data: 'A').encodingExplicit, isFalse);
      expect(
        (koiTicketElementFromJson(
          koiTicketElementToJson(automatic),
        ) as KoiQrCodeElement).encodingExplicit,
        isFalse,
      );
      final defaultResult = await queue.submit(
        KoiPrintRequest(
          documents: [
            const KoiTicketDocument(elements: [automatic]),
          ],
        ),
        profile: profile,
      );
      expect(defaultResult.status, 'transferred');
      expect(
        adapter.sentChunks.single.expand((c) => c).join(','),
        contains('214,208,206,196'),
      );
      final explicitResult = await queue.submit(
        KoiPrintRequest(
          documents: [
            KoiTicketDocument(
              elements: [automatic.copyWith(encoding: KoiQrEncoding.utf8)],
            ),
          ],
        ),
        profile: profile,
      );
      expect(explicitResult.status, 'failed');
      final override = await queue.submit(
        KoiPrintRequest(
          documents: [
            KoiTicketDocument(
              elements: [automatic.copyWith(encoding: KoiQrEncoding.utf8)],
            ),
          ],
          options: const KoiPrintOptions(qrEncoding: KoiQrEncoding.gbk),
        ),
        profile: profile,
      );
      expect(override.status, 'transferred');
      expect(profile.copyWith(name: 'A').qrEncoding, KoiQrEncoding.gbk);
      expect(profile.copyWith(qrEncoding: null).qrEncoding, isNull);
      expect(
        const KoiPrintOptions(qrEncoding: KoiQrEncoding.gbk)
            .copyWith(qrEncoding: null)
            .qrEncoding,
        isNull,
      );
      await queue.close();
      await adapter.dispose();
    },
  );
  test('explicit model ID wins before BLE negotiation and persists', () async {
    final db = KoiPrinterProfileDb()
      ..loadFromJsonString('''
[
      {"id":"chosen","name":"Chosen","maxMtu":64},
      {"id":"advertised","name":"Advertised","maxMtu":200}
    ]''');
    final adapter = MockPrinterAdapter();
    final service = KoiPrinterService(
      protocol: KoiCommandProtocol.escPos,
      connectionType: KoiConnectionType.ble,
      profileDb: db,
      profileId: 'chosen',
      adapter: adapter,
    );
    await service.connect(
      const KoiBleConnectionConfig(
        deviceName: 'Advertised',
        deviceId: 'device',
      ),
    );
    expect((adapter.config! as KoiBleConnectionConfig).mtu, 64);
    expect(service.matchedProfile!.id, 'chosen');
    final device = KoiDeviceInfo(
      name: 'A',
      config: adapter.config!,
      profileId: 'chosen',
    );
    expect(KoiDeviceInfo.fromJson(device.toJson()).profileId, 'chosen');
    expect(device.copyWith(name: 'B').profileId, 'chosen');
    expect(device.copyWith(profileId: null).profileId, isNull);
    expect(
      () => KoiDeviceInfo.fromMap({'schemaVersion': 3}),
      throwsFormatException,
    );
    await service.dispose();
  });
  test(
    'database replacement is atomic; ambiguous hints do not choose a model',
    () {
      final db = KoiPrinterProfileDb()
        ..loadFromJsonString('''
[
      {"id":"a","name":"One","aliases":["shared"],"characteristicFilter":"abc"},
      {"id":"b","name":"Two","aliases":["shared"],"characteristicFilter":"abc"}
    ]''');
      expect(db.findByName('SHARED'), isNull);
      expect(db.findByCharacteristic('abc123'), isNull);
      expect(db.findByName(' ONE ')!.id, 'a');
      expect(
        () => db.loadFromJsonString(
          '[{"id":"x","name":"X"},{"id":"x","name":"Y"}]',
        ),
        throwsFormatException,
      );
      expect(db.profiles.map((p) => p.id), ['a', 'b']);
      expect(() => db.addProfile(db.profiles.first), throwsFormatException);
      final profile = db.profiles.first.copyWith(
        maxMtu: 64,
        characteristicFilter: 'xyz',
      );
      expect(profile.copyWith(name: 'Changed').maxMtu, 64);
      expect(
        profile.copyWith(maxMtu: null, characteristicFilter: null).maxMtu,
        isNull,
      );
      expect(
        profile.copyWith(characteristicFilter: null).characteristicFilter,
        isNull,
      );
    },
  );
  test('job option overrides may be explicitly cleared', () {
    const options = KoiPrintOptions(
      copies: 3,
      protocol: KoiCommandProtocol.tspl,
      paperSize: KoiPaperSize.mm58,
      qrStrategy: KoiQrRenderStrategy.img,
      cutBehavior: KoiCutBehavior.noCut,
    );
    expect(options.copyWith(copies: 4).paperSize, KoiPaperSize.mm58);
    final cleared = options.copyWith(
      protocol: null,
      paperSize: null,
      qrStrategy: null,
      cutBehavior: null,
    );
    expect(cleared.copies, 3);
    expect(cleared.protocol, isNull);
    expect(cleared.paperSize, isNull);
    expect(cleared.qrStrategy, isNull);
    expect(cleared.cutBehavior, isNull);
  });
}
