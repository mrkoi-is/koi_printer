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
