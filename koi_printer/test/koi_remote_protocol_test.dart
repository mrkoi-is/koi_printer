import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

void main() {
  const manifest = KoiTemplateManifest(
    id: 'x',
    name: 'X',
    document: KoiTicketDocument(elements: [KoiTextElement(text: 'A')]),
  );
  Map<String, dynamic> request(String id) => {
    'protocolVersion': 1,
    'requestId': id,
    'type': 'print',
    'manifest': manifest.toJson(),
  };
  test(
    'submission and retry fingerprint share the pre-reservation payload',
    () async {
      final store = _SlowReservation();
      final received = <KoiPrintRequest>[];
      final controller = KoiRemotePrintController(
        receiptStore: store,
        submit: (job) async {
          received.add(job);
          return const KoiPrintSuccess();
        },
        cancel: (_) async {},
      );
      final options = <String, dynamic>{'copies': 1};
      final payload = request('snapshot')..['options'] = options;
      final replies = <Map<String, dynamic>>[];
      final sending = controller.handle(payload, replies.add);
      await store.started.future;
      options['copies'] = 2;
      payload['manifest'] = null;
      store.release.complete();
      await sending;
      expect(replies.last['status'], 'transferred');
      expect(received.single.options.copies, 1);
      await controller.handle({
        ...request('snapshot'),
        'options': {'copies': 1},
      }, replies.add);
      expect(replies.last['status'], 'transferred');
      await controller.handle({
        ...request('snapshot'),
        'options': options,
      }, replies.add);
      expect(replies.last['error'], 'requestId conflict');
      expect(received, hasLength(1));
    },
  );
  test('v1 round-trips the optional Chinese raster setting', () async {
    final values = <bool?>[];
    final controller = KoiRemotePrintController(
      submit: (job) async {
        values.add(job.options.rasterizeLabelChinese);
        expect(job.options.copyWith().rasterizeLabelChinese, values.last);
        expect(
          job.options
              .copyWith(rasterizeLabelChinese: null)
              .rasterizeLabelChinese,
          isNull,
        );
        return const KoiPrintSuccess();
      },
      cancel: (_) async {},
    );
    final replies = <Map<String, dynamic>>[];
    await controller.handle(request('unchanged'), replies.add);
    for (final value in [true, false]) {
      await controller.handle({
        ...request('raster-$value'),
        'options': {'rasterizeLabelChinese': value},
      }, replies.add);
    }
    expect(values, [null, true, false]);
    expect(
      replies.where((receipt) => receipt['status'] == 'transferred'),
      hasLength(3),
    );
  });

  test(
    'status after reconnect follows the original job without reprinting',
    () async {
      final completed = Completer<KoiPrintResult>();
      var calls = 0;
      final controller = KoiRemotePrintController(
        submit: (_) {
          calls++;
          return completed.future;
        },
        cancel: (_) async {},
      );
      final pending = controller.handle(request('reconnect'), (_) {});
      final receipts = <Map<String, dynamic>>[];
      await controller.handle({
        'protocolVersion': 1,
        'type': 'status',
        'requestId': 'reconnect',
      }, receipts.add);
      expect(receipts.single['status'], 'accepted');
      completed.complete(const KoiPrintSuccess(bytesSent: 17));
      await pending;
      expect(receipts.map((r) => r['status']), ['accepted', 'transferred']);
      expect(calls, 1);
    },
  );
  test(
    'deduplication ignores object key order and returns diagnostics',
    () async {
      var calls = 0;
      final controller = KoiRemotePrintController(
        submit: (job) async {
          calls++;
          expect(job.options.executionTimeout, const Duration(seconds: 4));
          expect(job.options.paperSize, KoiPaperSize.mm58);
          expect(job.options.cutBehavior, KoiCutBehavior.noCut);
          expect(job.options.qrStrategy, KoiQrRenderStrategy.img);
          return const KoiPrintFailure(
            error: 'Unsupported',
            diagnostics: [
              KoiDiagnostic(
                'unsupported',
                'No cutter',
                path: 'elements[2]',
                property: 'cut',
              ),
            ],
          );
        },
        cancel: (_) async {},
      );
      final options = <String, dynamic>{
        'executionTimeoutMs': 4000,
        'paperSize': {'widthMm': 58, 'widthDots': 384, 'dpi': 203},
        'cutBehavior': 'noCut',
        'qrStrategy': 'img',
      };
      final original = {...request('canonical'), 'options': options};
      final receipts = <Map<String, dynamic>>[];
      await controller.handle(original, receipts.add);
      await controller.handle({
        ...original,
        'options': Map<String, dynamic>.fromEntries(
          options.entries.toList().reversed,
        ),
        'manifest': Map<String, dynamic>.fromEntries(
          manifest.toJson().entries.toList().reversed,
        ),
      }, receipts.add);
      expect(calls, 1);
      final diagnostic = (receipts.last['diagnostics'] as List).single as Map;
      expect(diagnostic['code'], 'unsupported');
      expect(diagnostic['severity'], 'error');
      expect(diagnostic['path'], 'elements[2]');
      expect(diagnostic['property'], 'cut');
    },
  );
  test(
    'EDT-08 accepted precedes transferred; duplicate requests never reprint',
    () async {
      var calls = 0;
      final completion = Completer<KoiPrintResult>();
      final controller = KoiRemotePrintController(
        submit: (r) {
          calls++;
          return completion.future;
        },
        cancel: (_) async {},
      );
      final replies = <Map<String, dynamic>>[];
      final pending = controller.handle(request('job'), replies.add);
      expect(replies.single['status'], 'accepted');
      await controller.handle(request('job'), replies.add);
      expect(calls, 1);
      completion.complete(const KoiPrintSuccess(bytesSent: 123));
      await pending;
      expect(replies.last['status'], 'transferred');
      expect(replies.last['bytesSent'], 123);
      final queried = <Map<String, dynamic>>[];
      await controller.handle({
        'protocolVersion': 1,
        'requestId': 'job',
        'type': 'status',
      }, queried.add);
      expect(queried.single['status'], 'transferred');
      await controller.handle({
        ...request('job'),
        'options': {'copies': 2},
      }, queried.add);
      expect(queried.last['error'], 'requestId conflict');
      expect(calls, 1);
    },
  );
  test('EDT-08 malformed, unknown, failed and cancelled jobs have '
      'explicit replies', () async {
    final results = <Map<String, dynamic>>[];
    final done = Completer<KoiPrintResult>();
    final controller = KoiRemotePrintController(
      submit: (_) => done.future,
      cancel: (_) async {
        done.complete(
          const KoiPrintFailure(
            error: 'cancel',
            cancelled: true,
            mayHavePrinted: true,
          ),
        );
      },
    );
    await controller.handle({}, results.add);
    await controller.handle({
      'protocolVersion': 2,
      'requestId': 'bad',
    }, results.add);
    await controller.handle({
      'protocolVersion': 1,
      'requestId': 'unknown',
      'type': 'status',
    }, results.add);
    expect(results.last['status'], 'unknown');
    final pending = controller.handle(request('cancel'), results.add);
    await controller.handle({
      'protocolVersion': 1,
      'requestId': 'cancel',
      'type': 'cancel',
    }, results.add);
    await pending;
    expect(
      results.any(
        (r) => r['status'] == 'cancelled' && r['mayHavePrinted'] == true,
      ),
      isTrue,
    );
    await controller.handle({
      'protocolVersion': 1,
      'requestId': 'broken',
      'type': 'print',
      'manifest': <String, dynamic>{},
    }, results.add);
    expect(results.last['status'], 'failed');
  });

  test(
    'a durable reservation prevents reprint and restores receipts',
    () async {
      final folder = await Directory.systemTemp.createTemp('koi-receipts');
      addTearDown(() => folder.delete(recursive: true));
      final path = '${folder.path}/receipts.sqlite3';
      final firstStore = await KoiRemoteFileReceiptStore.open(path);
      addTearDown(firstStore.close);
      final secondStore = await KoiRemoteFileReceiptStore.open(path);
      addTearDown(secondStore.close);
      expect(secondStore.receiverId, firstStore.receiverId);
      final sent = Completer<KoiPrintResult>();
      final reserved = Completer<void>();
      var writes = 0;
      final first = KoiRemotePrintController(
        receiptStore: firstStore,
        targetId: 'label@old',
        submit: (job) {
          writes++;
          job.onTransferProgress?.call(8);
          reserved.complete();
          return sent.future;
        },
        cancel: (_) async {},
      );
      final reopened = KoiRemotePrintController(
        receiptStore: secondStore,
        targetId: 'label@new',
        submit: (_) async {
          writes++;
          return const KoiPrintSuccess();
        },
        cancel: (_) async {},
      );
      final replies = <Map<String, dynamic>>[];
      final active = first.handle(request('same-id'), replies.add);
      final duplicate = <Map<String, dynamic>>[];
      // This scenario requires the original job to own the reservation.
      // The separate two-isolate test intentionally leaves the winner open.
      await reserved.future;
      await reopened.handle(request('same-id'), duplicate.add);
      expect(duplicate.single['status'], 'unknown');
      expect(duplicate.single['mayHavePrinted'], true);
      expect(writes, 1);
      sent.complete(
        const KoiPrintSuccess(bytesSent: 12, deviceConfirmed: true),
      );
      await active;
      expect(replies.last['confirmationLevel'], 'device');
      expect(replies.last['status'], 'transferred');
      expect(replies.last['expiresAt'], isA<String>());
      final lookup = <Map<String, dynamic>>[];
      await reopened.handle({
        'protocolVersion': 1,
        'requestId': 'same-id',
        'type': 'status',
        'receiverId': firstStore.receiverId,
      }, lookup.add);
      expect(lookup.single['status'], 'transferred');
      expect(lookup.single['bytesSent'], 12);
      expect(lookup.single['targetId'], 'label@old');
      await reopened.handle(request('same-id'), lookup.add);
      await reopened.handle({
        ...request('same-id'),
        'options': {'copies': 3},
      }, lookup.add);
      expect(lookup[1]['status'], 'transferred');
      expect(lookup.last['error'], 'requestId conflict');
      expect(writes, 1);
    },
  );

  test(
    'a partial transfer recovered without a terminal receipt is unknown',
    () async {
      final folder = await Directory.systemTemp.createTemp('koi-interrupted');
      addTearDown(() => folder.delete(recursive: true));
      final path = '${folder.path}/receipts.sqlite3';
      final store = await KoiRemoteFileReceiptStore.open(path);
      addTearDown(store.close);
      final progressed = Completer<void>();
      final finish = Completer<KoiPrintResult>();
      var now = DateTime.utc(2026);
      final first = KoiRemotePrintController(
        receiptStore: store,
        clock: () => now,
        retention: const Duration(seconds: 1),
        submit: (job) {
          job.onTransferProgress?.call(3);
          return finish.future;
        },
        cancel: (_) async {},
      );
      final active = first.handle(request('interrupted'), (reply) {
        if (reply['phase'] == 'transmitting') progressed.complete();
      });
      await progressed.future;
      now = now.add(const Duration(seconds: 2));
      final newStore = await KoiRemoteFileReceiptStore.open(path);
      addTearDown(newStore.close);
      final reopened = KoiRemotePrintController(
        receiptStore: newStore,
        clock: () => now,
        retention: const Duration(seconds: 1),
        submit: (_) async => throw StateError('Must not retry'),
        cancel: (_) async {},
      );
      final replies = <Map<String, dynamic>>[];
      await reopened.handle(request('interrupted'), replies.add);
      expect(replies.single['status'], 'unknown');
      expect(replies.single['bytesSent'], 3);
      expect(replies.single['mayHavePrinted'], true);
      finish.complete(
        const KoiPrintFailure(error: 'Link lost', mayHavePrinted: true),
      );
      await active;
      await reopened.handle({
        'protocolVersion': 1,
        'requestId': 'interrupted',
        'type': 'status',
      }, replies.add);
      expect(replies.last['status'], 'failed');
      expect(replies.last['phase'], 'unknown');
      expect(replies.last['bytesSent'], 3);
    },
  );

  test('only one isolate can reserve the same durable request', () async {
    final folder = await Directory.systemTemp.createTemp('koi-isolate-lock');
    addTearDown(() => folder.delete(recursive: true));
    final path = '${folder.path}/receipts.sqlite3';
    final store = await KoiRemoteFileReceiptStore.open(path);
    addTearDown(store.close);
    final reservations = await Future.wait([
      _reserveInIsolate(path),
      _reserveInIsolate(path),
    ]);
    expect(reservations, unorderedEquals([true, false]));
    expect(await store.find('same-id', DateTime.utc(2026)), isNotNull);
  });

  test(
    'cancellation during durable reservation prevents queue admission',
    () async {
      final store = _SlowReservation();
      var submissions = 0;
      final controller = KoiRemotePrintController(
        receiptStore: store,
        submit: (_) async {
          submissions++;
          return const KoiPrintSuccess();
        },
        cancel: (_) async {},
      );
      final printReplies = <Map<String, dynamic>>[];
      final cancelReplies = <Map<String, dynamic>>[];
      final print = controller.handle(request('held'), printReplies.add);
      await store.started.future;
      final cancel = controller.handle({
        'protocolVersion': 1,
        'requestId': 'held',
        'type': 'cancel',
      }, cancelReplies.add);
      store.release.complete();
      await Future.wait([print, cancel]);
      expect(submissions, 0);
      expect(printReplies.single['status'], 'cancelled');
      expect(cancelReplies.single['status'], 'cancelled');
      expect(cancelReplies.single['mayHavePrinted'], false);
    },
  );

  test(
    'corrupt storage or a different receiver never submits a request',
    () async {
      final folder = await Directory.systemTemp.createTemp('koi-unavailable');
      addTearDown(() => folder.delete(recursive: true));
      final path = '${folder.path}/receipts.sqlite3';
      final store = await KoiRemoteFileReceiptStore.open(path);
      addTearDown(store.close);
      await File(path).writeAsString('corrupt');
      final controller = KoiRemotePrintController(
        receiptStore: store,
        submit: (_) async => throw StateError('Must not schedule any write'),
        cancel: (_) async {},
      );
      final replies = <Map<String, dynamic>>[];
      await controller.handle(request('reserve-error'), replies.add);
      expect(replies.single['status'], 'unknown');
      expect(replies.single['error'], contains('reserve'));
      await controller.handle({
        ...request('receiver-changed'),
        'receiverId': 'a-different-receiver',
      }, replies.add);
      expect(replies.last['error'], 'Receiver identity mismatch');
      await expectLater(
        KoiRemoteFileReceiptStore.open(path),
        throwsFormatException,
      );
    },
  );

  test(
    'transport evidence and expiration keep the v1 status contract',
    () async {
      var now = DateTime.utc(2026);
      final replies = <Map<String, dynamic>>[];
      final controller = KoiRemotePrintController(
        retention: const Duration(hours: 1),
        clock: () => now,
        submit: (_) async => const KoiPrintSuccess(bytesSent: 44),
        cancel: (_) async {},
      );
      await controller.handle(request('expiry'), replies.add);
      expect(replies.map((r) => r['status']), ['accepted', 'transferred']);
      expect(replies.last['confirmationLevel'], 'transport');
      expect(
        replies.last['expiresAt'],
        now.add(const Duration(hours: 1)).toIso8601String(),
      );
      now = now.add(const Duration(hours: 1));
      await controller.handle({
        'protocolVersion': 1,
        'requestId': 'expiry',
        'type': 'status',
      }, replies.add);
      expect(replies.last['status'], 'unknown');
    },
  );

  test(
    'EDT-08 real loopback WebSocket receiver returns job acknowledgements',
    () async {
      final server = KoiRemotePrintServer(
        KoiRemotePrintController(
          submit: (_) async => const KoiPrintFailure(error: 'no printer'),
          cancel: (_) async {},
        ),
      );
      final addresses = await server.start();
      addTearDown(server.close);
      final port = Uri.parse(addresses.first).port;
      final socket = await WebSocket.connect('ws://127.0.0.1:$port');
      addTearDown(socket.close);
      final messages = <Map<String, dynamic>>[];
      final terminal = Completer<void>();
      socket
        ..listen((raw) {
          final value = jsonDecode(raw as String) as Map<String, dynamic>;
          messages.add(value);
          if (value['status'] == 'failed') terminal.complete();
        })
        ..add(jsonEncode(request('loopback')));
      await terminal.future.timeout(const Duration(seconds: 2));
      expect(messages.map((m) => m['status']), ['accepted', 'failed']);
    },
  );
}

Future<bool> _reserveInIsolate(String path) => Isolate.run(() async {
  final store = await KoiRemoteFileReceiptStore.open(path);
  final now = DateTime.utc(2026);
  final result = await store.reserve(
    KoiRemoteReceipt(
      requestId: 'same-id',
      fingerprint: 'manifest',
      reservedAt: now,
      expiresAt: now.add(const Duration(days: 7)),
      response: {'status': 'accepted'},
    ),
  );
  await store.close();
  return result.created;
});

class _SlowReservation implements KoiRemoteReceiptStore {
  final started = Completer<void>();
  final release = Completer<void>();
  final _store = KoiRemoteMemoryReceiptStore();

  @override
  String get receiverId => _store.receiverId;

  @override
  KoiRemoteReceipt? find(String requestId, DateTime now) =>
      _store.find(requestId, now);

  @override
  Future<({KoiRemoteReceipt receipt, bool created})> reserve(
    KoiRemoteReceipt candidate,
  ) async {
    if (!started.isCompleted) started.complete();
    await release.future;
    return _store.reserve(candidate);
  }

  @override
  void save(KoiRemoteReceipt receipt) => _store.save(receipt);
}
