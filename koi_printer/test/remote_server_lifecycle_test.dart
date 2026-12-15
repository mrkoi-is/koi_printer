import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

Map<String, dynamic> _request(String id) => {
  'protocolVersion': 2,
  'requestId': id,
  'type': 'print',
  'manifest': const KoiTemplateManifest(
    id: 'id',
    name: 'name',
    document: KoiTicketDocument(elements: [KoiTextElement(text: 'test')]),
  ).toJson(),
};

void main() {
  test(
    'close during bind leaves no listener and permits a clean restart',
    () async {
      final server = KoiRemotePrintServer(
        KoiRemotePrintController(
          submit: (_) async => const KoiPrintFailure(error: 'offline'),
          cancel: (_) async {},
        ),
      );
      addTearDown(server.close);
      final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = probe.port;
      await probe.close();
      final starting = server.start(port: port);
      await Future.wait([server.close(), server.close()]);
      await starting;
      await expectLater(
        WebSocket.connect('ws://127.0.0.1:$port'),
        throwsA(isA<SocketException>()),
      );
      await server.start(port: port);
      final socket = await WebSocket.connect('ws://127.0.0.1:$port');
      await socket.close();
    },
  );

  test(
    'concurrent starts cannot replace the server and failed bind is retryable',
    () async {
      final server = KoiRemotePrintServer(
        KoiRemotePrintController(
          submit: (_) async => const KoiPrintFailure(error: 'offline'),
          cancel: (_) async {},
        ),
      );
      addTearDown(server.close);
      final port = await ServerSocket.bind(InternetAddress.anyIPv4, 0);
      final occupied = port.port;
      try {
        await expectLater(
          server.start(port: occupied),
          throwsA(isA<SocketException>()),
        );
      } finally {
        await port.close();
      }
      final first = server.start(port: occupied);
      await expectLater(server.start(), throwsStateError);
      await first;
      await expectLater(server.start(), throwsStateError);
    },
  );

  test(
    'close waits for an accepted job and its final write after client detach',
    () async {
      final store = _HeldStore();
      final job = Completer<KoiPrintResult>();
      final controller = KoiRemotePrintController(
        receiptStore: store,
        submit: (_) => job.future,
        cancel: (_) async => fail('implicit cancel'),
      );
      final server = KoiRemotePrintServer.loopback(controller);
      addTearDown(server.close);
      final addresses = await server.start();
      expect(Uri.parse(addresses.single).host, '127.0.0.1');
      final socket = await WebSocket.connect(
        'ws://127.0.0.1:${Uri.parse(addresses.first).port}',
      );
      socket.add(jsonEncode(_request('active')));
      final ack =
          jsonDecode(await socket.first as String) as Map<String, dynamic>;
      expect(ack['status'], 'accepted');
      await socket.close();
      var closed = false;
      final stopping = server.close().then((_) => closed = true);
      job.complete(const KoiPrintSuccess(bytesSent: 9));
      await store.saving.future;
      await Future<void>.delayed(Duration.zero);
      final closedEarly = closed;
      store.release.complete();
      await stopping;
      expect(closedEarly, isFalse);
      expect(
        store.find('active', DateTime.now().toUtc())?.response['bytesSent'],
        9,
      );
    },
  );
}

class _HeldStore implements KoiRemoteReceiptStore {
  final delegate = KoiRemoteMemoryReceiptStore();
  final saving = Completer<void>();
  final release = Completer<void>();

  @override
  String get receiverId => delegate.receiverId;

  @override
  KoiRemoteReceipt? find(String id, DateTime now) => delegate.find(id, now);

  @override
  ({KoiRemoteReceipt receipt, bool created}) reserve(
    KoiRemoteReceipt receipt,
  ) => delegate.reserve(receipt);

  @override
  Future<void> save(KoiRemoteReceipt receipt) async {
    saving.complete();
    await release.future;
    delegate.save(receipt);
  }
}
