import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';

void main() {
  test(
    'nullable connection hints can be cleared without resetting identity',
    () {
      const ble = KoiBleConnectionConfig(
        deviceName: 'A',
        deviceId: 'id',
        serviceUuid: 's',
        writeCharacteristicUuid: 'w',
        notifyCharacteristicUuid: 'n',
      );
      expect(ble.copyWith(mtu: 64).serviceUuid, 's');
      final cleared = ble.copyWith(
        serviceUuid: null,
        writeCharacteristicUuid: null,
        notifyCharacteristicUuid: null,
      );
      expect(cleared.deviceId, 'id');
      expect(cleared.serviceUuid, isNull);
      expect(cleared.writeCharacteristicUuid, isNull);
      expect(cleared.notifyCharacteristicUuid, isNull);
      const classic = KoiClassicBluetoothConnectionConfig(
        deviceName: 'A',
        address: 'addr',
        serviceUuid: 's',
        mfiProtocol: 'm',
      );
      expect(
        classic.copyWith(serviceUuid: null, mfiProtocol: null).mfiProtocol,
        isNull,
      );
      expect(classic.copyWith(serviceUuid: null).address, 'addr');
    },
  );
  test('invalid identifiers, limits and deadlines fail before I/O', () {
    for (final config in <KoiConnectionConfig>[
      const KoiBleConnectionConfig(deviceName: 'A', deviceId: ''),
      const KoiBleConnectionConfig(deviceName: 'A', deviceId: 'x', mtu: 22),
      const KoiClassicBluetoothConnectionConfig(deviceName: 'A', address: ''),
      const KoiNetworkConnectionConfig(deviceName: 'A', host: '', port: 0),
      const KoiNetworkConnectionConfig(deviceName: 'A', host: 'x', port: 65536),
      const KoiNetworkConnectionConfig(
        deviceName: 'A',
        host: 'x',
        connectionTimeout: Duration.zero,
      ),
    ]) {
      expect(config.validate, throwsA(isA<KoiConnectionException>()));
    }
    const policy = KoiConnectionPolicy(writeTimeout: Duration(seconds: 3));
    expect(
      policy.copyWith(maxRetries: 1).writeTimeout,
      const Duration(seconds: 3),
    );
    for (final invalid in [
      policy.copyWith(writeTimeout: Duration.zero),
      policy.copyWith(operationTimeout: Duration.zero),
      policy.copyWith(maxRetries: -1),
      policy.copyWith(retryDelay: const Duration(seconds: -1)),
    ]) {
      expect(invalid.validate, throwsA(isA<KoiConnectionException>()));
    }
  });
}
