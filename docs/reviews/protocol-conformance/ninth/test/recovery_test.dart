import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  for (final mode in ['before', 'during', 'committed']) {
    test(
      'reopen SQLite after abnormal writer exit $mode review commit',
      () async {
        final root = await Directory.systemTemp.createTemp('ninth-crash-');
        addTearDown(() => root.delete(recursive: true));
        final path = root.path + '/receipts.sqlite';
        final store = await KoiRemoteFileReceiptStore.open(path);
        final receiver = store.receiverId;
        final now = DateTime.utc(2026, 12, 14);
        final job = KoiRemoteReceipt(
          requestId: 'one',
          fingerprint: 'proof',
          reservedAt: now,
          expiresAt: now.add(const Duration(days: 30)),
          capacityBytes: 8192,
          response: const {
            'requestId': 'one',
            'status': 'accepted',
            'phase': 'transmitting',
            'generation': 'a',
          },
        );
        final decision = job.acknowledge(true, null, now);
        expect((await store.reserve(job)).created, isTrue);
        await store.close();
        // Make the actual file survive an unclean helper process exit. The
        // production CAS transaction is exercised separately by the abort test.
        final writer = await Process.run('python3', [
          '-c',
          r'''
import os, sqlite3, sys
path, mode, payload = sys.argv[1:]
db = sqlite3.connect(path)
db.execute('BEGIN IMMEDIATE')
assert db.execute("UPDATE receipts SET pending=0,response=? WHERE id='one' AND pending=1",(payload,)).rowcount==1
if mode=='before':
    os._exit(72)
assert db.execute("DELETE FROM reply_space WHERE id='one'").rowcount==1
if mode=='committed':
    db.commit()
os._exit(73)
''',
          path,
          mode,
          jsonEncode(decision.response),
        ]);
        expect(
          writer.exitCode,
          mode == 'before' ? 72 : 73,
          reason: writer.stderr.toString(),
        );
        final reopened = await KoiRemoteFileReceiptStore.open(path);
        addTearDown(reopened.close);
        expect(reopened.receiverId, receiver);
        final expected = mode == 'committed' ? decision : job;
        expect((await reopened.find('one', now))!.response, expected.response);
        expect((await reopened.reserve(job)).created, isFalse);
        final inspect = sqlite3.open(path);
        addTearDown(inspect.close);
        expect(
          inspect.select('PRAGMA integrity_check').single.values.single,
          'ok',
        );
        expect(
          inspect.select('SELECT * FROM reply_space'),
          hasLength(mode == 'committed' ? 0 : 1),
        );
        if (mode != 'committed') {
          expect(
            (await reopened.find(
              'one',
              now.add(const Duration(days: 45)),
            ))!.isUnresolved,
            isTrue,
          );
          await reopened.replaceReceipt(job, decision);
          expect(inspect.select('SELECT * FROM reply_space'), isEmpty);
        }
        await expectLater(
          reopened.replaceReceipt(job, decision),
          throwsA(anything),
        );
      },
    );
  }
  for (final batch in [false, true]) {
    test('v2 immutable reply order and context batch=$batch', () async {
      final program = KoiNativeProgram(
        protocol: KoiCommandProtocol.cpcl,
        framing: batch ? KoiSgdFraming.batch : KoiSgdFraming.crLf,
        instructions: const [
          ('getvar device.languages', []),
          ('getvar device.languages', []),
        ],
      );
      final store = KoiRemoteMemoryReceiptStore(receiverId: 'local');
      final controller = KoiRemotePrintController(
        receiptStore: store,
        cancel: (_) async {},
        submit: (request) async => KoiPrintSuccess(
          jobId: request.jobId,
          bytesSent: program.bytes.length,
          replies: [
            if (batch)
              KoiDeviceReply(
                [0, 255],
                batch: true,
                integrity: KoiReplyIntegrity.unknown,
              )
            else ...[
              KoiDeviceReply([0], step: 0),
              KoiDeviceReply([255], step: 1),
            ],
          ],
        ),
      );
      final events = <Map<String, dynamic>>[];
      await controller.handle({
        'protocolVersion': 2,
        'requestId': 'a',
        'type': 'print',
        'program': program.toJson(),
      }, events.add);
      final receipt = events.last;
      expect(koiDecodeReplies(receipt).expand((r) => r.rawBytes), [0, 255]);
      expect(
        (receipt['commands'] as List).map((e) => (e as Map)['execution']),
        List.filled(2, batch ? 'batch' : 'received'),
      );
      if (batch) expect(koiDecodeReplies(receipt).single.data, isNull);
      for (final change in [
        'owner',
        'context',
        'truncated',
        'execution',
        if (!batch) 'order',
      ]) {
        final edited = jsonDecode(jsonEncode(receipt)) as Map<String, dynamic>;
        final frames = (edited['replies'] as List).cast<Map<String, dynamic>>();
        switch (change) {
          case 'owner':
            frames.last['step'] = 0;
          case 'context':
            frames.first.remove('context');
          case 'truncated':
            frames.first['truncated'] = 'no';
          case 'execution':
            ((edited['commands'] as List).last as Map)['execution'] = 'notSent';
          case 'order':
            frames.add(frames.removeAt(0));
        }
        edited['replyDigest'] = koiReplyDigest('local', 'a', frames);
        expect(
          () => koiDecodeReplies(edited),
          throwsFormatException,
          reason: change,
        );
      }
    });
  }
}
