// 测试: KoiPrinterStorage, KoiDeviceInfo, KoiUserPreferences
import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  // ════════════════════════════════════════════════════════════
  //  KoiDeviceInfo
  // ════════════════════════════════════════════════════════════

  group('KoiDeviceInfo', () {
    test('toMap returns correct map', () {
      const device = KoiDeviceInfo(
        name: 'Printer-1',
        config: KoiBleConnectionConfig(
          deviceName: 'Printer-1',
          deviceId: 'AA:BB:CC:DD:EE:FF',
        ),
      );
      final map = device.toMap();
      expect(map['name'], 'Printer-1');
      expect(map['schemaVersion'], 2);
      expect(map['connectionType'], 'ble');
      expect((map['config'] as Map)['deviceId'], 'AA:BB:CC:DD:EE:FF');
    });

    test('fromMap restores device', () {
      final map = {
        'name': 'Printer-2',
        'schemaVersion': 2,
        'connectionType': 'network',
        'config': {
          'type': 'network',
          'deviceName': 'Printer-2',
          'host': '192.168.1.1',
          'port': 9200,
        },
      };
      final device = KoiDeviceInfo.fromMap(map);
      expect(device.name, 'Printer-2');
      expect(device.address, '192.168.1.1:9200');
      expect(device.connectionType, KoiConnectionType.network);
      expect((device.config as KoiNetworkConnectionConfig).port, 9200);
    });

    test('legacy data is migrated without changing the transport', () {
      final device = KoiDeviceInfo.fromMap({
        'name': 'Printer',
        'address': '192.168.1.1:9101',
        'connectionType': KoiConnectionType.network.index,
      });
      final config = device.config as KoiNetworkConnectionConfig;
      expect(config.host, '192.168.1.1');
      expect(config.port, 9101);
    });

    test(
      'A1-04 legacy network migration preserves IPv6 and explicit ports',
      () {
        for (final (address, host, port) in [
          ('2001:db8::1234', '2001:db8::1234', 9100),
          ('[2001:db8::1234]', '2001:db8::1234', 9100),
          ('[2001:db8::1234]:9201', '2001:db8::1234', 9201),
          ('fe80::1234%en0', 'fe80::1234%en0', 9100),
          ('192.168.1.1:9101', '192.168.1.1', 9101),
          ('label.local', 'label.local', 9100),
          ('label.local:9200', 'label.local', 9200),
        ]) {
          final device = KoiDeviceInfo.fromMap({
            'name': 'Legacy',
            'address': address,
            'connectionType': 'network',
          });
          final restored = KoiDeviceInfo.fromJson(device.toJson());
          final config = restored.config as KoiNetworkConnectionConfig;
          expect((config.host, config.port), (host, port), reason: address);
        }
      },
    );

    test('unknown legacy transport is rejected', () {
      expect(
        () => KoiDeviceInfo.fromMap({'name': 'Printer', 'address': 'addr'}),
        throwsFormatException,
      );
    });

    test('malformed legacy endpoints fail instead of guessing a port', () {
      for (final address in [
        '[2001:db8::a',
        '[2001:db8::a]suffix',
        '[2001:db8::a]:x',
        'label.local:65536',
        ':9100',
      ]) {
        expect(
          () => KoiDeviceInfo.fromMap({
            'name': 'Legacy',
            'address': address,
            'connectionType': 'network',
          }),
          throwsFormatException,
          reason: address,
        );
      }
    });

    test('toJson and fromJson roundtrip', () {
      const original = KoiDeviceInfo(
        name: 'Label Printer',
        config: KoiClassicBluetoothConnectionConfig(
          deviceName: 'Label Printer',
          address: '11:22:33:44',
        ),
      );
      final json = original.toJson();
      final restored = KoiDeviceInfo.fromJson(json);
      expect(restored.name, original.name);
      expect(restored.address, original.address);
      expect(restored.connectionType, original.connectionType);
    });
  });

  // ════════════════════════════════════════════════════════════
  //  KoiPrinterStorage
  // ════════════════════════════════════════════════════════════

  group('KoiPrinterStorage', () {
    late SharedPreferences prefs;
    late KoiPrinterStorage storage;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      storage = KoiPrinterStorage(prefs);
    });

    test('getTicketPrinter returns null when not saved', () {
      expect(storage.getTicketPrinter(), isNull);
    });

    test('saveTicketPrinter and getTicketPrinter roundtrip', () async {
      const device = KoiDeviceInfo(
        name: 'Ticket-1',
        config: KoiBleConnectionConfig(
          deviceName: 'Ticket-1',
          deviceId: 'AA:BB',
        ),
      );
      await storage.saveTicketPrinter(device);
      final loaded = storage.getTicketPrinter();
      expect(loaded, isNotNull);
      expect(loaded!.name, 'Ticket-1');
      expect(loaded.connectionType, KoiConnectionType.ble);
    });

    test('saveTicketPrinter with null removes entry', () async {
      const device = KoiDeviceInfo(
        name: 'Ticket-1',
        config: KoiBleConnectionConfig(
          deviceName: 'Ticket-1',
          deviceId: 'AA:BB',
        ),
      );
      await storage.saveTicketPrinter(device);
      expect(storage.getTicketPrinter(), isNotNull);
      await storage.saveTicketPrinter(null);
      expect(storage.getTicketPrinter(), isNull);
    });

    test('getTicketPrinter handles corrupt JSON', () async {
      await prefs.setString('koi_bind_ticket_printer', 'not-valid-json');
      final loaded = storage.getTicketPrinter();
      expect(loaded, isNull);
    });

    test('getLabelPrinter returns null when not saved', () {
      expect(storage.getLabelPrinter(), isNull);
    });

    test('saveLabelPrinter and getLabelPrinter roundtrip', () async {
      const device = KoiDeviceInfo(
        name: 'Label-1',
        config: KoiNetworkConnectionConfig(
          deviceName: 'Label-1',
          host: '192.168.1.100',
        ),
      );
      await storage.saveLabelPrinter(device);
      final loaded = storage.getLabelPrinter();
      expect(loaded, isNotNull);
      expect(loaded!.name, 'Label-1');
      expect(loaded.connectionType, KoiConnectionType.network);
    });

    test('saveLabelPrinter with null removes entry', () async {
      const device = KoiDeviceInfo(
        name: 'Label-1',
        config: KoiNetworkConnectionConfig(
          deviceName: 'Label-1',
          host: '192.168.1.100',
        ),
      );
      await storage.saveLabelPrinter(device);
      expect(storage.getLabelPrinter(), isNotNull);
      await storage.saveLabelPrinter(null);
      expect(storage.getLabelPrinter(), isNull);
    });

    test('getLabelPrinter handles corrupt JSON', () async {
      await prefs.setString('koi_bind_label_printer', '{bad json');
      final loaded = storage.getLabelPrinter();
      expect(loaded, isNull);
    });
  });

  // ════════════════════════════════════════════════════════════
  //  KoiUserPreferences
  // ════════════════════════════════════════════════════════════

  group('KoiUserPreferences', () {
    late SharedPreferences prefs;
    late KoiUserPreferences userPrefs;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      userPrefs = KoiUserPreferences(prefs);
    });

    // ── 切纸偏好 ──

    test('isCutEnabled returns defaults', () {
      expect(userPrefs.isCutEnabled(KoiCutBehavior.cutPerCopy), true);
      expect(userPrefs.isCutEnabled(KoiCutBehavior.cutAtEnd), true);
      expect(userPrefs.isCutEnabled(KoiCutBehavior.noCut), false);
    });

    test('setCutEnabled persists value', () async {
      await userPrefs.setCutEnabled(
        behavior: KoiCutBehavior.cutPerCopy,
        enabled: false,
      );
      expect(userPrefs.isCutEnabled(KoiCutBehavior.cutPerCopy), false);

      await userPrefs.setCutEnabled(
        behavior: KoiCutBehavior.noCut,
        enabled: true,
      );
      expect(userPrefs.isCutEnabled(KoiCutBehavior.noCut), true);
    });

    // ── 存根类型 ──

    test('stubType defaults to withStub', () {
      expect(userPrefs.stubType, KoiStubType.withStub);
    });

    test('setStubType persists value', () async {
      await userPrefs.setStubType(KoiStubType.none);
      expect(userPrefs.stubType, KoiStubType.none);
    });

    test('switchStubType cycles through enum values', () async {
      // withStub(index=1) → none(index=0)
      await userPrefs.switchStubType();
      expect(userPrefs.stubType, KoiStubType.none);
    });

    test('stubType returns default for out-of-range index', () async {
      await prefs.setInt('koi_stub_type', 999);
      expect(userPrefs.stubType, KoiStubType.withStub);
    });

    // ── 打印样式 ──

    test('printStyle defaults to normal', () {
      expect(userPrefs.printStyle, KoiPrintStyle.normal);
    });

    test('switchPrintStyle cycles through enum values', () async {
      await userPrefs.switchPrintStyle();
      expect(userPrefs.printStyle, KoiPrintStyle.values[1]);
    });

    test('printStyle returns default for out-of-range index', () async {
      await prefs.setInt('koi_print_style', 999);
      expect(userPrefs.printStyle, KoiPrintStyle.normal);
    });

    // ── 标签样式 ──

    test('labelStyle defaults to style1', () {
      expect(userPrefs.labelStyle, KoiLabelStyle.style1);
    });

    test('switchLabelStyle cycles through enum values', () async {
      await userPrefs.switchLabelStyle();
      expect(userPrefs.labelStyle, KoiLabelStyle.values[1]);
    });

    test('labelStyle returns default for out-of-range index', () async {
      await prefs.setInt('koi_label_style', 999);
      expect(userPrefs.labelStyle, KoiLabelStyle.style1);
    });

    // ── 收货联顶部空行 ──

    test('headerEmptyLines defaults to 0', () {
      expect(userPrefs.headerEmptyLines, 0);
    });

    test('setHeaderEmptyLines persists value', () async {
      await userPrefs.setHeaderEmptyLines(5);
      expect(userPrefs.headerEmptyLines, 5);
    });
  });
}
