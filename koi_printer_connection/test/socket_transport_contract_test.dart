import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';

void main() {
  test(
    'default TCP bridge transfers and receives over a real loopback socket',
    () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final clients = <Socket>[];
      final received = <int>[];
      final complete = Completer<void>();
      var replied = false;
      final subscription = server.listen((socket) {
        clients.add(socket);
        socket.listen((data) {
          received.addAll(data);
          if (!replied) {
            replied = true;
            socket.add([0x12]);
          }
          if (received.length >= 7 && !complete.isCompleted) {
            complete.complete();
          }
        });
      });
      final adapter = KoiNetworkAdapter();
      addTearDown(() async {
        await adapter.dispose();
        for (final client in clients) {
          await client.close();
        }
        await subscription.cancel();
        await server.close();
      });
      await adapter.connect(
        KoiNetworkConnectionConfig(
          deviceName: 'Loopback',
          host: '127.0.0.1',
          port: server.port,
        ),
      );
      expect((await adapter.sendAndReceive([0x10, 0x04, 0x02])).rawBytes, [
        0x12,
      ]);
      await adapter.sendChunks([
        [1, 2],
        [3, 4],
      ]);
      await complete.future.timeout(const Duration(seconds: 2));
      expect(received, [0x10, 0x04, 0x02, 1, 2, 3, 4]);
      await adapter.dispose();
      expect(adapter.state, KoiConnectionState.disposed);
    },
  );
}
