import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/services/remote_print_client.dart';

void main() {
  const manifest = KoiTemplateManifest(
    id: 'x',
    name: 'X',
    document: KoiTicketDocument(elements: [KoiTextElement(text: 'A')]),
  );
  test('EDT-08 client waits for transfer ACK then queries the same '
      'job without resending', () async {
    var calls = 0;
    final server = KoiRemotePrintServer(
      KoiRemotePrintController(
        submit: (_) async {
          calls++;
          return const KoiPrintSuccess(bytesSent: 9);
        },
        cancel: (_) async {},
      ),
    );
    final addresses = await server.start();
    addTearDown(server.close);
    final uri = Uri.parse('ws://127.0.0.1:${Uri.parse(addresses.first).port}');
    final client = KoiRemotePrintClient();
    addTearDown(client.close);
    final statuses = <String>[];
    final result = await client.send(uri, manifest, onStatus: statuses.add);
    expect(statuses, ['accepted', 'transferred']);
    expect(result['bytesSent'], 9);
    final queried = await client.send(
      uri,
      manifest,
      queryOnly: true,
      requestId: client.requestId,
    );
    expect(queried['status'], 'transferred');
    expect(calls, 1);
  });
  test('EDT-08 cancellation retains partial-print uncertainty', () async {
    final complete = Completer<KoiPrintResult>();
    final accepted = Completer<void>();
    final server = KoiRemotePrintServer(
      KoiRemotePrintController(
        submit: (_) => complete.future,
        cancel: (_) async {
          complete.complete(
            const KoiPrintFailure(
              error: 'cancel',
              cancelled: true,
              mayHavePrinted: true,
            ),
          );
        },
      ),
    );
    final addresses = await server.start();
    addTearDown(server.close);
    final client = KoiRemotePrintClient();
    addTearDown(client.close);
    final pending = client.send(
      Uri.parse('ws://127.0.0.1:${Uri.parse(addresses.first).port}'),
      manifest,
      onStatus: (s) {
        if (s == 'accepted' && !accepted.isCompleted) accepted.complete();
      },
    );
    await accepted.future;
    client.cancel();
    final result = await pending;
    expect(result['status'], 'cancelled');
    expect(result['mayHavePrinted'], true);
  });
  test('EDT-08 no ACK times out and cleans up the connection', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final sockets = <WebSocket>[];
    final subscription = server.listen((request) async {
      sockets.add(await WebSocketTransformer.upgrade(request));
    });
    addTearDown(subscription.cancel);
    addTearDown(() async {
      for (final socket in sockets) {
        await socket.close();
      }
    });
    final client = KoiRemotePrintClient(
      ackTimeout: const Duration(milliseconds: 20),
    );
    addTearDown(client.close);
    await expectLater(
      client.send(Uri.parse('ws://127.0.0.1:${server.port}'), manifest),
      throwsA(isA<TimeoutException>()),
    );
    expect(client.requestId, isNotNull);
  });
  test(
    'EDT-08 a disconnect before transfer produces failure, never success',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final subscription = server.listen((request) async {
        final socket = await WebSocketTransformer.upgrade(request);
        await socket.close();
      });
      addTearDown(subscription.cancel);
      final client = KoiRemotePrintClient();
      addTearDown(client.close);
      await expectLater(
        client.send(Uri.parse('ws://127.0.0.1:${server.port}'), manifest),
        throwsStateError,
      );
    },
  );
  test('EDT-08 cancel before connect never submits a print request', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final sockets = <WebSocket>[];
    var messages = 0;
    final subscription = server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      sockets.add(socket);
      socket.listen((_) {
        messages++;
      });
    });
    addTearDown(subscription.cancel);
    addTearDown(() async {
      for (final socket in sockets) {
        await socket.close();
      }
    });
    final client = KoiRemotePrintClient();
    addTearDown(client.close);
    final pending = client.send(
      Uri.parse('ws://127.0.0.1:${server.port}'),
      manifest,
    );
    client.cancel();
    final result = await pending;
    expect(result['status'], 'cancelled');
    expect(result['mayHavePrinted'], false);
    final lookup = client.send(
      Uri.parse('ws://127.0.0.1:${server.port}'),
      manifest,
      queryOnly: true,
      requestId: 'previous-job',
    );
    client.cancel();
    expect((await lookup)['status'], 'unknown');
    expect(messages, 0);
  });
}
