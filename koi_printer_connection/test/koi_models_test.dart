import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';

void main() {
  test('BLE config supports separate write and notify UUIDs', () {
    const config = KoiBleConnectionConfig(
      deviceName: 'Printer',
      deviceId: 'ble-1',
      serviceUuid: 'ff00',
      writeCharacteristicUuid: 'ff01',
      notifyCharacteristicUuid: 'ff02',
      mtu: 256,
      autoReconnect: true,
    );

    final copy = config.copyWith(deviceName: 'New printer');
    expect(copy.deviceName, 'New printer');
    expect(copy.deviceId, 'ble-1');
    expect(copy.writeCharacteristicUuid, 'ff01');
    expect(copy.notifyCharacteristicUuid, 'ff02');
    expect(copy.mtu, 256);
    expect(copy.autoReconnect, isTrue);
  });

  test('config maps round-trip with stable transport names', () {
    const configs = <KoiConnectionConfig>[
      KoiBleConnectionConfig(deviceName: 'BLE', deviceId: 'ble-1'),
      KoiClassicBluetoothConnectionConfig(
        deviceName: 'Classic',
        address: 'AA:BB:CC:DD:EE:FF',
        serviceUuid: '00001101-0000-1000-8000-00805F9B34FB',
      ),
      KoiNetworkConnectionConfig(
        deviceName: 'TCP',
        host: 'printer.local',
        port: 9200,
      ),
    ];

    for (final config in configs) {
      final restored = KoiConnectionConfig.fromMap(config.toMap());
      expect(restored.connectionType, config.connectionType);
      expect(restored.deviceName, config.deviceName);
      expect(restored.deviceId, config.deviceId);
    }
  });

  test('config copies preserve all transport-specific fields', () {
    const ble = KoiBleConnectionConfig(
      deviceName: 'BLE',
      deviceId: 'ble-1',
      mtu: 128,
      serviceUuid: 'bad uuid',
      writeCharacteristicUuid: 'ff01',
      notifyCharacteristicUuid: 'ff02',
      autoReconnect: true,
      connectionTimeout: Duration(seconds: 9),
    );
    final bleCopy = ble.copyWith(
      deviceName: 'BLE 2',
      deviceId: 'ble-2',
      mtu: 256,
      serviceUuid: 'ff00',
      writeCharacteristicUuid: 'ff03',
      notifyCharacteristicUuid: 'ff04',
      autoReconnect: false,
      connectionTimeout: const Duration(seconds: 8),
    );
    expect(ble.characteristicUuid, 'ff01');
    expect(bleCopy.deviceName, 'BLE 2');
    expect(bleCopy.deviceId, 'ble-2');
    expect(bleCopy.mtu, 256);
    expect(bleCopy.serviceUuid, 'ff00');
    expect(bleCopy.writeCharacteristicUuid, 'ff03');
    expect(bleCopy.notifyCharacteristicUuid, 'ff04');
    expect(bleCopy.autoReconnect, isFalse);
    expect(bleCopy.connectionTimeout, const Duration(seconds: 8));
    expect(ble.toMap()['serviceUuid'], 'bad uuid');
    final bleDefaults = ble.copyWith();
    expect(bleDefaults.deviceName, ble.deviceName);
    expect(bleDefaults.deviceId, ble.deviceId);
    expect(bleDefaults.mtu, ble.mtu);
    expect(bleDefaults.serviceUuid, ble.serviceUuid);
    expect(bleDefaults.writeCharacteristicUuid, ble.writeCharacteristicUuid);
    expect(bleDefaults.notifyCharacteristicUuid, ble.notifyCharacteristicUuid);

    const classic = KoiClassicBluetoothConnectionConfig(
      deviceName: 'Classic',
      address: 'AA:BB',
      serviceUuid: 'spp',
      mfiProtocol: 'com.example.mfi',
      autoReconnect: true,
      connectionTimeout: Duration(seconds: 7),
    );
    final classicCopy = classic.copyWith(
      deviceName: 'Classic 2',
      address: 'CC:DD',
      serviceUuid: 'other',
      mfiProtocol: 'com.example.other',
      autoReconnect: false,
      connectionTimeout: const Duration(seconds: 6),
    );
    expect(classicCopy.deviceName, 'Classic 2');
    expect(classicCopy.address, 'CC:DD');
    expect(classicCopy.serviceUuid, 'other');
    expect(classicCopy.mfiProtocol, 'com.example.other');
    expect(classicCopy.autoReconnect, isFalse);
    expect(classicCopy.connectionTimeout, const Duration(seconds: 6));
    final classicDefaults = classic.copyWith();
    expect(classicDefaults.deviceName, classic.deviceName);
    expect(classicDefaults.address, classic.address);
    expect(classicDefaults.serviceUuid, classic.serviceUuid);
    expect(classicDefaults.mfiProtocol, classic.mfiProtocol);

    const network = KoiNetworkConnectionConfig(
      deviceName: 'TCP',
      host: 'printer.local',
      port: 9200,
      autoReconnect: true,
      connectionTimeout: Duration(seconds: 4),
    );
    final networkCopy = network.copyWith(
      deviceName: 'TCP 2',
      host: '192.168.1.20',
      port: 9101,
      autoReconnect: false,
      connectionTimeout: const Duration(seconds: 3),
    );
    expect(network.endpoint, 'printer.local:9200');
    expect(networkCopy.deviceName, 'TCP 2');
    expect(networkCopy.host, '192.168.1.20');
    expect(networkCopy.port, 9101);
    expect(networkCopy.autoReconnect, isFalse);
    expect(networkCopy.connectionTimeout, const Duration(seconds: 3));
    final networkDefaults = network.copyWith();
    expect(networkDefaults.deviceName, network.deviceName);
    expect(networkDefaults.host, network.host);
    expect(networkDefaults.port, network.port);
  });

  test('restores legacy and default fields without guessing a transport', () {
    final ble = KoiConnectionConfig.fromMap({
      'type': 'ble',
      'deviceId': 'ble-legacy',
      'characteristicUuid': 'FF01',
      'autoReconnect': true,
      'connectionTimeoutMs': 1200,
    }, defaultDeviceName: 'Legacy BLE');
    expect(ble, isA<KoiBleConnectionConfig>());
    expect(ble.deviceName, 'Legacy BLE');
    expect((ble as KoiBleConnectionConfig).writeCharacteristicUuid, 'FF01');
    expect(ble.autoReconnect, isTrue);

    final classic = KoiConnectionConfig.fromMap({
      'type': 'classicBluetooth',
      'address': 'AA:BB',
    });
    expect(classic.deviceName, 'Unknown printer');
    expect(classic, isA<KoiClassicBluetoothConnectionConfig>());

    final network = KoiConnectionConfig.fromMap({
      'type': 'network',
      'host': 'printer.local',
    });
    expect(network, isA<KoiNetworkConnectionConfig>());
    expect((network as KoiNetworkConnectionConfig).port, 9100);
  });

  test('unknown config types are rejected instead of becoming BLE', () {
    expect(
      () => KoiConnectionConfig.fromMap({
        'type': 'futureTransport',
        'deviceId': 'unknown',
      }),
      throwsFormatException,
    );
  });

  test('discovered device equality uses transport and identifier', () {
    const first = KoiDiscoveredDevice(
      name: 'Printer A',
      deviceId: 'id-1',
      connectionType: KoiConnectionType.ble,
    );
    const second = KoiDiscoveredDevice(
      name: 'Printer B',
      deviceId: 'id-1',
      connectionType: KoiConnectionType.ble,
    );
    expect(first, equals(second));
    expect(first.hashCode, Object.hash('id-1', KoiConnectionType.ble));
    expect(
      first.toString(),
      'KoiDiscoveredDevice(name: Printer A, id: id-1, '
      'type: KoiConnectionType.ble)',
    );
    expect(
      first ==
          const KoiDiscoveredDevice(
            name: 'Printer C',
            deviceId: 'id-2',
            connectionType: KoiConnectionType.ble,
          ),
      isFalse,
    );
    expect(
      first ==
          const KoiDiscoveredDevice(
            name: 'Printer A',
            deviceId: 'id-1',
            connectionType: KoiConnectionType.network,
          ),
      isFalse,
    );
  });
}
