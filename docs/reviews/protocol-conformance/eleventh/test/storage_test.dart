import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

void main() {
  for (final synced in [true, false]) {
    test('SQLite restart, expiry and manual review synced=$synced', () async {
      final root = await Directory.systemTemp.createTemp('receipt11-');
      addTearDown(() => root.delete(recursive: true));
      final path = root.path + '/r.sqlite';
      final at = DateTime.utc(2026, 1, 1);
      final normal = at.add(const Duration(days: 3));
      final grace = normal.add(const Duration(days: 2));
      final first = await KoiRemoteFileReceiptStore.open(path);
      addTearDown(first.close);
      final job = KoiRemoteReceipt(
        requestId: 'one',
        fingerprint: 'a',
        reservedAt: at,
        expiresAt: grace,
        capacityBytes: 8192,
        response: const {
          'requestId': 'one',
          'generation': 'a',
          'status': 'accepted',
          'phase': 'transmitting',
        },
      );
      expect((await first.reserve(job)).created, isTrue);
      final result = KoiRemoteReceipt(
        requestId: 'one',
        fingerprint: 'a',
        reservedAt: at,
        expiresAt: grace,
        response: {
          'requestId': 'one',
          'generation': 'a',
          'status': 'unknown',
          'phase': 'unknown',
          'mayHavePrinted': true,
          'replyDigest': 'digest',
          'normalExpiry': normal.toIso8601String(),
          'replies': [
            {'bytes': 'AP8='},
          ],
        },
      );
      await first.save(result);
      if (synced)
        await first.replaceReceipt(
          result,
          result.acknowledge(false, 'digest', at),
        );
      await first.close();
      final db = await KoiRemoteFileReceiptStore.open(path);
      addTearDown(db.close);
      final expiry = synced ? normal : grace;
      final before = (await db.find(
        'one',
        expiry.subtract(const Duration(microseconds: 1)),
      ))!;
      expect(before.response['replies'], result.response['replies']);
      final expired = (await db.find('one', expiry))!;
      expect(expired.needsReview, isTrue);
      expect(expired.response.containsKey('replies'), isFalse);
      expect(expired.response.containsKey('replyDigest'), isFalse);
      await db.replaceReceipt(expired, expired.acknowledge(true, null, expiry));
      await db.close();
      final last = await KoiRemoteFileReceiptStore.open(path);
      addTearDown(last.close);
      expect(
        await last.find('one', expiry.add(const Duration(days: 1))),
        isNull,
      );
    });
  }
}
