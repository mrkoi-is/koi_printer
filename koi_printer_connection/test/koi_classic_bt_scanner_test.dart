import 'package:flutter_classic_bluetooth/flutter_classic_bluetooth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';
import 'package:koi_printer_connection/src/transport/koi_classic_transport.dart';

void main() {
  test('returns paired Classic devices with typed configs', () async {
    final scanner = KoiClassicBtScanner(
      provider: FakeClassicProvider([
        const BtcDevice(
          address: 'AA:BB:CC:DD:EE:FF',
          name: 'SPP printer',
          uuids: [BtcUuid.spp],
        ),
      ]),
    );

    final devices = await scanner.scan().toList();
    expect(devices.single.name, 'SPP printer');
    expect(devices.single.connectionType, KoiConnectionType.classicBluetooth);
    expect(
      (devices.single.config! as KoiClassicBluetoothConnectionConfig)
          .serviceUuid,
      BtcUuid.spp,
    );
  });

  test('uses the address as a fallback display name', () async {
    final scanner = KoiClassicBtScanner(
      provider: FakeClassicProvider([
        const BtcDevice(address: 'AA:BB:CC:DD:EE:FF'),
      ]),
    );

    final device = (await scanner.scan().toList()).single;
    expect(device.name, 'AA:BB:CC:DD:EE:FF');
  });

  test('does not treat a non-SPP UUID as an Android service', () async {
    final scanner = KoiClassicBtScanner(
      provider: FakeClassicProvider([
        const BtcDevice(
          address: 'AA:BB:CC:DD:EE:FF',
          name: 'Custom printer',
          uuids: ['00001234-0000-1000-8000-00805f9b34fb'],
        ),
      ]),
    );

    final config =
        (await scanner.scan().toList()).single.config!
            as KoiClassicBluetoothConnectionConfig;
    expect(config.serviceUuid, isNull);
  });

  test('propagates provider errors through the stream', () async {
    final scanner = KoiClassicBtScanner(
      provider: FakeClassicProvider.empty(error: StateError('Bluetooth off')),
    );
    expect(scanner.scan(), emitsError(isStateError));
  });

  test('stopScan is safe because paired lookup is immediate', () async {
    await KoiClassicBtScanner().stopScan();
  });
}

class FakeClassicProvider implements KoiClassicBluetoothProvider {
  FakeClassicProvider(this.devices, {this.error});
  FakeClassicProvider.empty({this.error}) : devices = const [];

  final List<BtcDevice> devices;
  final Object? error;

  @override
  Future<List<BtcDevice>> getPairedDevices() async {
    if (error case final Exception exception) throw exception;
    if (error case final Error exception) throw exception;
    return devices;
  }
}
