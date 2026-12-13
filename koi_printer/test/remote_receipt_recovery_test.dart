import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:sqlite3/sqlite3.dart';

const _manifest = KoiTemplateManifest(
  id: 'receipt-audit',
  name: 'Receipt audit',
  document: KoiTicketDocument(elements: [KoiTextElement(text: 'A')]),
);

Map<String, dynamic> _request(
  String id, {
  String type = 'print',
  String? receiverId,
}) => {
  'protocolVersion': 1,
  'requestId': id,
  'type': type,
  'receiverId': ?receiverId,
  if (type == 'print') 'manifest': _manifest.toJson(),
  if (type == 'print') 'options': {'expectedProfileId': 'profile-A'},
};

void main() {
  test(
    'A2-04 recovers the original terminal receipt after the file lock clears',
    () async {
      final folder = await Directory.systemTemp.createTemp(
        'koi-terminal-audit-',
      );
      addTearDown(() => folder.delete(recursive: true));
      final path = '${folder.path}/receipts.sqlite3';
      final store = await KoiRemoteFileReceiptStore.open(path);
      addTearDown(store.close);
      final progressPersisted = Completer<void>();
      final finish = Completer<KoiPrintResult>();
      final replies = <Map<String, dynamic>>[];
      var now = DateTime.utc(2026, 12, 7);
      var firstSubmissions = 0;
      final first = KoiRemotePrintController(
        receiptStore: store,
        clock: () => now,
        targetId: 'printer-A',
        submit: (job) {
          firstSubmissions++;
          expect(job.expectedProfileId, 'profile-A');
          job.onTransferProgress?.call(8);
          return finish.future;
        },
        cancel: (_) async {},
      );
      final active = first.handle(_request('original'), (reply) {
        replies.add(reply);
        if (reply['phase'] == 'transmitting') progressPersisted.complete();
      });
      await progressPersisted.future.timeout(const Duration(seconds: 3));
      final lock = sqlite3.open(path)..execute('BEGIN IMMEDIATE');
      addTearDown(lock.close);
      final elapsed = Stopwatch()..start();
      finish.complete(const KoiPrintSuccess(bytesSent: 12));
      await active;
      elapsed.stop();
      expect(elapsed.elapsedMilliseconds, greaterThanOrEqualTo(5000));
      expect(replies.map((r) => r['phase']), [
        'accepted',
        'transmitting',
        'unknown',
      ]);
      expect(replies.last['bytesSent'], 12);
      expect(replies.last['error'], 'Could not save terminal receipt');
      expect(replies.last['mayHavePrinted'], true);
      lock.execute('ROLLBACK');

      final beforeRecovery = await store.find('original', now);
      expect(beforeRecovery?.response['bytesSent'], 8);

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        final socket = await WebSocketTransformer.upgrade(request);
        socket.listen((raw) async {
          await first.handle(
            jsonDecode(raw as String) as Map<String, dynamic>,
            (reply) => socket.add(jsonEncode(reply)),
          );
        });
      });
      final reconnect = await WebSocket.connect(
        'ws://127.0.0.1:${server.port}',
      );
      addTearDown(reconnect.close);
      reconnect.add(jsonEncode(_request('original', type: 'status')));
      final recoveredOnWire = jsonDecode(
        await reconnect.first.timeout(const Duration(seconds: 8)) as String,
      ) as Map<String, dynamic>;
      expect(recoveredOnWire['status'], 'transferred');
      expect(recoveredOnWire['bytesSent'], 12);
      expect(recoveredOnWire['targetId'], 'printer-A');

      now = now.add(const Duration(hours: 1));
      var laterSubmissions = 0;
      await store.close();
      final reopenedStore = await KoiRemoteFileReceiptStore.open(path);
      addTearDown(reopenedStore.close);
      final reopened = KoiRemotePrintController(
        receiptStore: reopenedStore,
        clock: () => now,
        targetId: 'printer-B',
        submit: (_) async {
          laterSubmissions++;
          return const KoiPrintSuccess(bytesSent: 15);
        },
        cancel: (_) async {},
      );
      expect(first.receiverId, reopened.receiverId);
      final wrongReceiver = <Map<String, dynamic>>[];
      await reopened.handle(
        _request('original', receiverId: 'other-receiver'),
        wrongReceiver.add,
      );
      expect(wrongReceiver.single['error'], 'Receiver identity mismatch');
      expect(laterSubmissions, 0);
      final recovered = <Map<String, dynamic>>[];
      await reopened.handle(
        _request('original', type: 'status', receiverId: first.receiverId),
        recovered.add,
      );
      await reopened.handle(_request('original'), recovered.add);
      expect(recovered.map((r) => r['status']), ['transferred', 'transferred']);
      expect(recovered.map((r) => r['bytesSent']), [12, 12]);
      expect(recovered.map((r) => r['targetId']), ['printer-A', 'printer-A']);
      expect(recovered.map((r) => r['mayHavePrinted']), [true, true]);
      final journal = await reopenedStore.find('original', now);
      expect(journal?.isUnresolved, false);
      expect(journal?.response['phase'], 'transferred');
      expect(laterSubmissions, 0);
      final fresh = <Map<String, dynamic>>[];
      await reopened.handle(_request('new'), fresh.add);
      expect(fresh.last['status'], 'transferred');
      expect(laterSubmissions, 1);
      expect(firstSubmissions, 1);
    },
  );

  test(
    'A2-04 old unresolved receipts retain identity without filling admission',
    () async {
      final folder = await Directory.systemTemp.createTemp('koi-cap-audit-');
      addTearDown(() => folder.delete(recursive: true));
      final orphanedAt = DateTime.utc(2026, 12, 7);
      final now = orphanedAt.add(const Duration(days: 30));

      final store = await KoiRemoteFileReceiptStore.open(
        '${folder.path}/receipts.sqlite3',
      );
      addTearDown(store.close);
      KoiRemoteReceipt candidate(int index) => KoiRemoteReceipt(
        requestId: 'interrupted-$index',
        fingerprint: 'synthetic-record-$index',
        reservedAt: orphanedAt,
        expiresAt: orphanedAt.add(const Duration(days: 7)),
        response: {
          'status': 'accepted',
          'phase': 'transmitting',
          'requestId': 'interrupted-$index',
          'receiverId': store.receiverId,
          'bytesSent': 8,
        },
      );
      for (var i = 0; i < 4095; i++) {
        expect((await store.reserve(candidate(i))).created, isTrue);
      }
      expect((await store.reserve(candidate(4095))).created, isTrue);
      expect((await store.reserve(candidate(0))).created, isFalse);
      await expectLater(store.reserve(candidate(4096)), throwsStateError);
      var submits = 0;
      var clock = orphanedAt;
      final controller = KoiRemotePrintController(
        receiptStore: store,
        clock: () => clock,
        submit: (_) async {
          submits++;
          return const KoiPrintSuccess(bytesSent: 15);
        },
        cancel: (_) async {},
      );
      final replies = <Map<String, dynamic>>[];
      await controller.handle(_request('fresh'), replies.add);
      expect(replies.single['status'], 'unknown');
      expect(submits, 0);
      clock = now;
      final historical = <Map<String, dynamic>>[];
      await controller.handle(
        _request('interrupted-0', type: 'status'),
        historical.add,
      );
      await controller.handle(_request('interrupted-0'), historical.add);
      expect(historical.first['status'], 'unknown');
      expect(historical.first['bytesSent'], 8);
      expect(historical.last['error'], 'requestId conflict');
      expect(submits, 0);
      await controller.handle(_request('fresh'), replies.add);
      expect(submits, 1);
      expect(replies.last['status'], 'transferred');
      expect((await store.find('interrupted-0', now))?.isUnresolved, isTrue);
    },
  );
}
