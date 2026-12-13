import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

import 'mock_printer_adapter.dart';

const _ticket = KoiTicketDocument(elements: [KoiQrCodeElement(data: 'Sample')]);
const _label = KoiLabelDocument(
  elements: [
    KoiLabelSetupElement(widthMm: 40, heightMm: 30),
    KoiPositionedQrCodeElement(x: 32, y: 32, cellSize: 3, data: 'Sample'),
    KoiLabelPrintElement(),
  ],
);

void main() {
  for (final protocol in KoiCommandProtocol.values) {
    test('$protocol respects a profile without native QR support', () async {
      final profile = KoiPrinterProfile(
        id: 'no-qr',
        name: 'No native QR',
        vendor: 'Test',
        protocols: [protocol],
        connections: const [KoiConnectionType.ble],
        supportsQrCode: false,
      );
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final queue = KoiPrintJobQueue(adapter: adapter);
      addTearDown(adapter.dispose);
      addTearDown(queue.close);
      final ticket = protocol == KoiCommandProtocol.escPos;
      final document = ticket ? _ticket : _label;
      final preview = await KoiPreviewRenderer.prepare(
        document: document,
        profile: profile,
      );
      final result = await queue.submit(
        KoiPrintRequest(documents: [document]),
        profile: profile,
      );
      if (ticket) {
        expect(preview.pages, hasLength(1));
        expect(result, isA<KoiPrintSuccess>());
        expect(
          adapter.sentChunks.single,
          const KoiEscPosRenderer(supportsNativeQr: false)
              .render(_ticket)
              .chunks,
        );
        expect(
          adapter.sentChunks.single,
          isNot(const KoiEscPosRenderer().render(_ticket).chunks),
        );
        return;
      }
      expect(adapter.sendCallCount, 0);
      expect(result, isA<KoiPrintFailure>());
      expect(result.bytesSent, 0);
      expect(preview.pages, isEmpty);
      for (final issue in [
        preview.diagnostics.single,
        result.diagnostics.single,
      ]) {
        expect(issue.code, 'unsupported');
        expect(issue.path, 'documents[0].elements[1]');
        expect(issue.property, 'type');
      }
    });
  }

  test(
    'protocol overrides respect custom renderers and profile capabilities',
    () async {
      const profile = KoiPrinterProfile(
        id: 'tspl',
        name: 'TSPL',
        vendor: 'Test',
        protocols: [KoiCommandProtocol.tspl],
        connections: [KoiConnectionType.ble],
      );
      final db = KoiPrinterProfileDb()..addProfile(profile);
      for (final custom in [true, false]) {
        final adapter = MockPrinterAdapter(
          initialState: KoiConnectionState.ready,
        );
        final service = KoiPrinterService(
          protocol: KoiCommandProtocol.tspl,
          connectionType: KoiConnectionType.ble,
          adapter: adapter,
          profileDb: custom ? null : db,
          profileId: custom ? null : profile.id,
          renderer: custom ? const KoiTsplRenderer() : null,
        );
        addTearDown(service.dispose);
        final binding = service.connect(
          const KoiBleConnectionConfig(deviceName: 'TSPL', deviceId: 'printer'),
        );
        final during = await service.print(_label);
        expect((during as KoiPrintFailure).errorCode, 'disconnected');
        await binding;
        final bad = await service.submit(
          KoiPrintRequest(
            documents: [_label],
            options: const KoiPrintOptions(protocol: KoiCommandProtocol.cpcl),
          ),
        );
        expect(bad, isA<KoiPrintFailure>());
        final issue = bad.diagnostics.single;
        expect(issue.property, 'protocol');
        expect(issue.code, custom ? 'protocolMismatch' : 'unsupported');
        expect(adapter.sendCallCount, isZero);
      }
    },
  );

  test(
    'explicit CPCL overrides the TSPL service default for one job',
    () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final service = KoiPrinterService(
        protocol: KoiCommandProtocol.tspl,
        connectionType: KoiConnectionType.ble,
        adapter: adapter,
      );
      addTearDown(service.dispose);
      final result = await service.submit(
        KoiPrintRequest(
          documents: [_label],
          options: const KoiPrintOptions(protocol: KoiCommandProtocol.cpcl),
        ),
      );
      expect(
        result,
        isA<KoiPrintSuccess>(),
        reason: result is KoiPrintFailure ? result.error : null,
      );
      expect(
        adapter.sentChunks.single,
        const KoiCpclRenderer().render(_label).chunks,
      );
      expect(await service.print(_label), isA<KoiPrintSuccess>());
      expect(
        adapter.sentChunks.last,
        const KoiTsplRenderer().render(_label).chunks,
      );
    },
  );

  test(
    'invalid TCP reconnect preserves the live profile and its QR policy',
    () async {
      const profile = KoiPrinterProfile(
        id: 'audit',
        name: 'Audit',
        vendor: 'Audit',
        protocols: [KoiCommandProtocol.escPos],
        connections: [KoiConnectionType.network],
        bestQrStrategy: KoiQrRenderStrategy.barcode,
      );
      final db = KoiPrinterProfileDb()..addProfile(profile);
      final peer = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(peer.close);
      final service = KoiPrinterService(
        protocol: KoiCommandProtocol.escPos,
        connectionType: KoiConnectionType.network,
        profileDb: db,
        profileId: profile.id,
      );
      final peers = <Socket>[];
      final sub = peer.listen(peers.add);
      addTearDown(() async {
        await service.dispose();
        for (final socket in peers) {
          socket.destroy();
        }
        await sub.cancel();
      });
      await service.connect(
        KoiNetworkConnectionConfig(
          host: '127.0.0.1',
          port: peer.port,
          deviceName: 'audit',
        ),
      );
      expect(service.matchedProfile?.id, profile.id);
      await expectLater(
        service.connect(
          const KoiNetworkConnectionConfig(
            host: '127.0.0.1',
            port: 0,
            deviceName: 'audit',
          ),
        ),
        throwsA(isA<KoiConnectionException>()),
      );
      expect(service.isReady, isTrue);
      expect(service.matchedProfile, same(profile));
      final result = await service.submit(
        KoiPrintRequest(
          documents: [_ticket],
          expectedProfileId: profile.id,
        ),
      );
      expect(
        result,
        isA<KoiPrintSuccess>(),
        reason: result is KoiPrintFailure ? result.error : null,
      );
      expect(
        result.bytesSent,
        const KoiEscPosRenderer()
            .render(
              _ticket,
              context: const KoiRenderContext(
                qrStrategy: KoiQrRenderStrategy.barcode,
              ),
            )
            .chunks
            .expand((c) => c)
            .length,
      );
    },
  );
}
