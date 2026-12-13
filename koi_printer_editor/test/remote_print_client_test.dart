import 'dart:async';
import 'dart:convert';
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
  test(
    'malformed v1 replies never reach receipt or status callbacks',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      const valid = {
        'protocolVersion': 1,
        'requestId': 'original',
        'receiverId': 'receiver',
        'status': 'transferred',
        'phase': 'transferred',
        'confirmationLevel': 'transport',
        'bytesSent': 42,
        'mayHavePrinted': true,
        'expiresAt': '2026-12-16T00:00:00Z',
      };
      Map<String, Object?> change(String key, Object? value) => {
        ...valid,
        key: value,
      };
      final malformed = <Map<String, Object?>>[
        {'requestId': 'original', 'status': 'transferred'},
        change('protocolVersion', 2),
        change('receiverId', ' '),
        change('bytesSent', -1),
        change('bytesSent', '42'),
        change('mayHavePrinted', false),
        change('confirmationLevel', 'device'),
        change('phase', 'unknown'),
        change('expiresAt', 'invalid'),
        {
          ...change('status', 'failed'),
          'phase': 'rejected',
          'mayHavePrinted': false,
          'bytesSent': 0,
        },
        {
          ...change('status', 'failed'),
          'phase': 'rejected',
          'confirmationLevel': 'none',
          'mayHavePrinted': false,
          'bytesSent': 0,
          'expiresAt': null,
        },
      ];
      final replies = [...malformed, valid].iterator;
      final subscription = server.listen((request) async {
        final socket = await WebSocketTransformer.upgrade(request);
        socket.listen((_) {
          expect(replies.moveNext(), isTrue);
          socket.add(jsonEncode(replies.current));
        });
      });
      addTearDown(subscription.cancel);
      final client = KoiRemotePrintClient();
      addTearDown(client.close);
      final receipts = <Map<String, dynamic>>[];
      final statuses = <String>[];
      Future<Map<String, dynamic>> query() => client.send(
        Uri.parse('ws://127.0.0.1:${server.port}'),
        manifest,
        queryOnly: true,
        requestId: 'original',
        onReceipt: receipts.add,
        onStatus: statuses.add,
      );
      for (final bad in malformed) {
        await expectLater(query(), throwsFormatException, reason: '$bad');
      }
      expect(receipts, isEmpty);
      expect(statuses, isEmpty);
      expect(await query(), valid);
      expect(receipts, [valid]);
      expect(statuses, ['transferred']);
    },
  );

  test('close during the handshake aborts without sending a frame', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final request = server.first;
    final client = KoiRemotePrintClient();
    addTearDown(client.close);
    final pending = client.send(
      Uri.parse('ws://127.0.0.1:${server.port}'),
      manifest,
    );
    final handshake = await request;
    expect(client.connectingPrintId, client.requestId);
    await client.close().timeout(const Duration(seconds: 2));
    final result = await pending;
    expect(result['status'], 'cancelled');
    expect(result['mayHavePrinted'], false);
    expect(client.connectingPrintId, isNull);
    final socket = await WebSocketTransformer.upgrade(handshake);
    addTearDown(socket.close);
    expect(await socket.toList().timeout(const Duration(seconds: 2)), isEmpty);
  });

  for (final allowAck in [false, true]) {
    test(
      'close after a print frame keeps the job running (ACK: $allowAck)',
      () async {
        final transfer = Completer<KoiPrintResult>();
        final admitted = Completer<void>();
        final completed = Completer<void>();
        final frames = <String>[];
        var submissions = 0;
        var cancellations = 0;
        final controller = KoiRemotePrintController(
          submit: (_) {
            submissions++;
            return transfer.future;
          },
          cancel: (_) async => cancellations++,
        );
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final subscription = server.listen((request) async {
          final socket = await WebSocketTransformer.upgrade(request);
          void reply(Map<String, dynamic> receipt) {
            if (!allowAck && receipt['status'] == 'accepted') {
              admitted.complete();
            } else if (socket.readyState == WebSocket.open) {
              socket.add(jsonEncode(receipt));
            }
          }

          socket.listen((raw) async {
            final request = jsonDecode(raw as String) as Map<String, dynamic>;
            frames.add(request['type'] as String);
            await controller.handle(request, reply);
            if (request['type'] == 'print') completed.complete();
          }, onDone: () => controller.detach(reply));
        });
        addTearDown(subscription.cancel);
        final uri = Uri.parse('ws://127.0.0.1:${server.port}');
        final client = KoiRemotePrintClient();
        addTearDown(client.close);
        final pending = client.send(
          uri,
          manifest,
          onStatus: (status) {
            if (status == 'accepted') admitted.complete();
          },
        );
        await admitted.future;
        expect(client.connectingPrintId, isNull);
        final id = client.requestId;
        await client.close();
        final result = await pending;
        expect(result['status'], 'unknown');
        expect(result['mayHavePrinted'], true);
        expect(result['requestId'], id);
        expect(result['receiverId'], allowAck ? controller.receiverId : null);
        transfer.complete(const KoiPrintSuccess(bytesSent: 5));
        await completed.future;
        final lookup = await client.send(
          uri,
          manifest,
          requestId: id,
          queryOnly: true,
          receiverId: result['receiverId'] as String?,
        );
        expect(lookup['status'], 'transferred');
        expect(lookup['bytesSent'], 5);
        expect(submissions, 1);
        expect(cancellations, 0);
        expect(frames, ['print', 'status']);
      },
    );
  }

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
  test('cancelling a lookup leaves the original print job running', () async {
    final completed = Completer<KoiPrintResult>();
    var cancellations = 0;
    final controller = KoiRemotePrintController(
      submit: (_) => completed.future,
      cancel: (_) async => cancellations++,
    );
    final server = KoiRemotePrintServer(controller);
    final addresses = await server.start();
    addTearDown(server.close);
    final uri = Uri.parse('ws://127.0.0.1:${Uri.parse(addresses.first).port}');
    final sender = KoiRemotePrintClient();
    final query = KoiRemotePrintClient();
    addTearDown(sender.close);
    addTearDown(query.close);
    final admitted = Completer<void>();
    final original = sender.send(
      uri,
      manifest,
      requestId: 'cancel-lookup',
      onStatus: (_) {
        if (!admitted.isCompleted) admitted.complete();
      },
    );
    await admitted.future;
    final lookupReady = Completer<void>();
    final lookup = query.send(
      uri,
      manifest,
      requestId: 'cancel-lookup',
      receiverId: controller.receiverId,
      queryOnly: true,
      onStatus: (_) {
        if (!lookupReady.isCompleted) lookupReady.complete();
      },
    );
    await lookupReady.future;
    query.cancel();
    expect((await lookup)['lookupCancelled'], true);
    completed.complete(const KoiPrintSuccess(bytesSent: 12));
    expect((await original)['status'], 'transferred');
    expect(cancellations, 0);
  });

  test(
    'known identity rejects a print and lookup at a different receiver',
    () async {
      var submissions = 0;
      final server = KoiRemotePrintServer(
        KoiRemotePrintController(
          submit: (_) async {
            submissions++;
            return const KoiPrintSuccess();
          },
          cancel: (_) async {},
        ),
      );
      final addresses = await server.start();
      addTearDown(server.close);
      final client = KoiRemotePrintClient();
      addTearDown(client.close);
      for (final queryOnly in [false, true]) {
        await expectLater(
          client.send(
            Uri.parse('ws://127.0.0.1:${Uri.parse(addresses.first).port}'),
            manifest,
            requestId: 'original-request',
            receiverId: 'another-receiver',
            queryOnly: queryOnly,
          ),
          throwsStateError,
        );
      }
      expect(submissions, 0);
    },
  );

  test('the client forwards an optional Chinese raster override', () async {
    final received = <bool?>[];
    final server = KoiRemotePrintServer(
      KoiRemotePrintController(
        submit: (job) async {
          received.add(job.options.rasterizeLabelChinese);
          return const KoiPrintSuccess();
        },
        cancel: (_) async {},
      ),
    );
    final addresses = await server.start();
    addTearDown(server.close);
    final uri = Uri.parse('ws://127.0.0.1:${Uri.parse(addresses.first).port}');
    final client = KoiRemotePrintClient();
    addTearDown(client.close);
    await client.send(uri, manifest);
    await client.send(uri, manifest, rasterizeLabelChinese: true);
    expect(received, [null, true]);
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
    expect(result['bytesSent'], 0);
    final lookup = client.send(
      Uri.parse('ws://127.0.0.1:${server.port}'),
      manifest,
      queryOnly: true,
      requestId: 'previous-job',
    );
    client.cancel();
    final lookupResult = await lookup;
    expect(lookupResult['status'], 'unknown');
    expect(lookupResult['lookupCancelled'], true);
    expect(lookupResult.containsKey('bytesSent'), isFalse);
    expect(messages, 0);
  });

  test(
    'cancelled print completes while the handshake is still pending',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final request = server.first;
      final client = KoiRemotePrintClient();
      addTearDown(client.close);
      final pending = client.send(
        Uri.parse('ws://127.0.0.1:${server.port}'),
        manifest,
      );
      final handshake = await request;
      client.cancel();

      final result = await pending.timeout(const Duration(seconds: 2));
      expect(result['status'], 'cancelled');
      expect(result['bytesSent'], 0);
      expect(result['mayHavePrinted'], false);
      handshake.response.statusCode = HttpStatus.serviceUnavailable;
      await handshake.response.close();
    },
  );
}
