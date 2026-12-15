import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer/src/service/koi_remote_file_receipt_store_stub.dart'
    as web;
import 'package:sqlite3/sqlite3.dart';

final _now = DateTime.utc(2026, 12);
KoiRemoteReceipt _job({
  String fingerprint = 'job',
  DateTime? at,
  bool terminal = false,
}) {
  final date = at ?? _now;
  return KoiRemoteReceipt(
    requestId: 'same-id',
    fingerprint: fingerprint,
    reservedAt: date,
    expiresAt: date.add(const Duration(days: 7)),
    response: {
      'status': terminal ? 'transferred' : 'accepted',
      'bytesSent': terminal ? 80 : 10,
    },
  );
}

void main() {
  late Directory temp;
  late String path;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('koi-store-');
    path = '${temp.path}/receipts.sqlite3';
  });
  tearDown(() => temp.delete(recursive: true));

  test(
    'legacy JSON remains intact and a new file uses a fresh identity',
    () async {
      final old = File('${temp.path}/receipts.json');
      const text = '{"version":1,"receiverId":"before","records":{}}';
      await old.writeAsString(text);
      await expectLater(
        KoiRemoteFileReceiptStore.open(old.path),
        throwsFormatException,
      );
      expect(await old.readAsString(), text);
      final store = await KoiRemoteFileReceiptStore.open(path);
      addTearDown(store.close);
      expect(store.receiverId, isNot('before'));
      expect(await store.find('same-id', _now), isNull);
      await expectLater(
        web.KoiRemoteFileReceiptStore.open(path),
        throwsUnsupportedError,
      );
    },
  );

  test(
    'review rollback preserves both reservation and diagnostic space',
    () async {
      final first = await KoiRemoteFileReceiptStore.open(path);
      final row = _job();
      final entries = [
        {'id': 'a'},
      ];
      final job = KoiRemoteReceipt(
        requestId: row.requestId,
        fingerprint: row.fingerprint,
        reservedAt: row.reservedAt,
        expiresAt: row.expiresAt,
        capacityBytes: 4096,
        response: {...row.response, 'commands': entries, 'generation': '1'},
      );
      entries.single['id'] = 'b';
      expect((job.response['commands'] as List).single, {'id': 'a'});
      expect(
        () => (job.response['commands'] as List).clear(),
        throwsUnsupportedError,
      );
      await first.reserve(job);
      final db = sqlite3.open(path);
      addTearDown(db.close);
      db.execute(
        'CREATE TRIGGER simulate_failure BEFORE DELETE ON reply_space '
        "BEGIN SELECT RAISE(ABORT,'interrupted'); END",
      );
      final reviewed = job.acknowledge(true, null, _now);
      await expectLater(first.replaceReceipt(job, reviewed), throwsA(anything));
      await first.close();
      final reopened = await KoiRemoteFileReceiptStore.open(path);
      addTearDown(reopened.close);
      expect((await reopened.find(job.requestId, _now))!.isUnresolved, isTrue);
      expect(db.select('SELECT * FROM reply_space'), hasLength(1));
      expect((await reopened.reserve(job)).created, isFalse);
      db.execute('DROP TRIGGER simulate_failure');
      await reopened.replaceReceipt(job, reviewed);
      final saved = (await reopened.find(job.requestId, _now))!;
      expect(saved.response['reviewed'], isTrue);
      expect(
        saved.acknowledge(true, null, _now.add(const Duration(days: 1))),
        same(saved),
      );
      expect(db.select('SELECT * FROM reply_space'), isEmpty);
    },
  );

  test('an unrelated SQLite file cannot become a receipt database', () async {
    sqlite3.open(path)
      ..execute('CREATE TABLE other (n INTEGER)')
      ..close();
    await expectLater(
      KoiRemoteFileReceiptStore.open(path),
      throwsFormatException,
    );
    final check = sqlite3.open(path);
    addTearDown(check.close);
    expect(
      check.select('SELECT name FROM sqlite_master').single['name'],
      'other',
    );
  });

  test(
    'final status is monotonic and stale writes cannot update a new generation',
    () async {
      final store = await KoiRemoteFileReceiptStore.open(path);
      addTearDown(store.close);
      final progress = _job();
      final done = _job(terminal: true);
      expect((await store.reserve(progress)).created, isTrue);
      await expectLater(
        store.save(_job(fingerprint: 'other')),
        throwsStateError,
      );
      await store.save(done);
      await expectLater(store.save(progress), throwsStateError);
      expect((await store.find('same-id', _now))?.response, done.response);
      expect(await store.find('same-id', done.expiresAt), isNull);
      final next = _job(at: done.expiresAt);
      expect((await store.reserve(next)).created, isTrue);
      await expectLater(store.save(done), throwsStateError);
      expect(
        (await store.find('same-id', done.expiresAt))?.response,
        next.response,
      );
    },
  );

  test(
    'close drains FIFO work, tolerates repeat calls and rejects new work',
    () async {
      final store = await KoiRemoteFileReceiptStore.open(path);
      final reservation = store.reserve(_job());
      final write = store.save(_job(terminal: true));
      final closing = store.close();
      await expectLater(store.find('same-id', _now), throwsStateError);
      expect((await reservation).created, isTrue);
      await write;
      await closing;
      await store.close();
      final second = await KoiRemoteFileReceiptStore.open(path);
      addTearDown(second.close);
      expect(second.receiverId, store.receiverId);
      expect((await second.find('same-id', _now))?.isUnresolved, isFalse);
    },
  );
}
