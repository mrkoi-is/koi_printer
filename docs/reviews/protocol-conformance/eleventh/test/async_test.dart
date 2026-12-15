import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';

import '../../../../../koi_printer_connection/test/koi_classic_bt_adapter_test.dart'
    show FakeClassicTransport;

void main() {
  for (final strict in [true, false]) {
    test(
      'fixed replies every segmentation with binary terminators strict=$strict',
      () async {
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
        for (var mask = 0; mask < 32; mask++) {
          final wire = [mask, 0, 13, 10, 255, 3];
          socket.onWrite = (_) async {
            var start = 0;
            for (var i = 0; i < wire.length; i++) {
              if (i == wire.length - 1 || (mask & (1 << i)) != 0) {
                await Future<void>.delayed(Duration.zero);
                socket.responses.add(wire.sublist(start, i + 1));
                start = i + 1;
              }
            }
          };
          final reply = await adapter.sendAndReceive(
            [mask],
            framing: KoiReplyFraming.fixedLength(6),
            strict: strict,
            timeout: const Duration(seconds: 1),
          );
          expect(reply.rawBytes, wire);
          expect(reply.data, wire);
          expect(reply.diagnostic, isNull);
        }
        expect(socket.writes, 32);
      },
    );
  }
}
