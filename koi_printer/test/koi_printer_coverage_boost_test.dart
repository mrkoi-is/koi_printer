import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer/src/koi_print_document_copies.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'mock_printer_adapter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('KoiPrintConfig & KoiRendererConfig coverage boost', () {
    test('KoiRendererConfig copyWith and default values', () {
      const config = KoiRendererConfig();
      expect(config.protocol, KoiCommandProtocol.escPos);
      expect(config.qrStrategy, KoiQrRenderStrategy.normal);

      final modified = config.copyWith(
        protocol: KoiCommandProtocol.tspl,
        qrStrategy: KoiQrRenderStrategy.zk,
      );
      expect(modified.protocol, KoiCommandProtocol.tspl);
      expect(modified.qrStrategy, KoiQrRenderStrategy.zk);

      final unchanged = config.copyWith();
      expect(unchanged.protocol, KoiCommandProtocol.escPos);
      expect(unchanged.qrStrategy, KoiQrRenderStrategy.normal);
    });

    test('KoiPrintConfig copyWith covers all fields', () {
      const initial = KoiPrintConfig();
      final updated = initial.copyWith(
        deviceRole: KoiDeviceRole.labelPortable,
        paperSize: KoiPaperSize.mm58,
        renderer: const KoiRendererConfig(protocol: KoiCommandProtocol.cpcl),
        cutBehavior: KoiCutBehavior.noCut,
        printStyle: KoiPrintStyle.large,
        labelStyle: KoiLabelStyle.style3,
        delayProfile: KoiDelayProfile.table2018,
        stubType: KoiStubType.none,
        headerEmptyLines: 3,
        copies: 5,
      );

      expect(updated.deviceRole, KoiDeviceRole.labelPortable);
      expect(updated.paperSize, KoiPaperSize.mm58);
      expect(updated.renderer.protocol, KoiCommandProtocol.cpcl);
      expect(updated.cutBehavior, KoiCutBehavior.noCut);
      expect(updated.printStyle, KoiPrintStyle.large);
      expect(updated.labelStyle, KoiLabelStyle.style3);
      expect(updated.delayProfile, KoiDelayProfile.table2018);
      expect(updated.stubType, KoiStubType.none);
      expect(updated.headerEmptyLines, 3);
      expect(updated.copies, 5);

      final same = initial.copyWith();
      expect(same.deviceRole, initial.deviceRole);
      expect(same.paperSize, initial.paperSize);
      expect(same.copies, initial.copies);
    });

    test(
      'KoiPrintConfig.fromPreferences applies cut enabled and disabled',
      () async {
        SharedPreferences.setMockInitialValues({
          'cut_behavior': 'cut_per_copy',
          'koi_cut_0': true,
          'koi_print_style': KoiPrintStyle.large.index,
          'koi_label_style': KoiLabelStyle.style2.index,
          'koi_stub_type': KoiStubType.none.index,
          'koi_header_empty_lines': 2,
        });
        final prefs1 = await SharedPreferences.getInstance();
        final userPrefs1 = KoiUserPreferences(prefs1);
        final config1 = KoiPrintConfig.fromPreferences(userPrefs1);
        expect(config1.cutBehavior, KoiCutBehavior.cutPerCopy);
        expect(config1.printStyle, KoiPrintStyle.large);
        expect(config1.labelStyle, KoiLabelStyle.style2);
        expect(config1.stubType, KoiStubType.none);
        expect(config1.headerEmptyLines, 2);

        await userPrefs1.setCutEnabled(
          behavior: KoiCutBehavior.cutPerCopy,
          enabled: false,
        );
        final config2 = KoiPrintConfig.fromPreferences(userPrefs1);
        expect(config2.cutBehavior, KoiCutBehavior.noCut);
      },
    );

    test('KoiPrintConfig.applyProfile handles null and non-null profile', () {
      const config = KoiPrintConfig();
      expect(config.applyProfile(null), same(config));

      const profile = KoiPrinterProfile(
        id: 'p1',
        name: 'TestPrinter',
        vendor: 'TestBrand',
        protocols: [KoiCommandProtocol.tspl],
        connections: [KoiConnectionType.ble],
        paperWidthMm: 72,
        bestQrStrategy: KoiQrRenderStrategy.zk,
        delayProfile: KoiDelayProfile.table2021,
      );
      final applied = config.applyProfile(profile);
      expect(applied.renderer.qrStrategy, KoiQrRenderStrategy.zk);
      expect(applied.delayProfile, KoiDelayProfile.table2021);
      expect(applied.paperSize.widthDots, 576);
      expect(applied.paperSize.widthMm, 72);
    });
  });

  group('normalizeKoiPrintDocumentCopies coverage boost', () {
    test('returns non-label document unmodified', () {
      const ticket = KoiTicketDocument(
        elements: [
          KoiTextElement(text: 'Ticket Text'),
        ],
      );
      final normalized = normalizeKoiPrintDocumentCopies(ticket);
      expect(normalized, same(ticket));
    });

    test(
      'normalizes nested KoiLabelForEachElement containing print element',
      () {
        const label = KoiLabelDocument(
          elements: [
            KoiLabelSetupElement(widthMm: 50, heightMm: 30),
            KoiLabelForEachElement(
              listKey: 'items',
              templates: [
                KoiPositionedTextElement(x: 10, y: 10, text: 'Item'),
                KoiLabelPrintElement(copies: 4, sets: 2),
              ],
            ),
            KoiLabelPrintElement(copies: 2),
          ],
        );

        final normalized =
            normalizeKoiPrintDocumentCopies(label) as KoiLabelDocument;
        expect(normalized.elements.length, 3);
        final forEach = normalized.elements[1] as KoiLabelForEachElement;
        expect(forEach.templates.length, 2);
        expect(forEach.templates[0], isA<KoiPositionedTextElement>());
        final innerPrint = forEach.templates[1] as KoiLabelPrintElement;
        expect(innerPrint.copies, 1);
        expect(innerPrint.sets, 1);

        final outerPrint = normalized.elements[2] as KoiLabelPrintElement;
        expect(outerPrint.copies, 1);
        expect(outerPrint.sets, 1);
      },
    );
  });

  group('KoiPrinterService coverage boost', () {
    test(
      'connect matches profile by deviceName and characteristicFilter',
      () async {
        final db = KoiPrinterProfileDb()
          ..addProfile(
            const KoiPrinterProfile(
              id: 'sp1',
              name: 'SpecialBT',
              vendor: 'BrandX',
              protocols: [KoiCommandProtocol.escPos],
              connections: [KoiConnectionType.ble],
              dotsPerLine: 384,
              paperWidthMm: 48,
              bestQrStrategy: KoiQrRenderStrategy.zk,
              characteristicFilter: '0000ff02',
            ),
          );

        final adapter = MockPrinterAdapter();
        final service = KoiPrinterService(
          adapter: adapter,
          protocol: KoiCommandProtocol.escPos,
          connectionType: KoiConnectionType.ble,
          profileDb: db,
        );
        expect(service.isReady, isFalse);
        expect(service.connectionState, KoiConnectionState.disconnected);

        // Match by characteristic
        await service.connect(
          const KoiBleConnectionConfig(
            deviceName: 'UnknownName',
            deviceId: '00:11:22',
            writeCharacteristicUuid: '0000ff02-0000-1000-8000-00805f9b34fb',
          ),
        );
        expect(service.isReady, isTrue);

        final hwState = await service.queryHardwareState();
        expect(hwState, KoiPrinterHardwareState.ready);

        await service.disconnect();
        expect(service.isReady, isFalse);
      },
    );
  });

  group('KoiPrinterManager coverage boost', () {
    late SharedPreferences sharedPrefs;
    late KoiPrinterStorage storage;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      sharedPrefs = await SharedPreferences.getInstance();
      storage = KoiPrinterStorage(sharedPrefs);
    });

    test('getters, profiles, and hardware query methods '
        'with and without adapters', () async {
      final db = KoiPrinterProfileDb()
        ..addProfile(
          const KoiPrinterProfile(
            id: 'rc1',
            name: 'Receipt80',
            vendor: 'BrandY',
            protocols: [KoiCommandProtocol.escPos],
            connections: [KoiConnectionType.ble],
          ),
        );
      final createdAdapters = <MockPrinterAdapter>[];
      final manager = KoiPrinterManager(
        storage: storage,
        profileDb: db,
        adapterFactory: (_) {
          final adapter = MockPrinterAdapter();
          createdAdapters.add(adapter);
          return adapter;
        },
      );

      expect(manager.ticketProfile, isNull);
      expect(manager.labelProfile, isNull);
      expect(manager.ticketState, KoiConnectionState.disconnected);
      expect(manager.labelState, KoiConnectionState.disconnected);

      // Hardware status when adapter is null returns unknown
      expect(
        await manager.checkTicketStatus(),
        KoiPrinterHardwareState.unknown,
      );
      expect(
        await manager.checkLabelStatus(),
        KoiPrinterHardwareState.unsupported,
      );

      // Profile resolution
      const device = KoiDeviceInfo(
        name: 'Receipt80',
        config: KoiBleConnectionConfig(
          deviceName: 'Receipt80',
          deviceId: '11:22',
        ),
      );
      expect(manager.resolveProfile(device)?.name, 'Receipt80');

      // Direct connect resolves the appropriate adapter when none was injected.
      await manager.connectTicketPrinter(device.config);
      await manager.connectLabelPrinter(device.config);
      expect(createdAdapters, hasLength(2));
      expect(manager.ticketState, KoiConnectionState.ready);
      expect(manager.labelState, KoiConnectionState.ready);

      // Now set adapters and check status
      final tAdapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final lAdapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      manager
        ..setTicketAdapter(tAdapter)
        ..setLabelAdapter(lAdapter);

      expect(manager.ticketState, KoiConnectionState.ready);
      expect(manager.labelState, KoiConnectionState.ready);
      expect(await manager.checkTicketStatus(), KoiPrinterHardwareState.ready);
      expect(
        await manager.checkLabelStatus(),
        KoiPrinterHardwareState.unsupported,
      );

      // Connect with valid adapters
      await manager.connectTicketPrinter(device.config);
      await manager.connectLabelPrinter(device.config);
      expect(tAdapter.connectCallCount, 1);
      expect(lAdapter.connectCallCount, 1);

      // Disconnect individual printers
      await manager.disconnectTicketPrinter();
      await manager.disconnectLabelPrinter();
      expect(tAdapter.state, KoiConnectionState.disconnected);
      expect(lAdapter.state, KoiConnectionState.disconnected);

      manager.dispose();
    });

    test(
      'configFromPreferences combines user preferences and profile correctly',
      () {
        final userPrefs = KoiUserPreferences(sharedPrefs);
        final manager = KoiPrinterManager(
          storage: storage,
          preferences: userPrefs,
        );

        const profile = KoiPrinterProfile(
          id: 'lbl1',
          name: 'Label72',
          vendor: 'BrandZ',
          protocols: [KoiCommandProtocol.tspl],
          connections: [KoiConnectionType.ble],
          paperWidthMm: 72,
        );

        final config = manager.configFromPreferences(
          profile: profile,
          deviceRole: KoiDeviceRole.labelDesktop,
          copies: 3,
        );
        expect(config.deviceRole, KoiDeviceRole.labelDesktop);
        expect(config.copies, 3);
        expect(config.paperSize.widthDots, 576);

        // Without preferences
        final managerNoPrefs = KoiPrinterManager(storage: storage);
        final configNoPrefs = managerNoPrefs.configFromPreferences();
        expect(configNoPrefs.copies, 1);
        manager.dispose();
        managerNoPrefs.dispose();
      },
    );

    test('replaces active adapter when binding changes across '
        'Classic, BLE, and Network', () async {
      final manager = KoiPrinterManager(storage: storage);

      // 1. Initial connect Classic BT
      await storage.saveTicketPrinter(
        const KoiDeviceInfo(
          name: 'Classic1',
          config: KoiClassicBluetoothConnectionConfig(
            deviceName: 'Classic1',
            address: '11:22:33:44:55:66',
            mfiProtocol: 'com.printer.protocol',
          ),
        ),
      );
      await manager.connectAll();
      expect(manager.ticketAdapter, isNotNull);
      expect(
        manager.ticketAdapter!.connectionType,
        KoiConnectionType.classicBluetooth,
      );

      // 2. Change to another Classic BT device with different address
      await storage.saveTicketPrinter(
        const KoiDeviceInfo(
          name: 'Classic2',
          config: KoiClassicBluetoothConnectionConfig(
            deviceName: 'Classic2',
            address: 'AA:BB:CC:DD:EE:FF',
            mfiProtocol: 'com.printer.protocol',
          ),
        ),
      );
      await manager.connectAll();
      expect(manager.ticketAdapter!.config!.deviceName, 'Classic2');

      // 3. Change to Network printer
      await storage.saveTicketPrinter(
        const KoiDeviceInfo(
          name: 'NetPrinter',
          config: KoiNetworkConnectionConfig(
            deviceName: 'NetPrinter',
            host: '192.168.1.100',
          ),
        ),
      );
      await manager.connectAll();
      expect(manager.ticketAdapter!.connectionType, KoiConnectionType.network);

      // 4. Change Network port
      await storage.saveTicketPrinter(
        const KoiDeviceInfo(
          name: 'NetPrinter',
          config: KoiNetworkConnectionConfig(
            deviceName: 'NetPrinter',
            host: '192.168.1.100',
            port: 9200,
          ),
        ),
      );
      await manager.connectAll();
      expect(
        (manager.ticketAdapter!.config! as KoiNetworkConnectionConfig).port,
        9200,
      );

      // 5. Change to BLE printer
      await storage.saveTicketPrinter(
        const KoiDeviceInfo(
          name: 'BlePrinter',
          config: KoiBleConnectionConfig(
            deviceName: 'BlePrinter',
            deviceId: 'BLE:01',
          ),
        ),
      );
      await manager.connectAll();
      expect(manager.ticketAdapter!.connectionType, KoiConnectionType.ble);

      // 6. Change BLE MTU
      await storage.saveTicketPrinter(
        const KoiDeviceInfo(
          name: 'BlePrinter',
          config: KoiBleConnectionConfig(
            deviceName: 'BlePrinter',
            deviceId: 'BLE:01',
            mtu: 256,
          ),
        ),
      );
      await manager.connectAll();
      expect(
        (manager.ticketAdapter!.config! as KoiBleConnectionConfig).mtu,
        256,
      );

      manager.dispose();
    });

    test('startAutoConnect and stopAutoConnect cycles', () async {
      final manager = KoiPrinterManager(storage: storage)
        ..startAutoConnect(interval: const Duration(milliseconds: 50));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      manager
        ..stopAutoConnect()
        ..dispose();
    });
  });

  group('KoiPreviewRenderer coverage boost', () {
    testWidgets('renders line element and empty image placeholder in label', (
      tester,
    ) async {
      final doc = KoiLabelDocument(
        elements: [
          const KoiLabelSetupElement(widthMm: 80, heightMm: 50),
          const KoiLabelLineElement(x: 10, y: 10, width: 100, height: 2),
          KoiLabelImageElement(
            x: 20,
            y: 20,
            imageBytes: Uint8List(0),
            width: 80,
          ),
        ],
      );

      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.byType(Stack), findsWidgets);
      expect(find.byIcon(Icons.image), findsOneWidget);
    });

    testWidgets('renders valid non-empty image in positioned label', (
      tester,
    ) async {
      final pngBytes = Uint8List.fromList([
        137,
        80,
        78,
        71,
        13,
        10,
        26,
        10,
        0,
        0,
        0,
        13,
        73,
        72,
        68,
        82,
        0,
        0,
        0,
        1,
        0,
        0,
        0,
        1,
        8,
        2,
        0,
        0,
        0,
        144,
        119,
        83,
        222,
        0,
        0,
        0,
        12,
        73,
        68,
        65,
        84,
        120,
        156,
        99,
        96,
        96,
        96,
        0,
        0,
        0,
        4,
        0,
        1,
        246,
        23,
        56,
        85,
        0,
        0,
        0,
        0,
        73,
        69,
        78,
        68,
        174,
        66,
        96,
        130,
      ]);

      final doc = KoiLabelDocument(
        elements: [
          const KoiLabelSetupElement(widthMm: 60, heightMm: 40),
          KoiLabelImageElement(
            x: 10,
            y: 10,
            imageBytes: pngBytes,
            width: 50,
          ),
        ],
      );

      final widget = KoiPreviewRenderer.build(document: doc, paperWidthPx: 384);
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: widget)));
      expect(find.byType(Image), findsOneWidget);
    });

    testWidgets(
      'renderPositionedElement returns SizedBox for unsupported element',
      (tester) async {
        const unsupported = KoiLabelCutElement();
        final widget = KoiPreviewRenderer.renderPositionedElement(
          unsupported,
          Colors.black,
          1,
        );
        expect(widget, isA<SizedBox>());
      },
    );
  });
}
