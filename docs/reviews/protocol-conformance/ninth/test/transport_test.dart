import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';
import 'package:universal_ble/universal_ble.dart';

import '../../../../../koi_printer_connection/test/koi_ble_adapter_test.dart'
    show FakeBleTransport;
import '../../../../../koi_printer_connection/test/koi_classic_bt_adapter_test.dart'
    show FakeClassicTransport;

void main() {
  for (final strict in [true, false]) {
    Future<void> exchange(KoiFramedPrinterAdapter adapter) async {
      try {
        await adapter.sendAndReceive(
          [65, 66],
          timeout: const Duration(milliseconds: 150),
          framing: KoiReplyFraming.fixedLength(4),
          strict: strict,
        );
        fail('partial response promoted to valid data');
      } on KoiConnectionException catch (error) {
        expect(error.mayHavePrinted, isTrue);
        expect(error.retryable, isFalse);
        expect(error.bytesSent, 2);
        final reply = error.reply!;
        expect(reply.strict, strict);
        expect(reply.truncated, isFalse);
        expect(reply.rawBytes, [0, 255, 13]);
        expect(reply.diagnostic, 'invalidFrame');
        expect(reply.data, isNull);
      }
    }

    test('classic fragmented incomplete frame, strict=$strict', () async {
      final fake = FakeClassicTransport();
      final adapter = KoiClassicBtAdapter(transport: fake);
      addTearDown(fake.dispose);
      addTearDown(adapter.dispose);
      await adapter.connect(
        const KoiClassicBluetoothConnectionConfig(
          deviceName: 'loop',
          address: 'AA:BB:CC:DD:EE:FF',
        ),
      );
      final socket = fake.connections.single;
      socket.onWrite = (_) async {
        socket.responses
          ..add([0, 255])
          ..add([13]);
      };
      await exchange(adapter);
      expect(socket.writes, 1);
    });
    for (final read in [false, true]) {
      test('BLE incomplete frame, read=$read strict=$strict', () async {
        final fake = FakeBleTransport();
        final adapter = KoiBleAdapter(transport: fake);
        addTearDown(fake.dispose);
        addTearDown(adapter.dispose);
        if (read) {
          fake
            ..services = [
              BleService('FF00', [
                BleCharacteristic('FF01', [
                  CharacteristicProperty.write,
                ], const []),
                BleCharacteristic('FF02', [
                  CharacteristicProperty.read,
                ], const []),
              ]),
            ]
            ..readResult = Uint8List.fromList([0, 255, 13]);
        } else {
          fake.onWrite = (_) {
            fake.values
              ..add(Uint8List.fromList([0, 255]))
              ..add(Uint8List.fromList([13]));
          };
        }
        await adapter.connect(
          const KoiBleConnectionConfig(deviceName: 'BLE', deviceId: 'ble-1'),
        );
        await exchange(adapter);
        expect(fake.writes, hasLength(1));
      });
    }
  }
}
