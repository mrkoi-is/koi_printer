import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/services/remote_print_client.dart';
import 'package:koi_printer_editor/services/remote_print_history.dart';
import 'package:koi_printer_editor/widgets/remote_print_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const job = (
    id: 'old',
    address: 'ws://localhost:1234',
    receiverId: 'receiver',
  );
  final now = DateTime.utc(2026, 12, 14);
  final program = KoiNativeProgram(
    protocol: KoiCommandProtocol.zpl,
    instructions: const [
      ('^HV <binary>', ['0', '256', '00 41', 'ff', 'F']),
    ],
  );
  final raw = [0, 65, ...List.generate(256, (i) => i)];
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'koi_pending_remote_job': 'discard-v1',
    });
  });
  Future<void> prepare(PendingRemoteJob target) => RemotePrintHistory.prepare(
    address: target.address,
    job: target,
    query: false,
    stopped: () => false,
  );
  KoiRemotePrintController controller(List<String> calls) =>
      KoiRemotePrintController(
        receiptStore: KoiRemoteMemoryReceiptStore(receiverId: 'receiver'),
        cancel: (_) async {},
        submit: (request) async {
          calls.add(request.jobId);
          expect(request.program!.bytes, program.bytes);
          expect(request.documents, isEmpty);
          return KoiPrintFailure(
            jobId: request.jobId,
            error: 'unknownIntegrity',
            mayHavePrinted: true,
            bytesSent: program.bytes.length,
            replies: [
              KoiDeviceReply(
                raw,
                integrity: KoiReplyIntegrity.unknown,
                step: 0,
                strict: true,
                jobId: request.jobId,
              ),
            ],
          );
        },
      );
  test(
    'v1 ignored, several unsynced jobs survive a fresh foreground job',
    () async {
      expect((await RemotePrintHistory.read()).pending, isNull);
      await prepare(job);
      await RemotePrintHistory.defer(job);
      const second = (id: 'two', address: 'ws://localhost', receiverId: 'peer');
      await prepare(second);
      await RemotePrintHistory.defer(second);
      expect(
        await RemotePrintHistory.deferred(),
        unorderedEquals([job, second]),
      );
      await RemotePrintHistory.restore(job);
      expect((await RemotePrintHistory.read()).pending, job);
      await expectLater(RemotePrintHistory.restore(second), throwsStateError);
      await RemotePrintHistory.clear(job.id);
      expect(await RemotePrintHistory.deferred(), [second]);
    },
  );
  test(
    'native WebSocket submission, reconnect, verified sync and offline lookup',
    () async {
      final calls = <String>[];
      final peer = controller(calls);
      final server = KoiRemotePrintServer.loopback(peer);
      final uri = Uri.parse((await server.start()).single);
      addTearDown(server.close);
      const manifest = KoiTemplateManifest(
        id: 'unused',
        name: 'unused',
        document: KoiTicketDocument(elements: []),
      );
      final client = KoiRemotePrintClient();
      final caps = await client.control(uri, job.id, 'capabilities');
      expect(caps['receiverId'], job.receiverId);
      await prepare(job);
      final first = await client.send(
        uri,
        manifest,
        program: program,
        receiverId: job.receiverId,
        requestId: job.id,
      );
      expect(first['phase'], 'unknown');
      final reply = await KoiRemotePrintClient().send(
        uri,
        manifest,
        receiverId: job.receiverId,
        requestId: job.id,
        queryOnly: true,
      );
      expect(koiDecodeReplies(reply).single.data, isNull);
      for (final field in ['generation', 'command', 'execution']) {
        final altered = jsonDecode(jsonEncode(reply)) as Map<String, dynamic>;
        if (field == 'generation') {
          altered[field] = 'stale';
        } else {
          ((altered['commands'] as List).single as Map)[field == 'command'
                  ? 'id'
                  : field] =
              'other';
        }
        expect(() => koiDecodeReplies(altered), throwsFormatException);
      }
      await expectLater(
        RemotePrintHistory.cache({...reply, 'receiverId': 'wrong'}),
        throwsStateError,
      );
      final corrupted = jsonDecode(jsonEncode(reply)) as Map<String, dynamic>;
      final frames = (corrupted['replies'] as List)
          .cast<Map<String, dynamic>>();
      frames.single['bytes'] = 'AA==';
      corrupted['replyDigest'] = koiReplyDigest('receiver', job.id, frames);
      await expectLater(
        RemotePrintHistory.cache(corrupted),
        throwsFormatException,
      );
      expect((await RemotePrintHistory.read()).pending, job);
      await RemotePrintHistory.cache(reply, now: now);
      await client.control(
        uri,
        job.id,
        'synced',
        receiverId: 'receiver',
        receipt: reply,
      );
      await client.control(
        uri,
        job.id,
        'reviewed',
        receiverId: 'receiver',
        receipt: reply,
      );
      await RemotePrintHistory.clear(job.id);
      await server.close();
      final offline = (await RemotePrintHistory.offline(now: now)).single;
      expect(koiDecodeReplies(offline).single.rawBytes, raw);
      expect(koiDecodeReplies(offline).single.data, isNull);
      expect(calls, ['old']);
      expect(
        await RemotePrintHistory.offline(
          now: now.add(const Duration(days: 30)),
        ),
        isEmpty,
      );
    },
  );
  testWidgets(
    'diagnostic-only data remains readable after closing the dialog',
    (tester) async {
      final events = <Map<String, dynamic>>[];
      await controller([]).handle({
        'protocolVersion': 2,
        'requestId': job.id,
        'type': 'print',
        'program': program.toJson(),
      }, events.add);
      await prepare(job);
      await RemotePrintHistory.cache(events.last);
      await RemotePrintHistory.clear(job.id);
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: RemotePrintDialog())),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('历史与回包'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('old · unknown'));
      await tester.pumpAndSettle();
      expect(find.textContaining('回包校验失败'), findsOneWidget);
      expect(find.textContaining('已拒绝，仅供诊断'), findsOneWidget);
      expect(find.textContaining('00 41 00 01 02'), findsOneWidget);
      expect(find.textContaining('fd fe ff'), findsOneWidget);
    },
  );
}
