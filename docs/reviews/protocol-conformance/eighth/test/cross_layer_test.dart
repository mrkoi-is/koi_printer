import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/services/remote_print_client.dart';
import 'package:koi_printer_editor/services/remote_print_history.dart';
import 'package:koi_printer_editor/widgets/native_command_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:sqlite3/sqlite3.dart';

class _Quota extends InMemorySharedPreferencesStore {
  _Quota() : super.withData({});
  bool allowCopy = false;
  int failures = 0;
  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (!allowCopy && key.startsWith('flutter.koi_v2_copy_')) return false;
    if (key.endsWith('v2_pending_remote_job') && failures > 0) {
      failures--;
      return false;
    }
    return super.setValue(valueType, key, value);
  }
}

const _wire = '^XA^FN0^FH_^FD_41_FF^FS^FH_^HV0,2,_00_41,_FF,F^XZ';
const _commands = [
  ['^XA', <String>[]],
  [
    '^FN',
    ['0'],
  ],
  [
    '^FD <hex>',
    ['41 ff'],
  ],
  ['^FS', <String>[]],
  [
    '^HV <binary>',
    ['0', '2', '00 41', 'ff', 'F'],
  ],
  ['^XZ', <String>[]],
];
const _label = {
  'version': 1,
  'protocol': 'zpl',
  'syntax': [94, 126, 44, 'dots'],
  'sgd': null,
  'commands': _commands,
};

void main() {
  test('manual initial and final syntax independently constrain preview trace', () {
    final base = Directory(Platform.environment['KOI_REPLAY']!);
    var changes = 0;
    var unchanged = 0;
    for (final group in ['cpcl', 'zpl', 'extras']) {
      for (final line in File(
        '${base.path}/$group/cases.jsonl',
      ).readAsLinesSync()) {
        final row = jsonDecode(line) as Map<String, dynamic>;
        final expected = row['expected'] as Map<String, dynamic>;
        if (!expected.containsKey('after')) continue;
        final initial = row['state'] as Map<String, dynamic>;
        final after = expected['after'] as Map<String, dynamic>;
        final zpl = row['protocol'] == 'zpl';
        final keys = zpl
            ? ['formatPrefix', 'controlPrefix', 'delimiter', 'measurementUnit']
            : ['startKey', 'lineMode'];
        final program = KoiNativeProgram.fromJson({
          'version': 1,
          'protocol': row['protocol'],
          'sgd': null,
          'syntax': [for (final key in keys) initial[key]],
          'commands': [
            [row['command'], row['args']],
          ],
        });
        String render(Map<String, dynamic> s) => zpl
            ? 'ZPL ${s["formatPrefix"]}/${s["controlPrefix"]}/${s["delimiter"]} ${s["measurementUnit"]}'
            : 'CPCL ${s["startKey"]} ${s["lineMode"]}';
        final before = render(initial);
        final end = render(after);
        final trace = KoiPreviewRenderer.nativeTrace(program).single;
        if (before == end) {
          unchanged++;
          expect(
            trace,
            startsWith('模拟 · $end · '),
            reason: row['id'] as String,
          );
        } else {
          changes++;
          expect(
            trace,
            startsWith('模拟 · $before → $end · '),
            reason: row['id'] as String,
          );
        }
      }
    }
    expect([unchanged, changes], [1614, 111]);
  });
  testWidgets(
    'unknown target keeps a draft, strict export requires consent and cannot send',
    (tester) async {
      var clip = jsonEncode(_label);
      final channel = tester.binding.defaultBinaryMessenger;
      channel.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') return {'text': clip};
        if (call.method == 'Clipboard.setData') {
          clip = (call.arguments as Map<Object?, Object?>)['text']! as String;
        }
        return null;
      });
      addTearDown(
        () => channel.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.binding.setSurfaceSize(const Size(1200, 1100));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final sent = <KoiNativeProgram>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: NativeCommandDialog(
              initialProtocol: KoiCommandProtocol.zpl,
              onProof: (program, strict, fw) => sent.add(program),
            ),
          ),
        ),
      );
      await tester.tap(find.byTooltip('从剪贴板导入序列 JSON'));
      await tester.pumpAndSettle();
      expect(find.textContaining('预期字段 2 字节'), findsOneWidget);
      await tester.tap(find.text('兼容模式'));
      await tester.pumpAndSettle();
      TextButton send() =>
          tester.widget<TextButton>(find.widgetWithText(TextButton, '原生打样'));
      expect(send().onPressed, isNull);
      await tester.tap(find.text('复制指令字节'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(jsonDecode(clip), _label);
      await tester.tap(find.text('复制指令字节'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认导出'));
      await tester.pumpAndSettle();
      expect(
        clip.split(RegExp(r'\s+')).map((s) => int.parse(s, radix: 16)),
        ascii.encode(_wire),
      );
      expect(send().onPressed, isNull);
      expect(sent, isEmpty);
      await tester.tap(find.text('严格模式'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('原生打样'));
      expect(sent.single.bytes, ascii.encode(_wire));
    },
  );
  test(
    'one TCP label, detached WS client, durable restart, offline binary copy',
    () async {
      final quota = _Quota();
      SharedPreferencesStorePlatform.instance = quota;
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final tcp = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final arrived = Completer<Socket>();
      final written = <int>[];
      final peers = <Socket>[];
      final listener = tcp.listen((socket) {
        peers.add(socket);
        socket.listen((bytes) {
          written.addAll(bytes);
          if (!arrived.isCompleted && written.length >= _wire.length)
            arrived.complete(socket);
        });
      });
      final adapter = KoiNetworkAdapter();
      final queue = KoiPrintJobQueue(adapter: adapter);
      addTearDown(() async {
        await queue.close();
        await adapter.dispose();
        for (final peer in peers) {
          peer.destroy();
        }
        await listener.cancel();
        await tcp.close();
      });
      await adapter.connect(
        KoiNetworkConnectionConfig(
          deviceName: 'loopback',
          host: '127.0.0.1',
          port: tcp.port,
        ),
      );
      final dir = await Directory.systemTemp.createTemp('proof-v2-');
      addTearDown(() => dir.delete(recursive: true));
      final path = '${dir.path}/receipts.sqlite';
      final calls = <String>[];
      Future<({Uri address, Future<void> Function() stop})> start() async {
        final store = await KoiRemoteFileReceiptStore.open(path);
        final server = KoiRemotePrintServer.loopback(
          KoiRemotePrintController(
            receiptStore: store,
            submit: (request) {
              calls.add(request.jobId);
              return queue.submit(request);
            },
            cancel: queue.cancel,
          ),
        );
        final url = Uri.parse((await server.start()).single);
        var closed = false;
        Future<void> stop() async {
          if (closed) return;
          closed = true;
          await server.close();
          await store.close();
        }

        addTearDown(stop);
        return (address: url, stop: stop);
      }

      final first = await start();
      const id = 'one';
      final client = KoiRemotePrintClient();
      final receiver =
          (await client.control(
                first.address,
                id,
                'capabilities',
              ))['receiverId']
              as String;
      const manifest = KoiTemplateManifest(
        id: 'unused',
        name: 'unused',
        document: KoiTicketDocument(elements: []),
      );
      final job = (
        address: first.address.toString(),
        receiverId: receiver,
        id: id,
      );
      await RemotePrintHistory.prepare(
        address: job.address,
        job: job,
        query: false,
        stopped: () => false,
      );
      final result = client.send(
        first.address,
        manifest,
        program: KoiNativeProgram.fromJson(_label),
        requestId: id,
        receiverId: receiver,
      );
      final socket = await arrived.future.timeout(const Duration(seconds: 5));
      await client.close();
      expect((await result)['status'], 'unknown');
      socket.add([0, 65, 65, 255]);
      await socket.flush();
      socket.add([255]);
      await socket.flush();
      await first.stop();
      final second = await start();
      final receipt = await client.send(
        second.address,
        manifest,
        queryOnly: true,
        requestId: id,
        receiverId: receiver,
      );
      expect(receipt['status'], 'transferred');
      expect(receipt['confirmationLevel'], 'transport');
      expect(koiDecodeReplies(receipt).single.step, 4);
      await expectLater(RemotePrintHistory.cache(receipt), throwsStateError);
      await prefs.reload();
      expect((await RemotePrintHistory.read()).pending, job);
      expect(await RemotePrintHistory.offline(), isEmpty);
      quota.allowCopy = true;
      await RemotePrintHistory.cache(receipt);
      await client.control(
        second.address,
        id,
        'synced',
        receiverId: receiver,
        receipt: receipt,
      );
      await second.stop();
      expect(
        koiDecodeReplies((await RemotePrintHistory.offline()).single)
            .single
            .data,
        [0, 65, 65, 255, 255],
      );
      expect(written, ascii.encode(_wire));
      expect(calls, [id]);
    },
  );

  test(
    'reserve released on metadata pressure, persistent failure stops admission',
    () async {
      final quota = _Quota();
      SharedPreferencesStorePlatform.instance = quota;
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      Future<void> prepare(String id) => RemotePrintHistory.prepare(
        address: 'ws://local',
        job: (id: id, address: 'ws://local', receiverId: 'test'),
        stopped: () => false,
        query: false,
      );
      await prepare('seed');
      await RemotePrintHistory.clear('seed');
      quota.failures = 1;
      await prepare('recovered');
      expect((await RemotePrintHistory.read()).pending?.id, 'recovered');
      await RemotePrintHistory.clear('recovered');
      quota.failures = 2;
      await expectLater(prepare('blocked'), throwsStateError);
      await prefs.reload();
      expect((await RemotePrintHistory.read()).pending, isNull);
    },
  );
  test(
    'SQLite capacity failure precedes write and terminal retry never prints',
    () async {
      final directory = await Directory.systemTemp.createTemp('capacity-v2-');
      addTearDown(() => directory.delete(recursive: true));
      final path = '${directory.path}/proof.sqlite';
      final journal = await KoiRemoteFileReceiptStore.open(path);
      addTearDown(journal.close);
      final db = sqlite3.open(path);
      addTearDown(db.close);
      var calls = 0;
      var now = DateTime.utc(2026, 12, 14);
      final controller = KoiRemotePrintController(
        retention: const Duration(hours: 1),
        syncGrace: const Duration(minutes: 5),
        clock: () => now,
        receiptStore: journal,
        cancel: (_) async {},
        submit: (request) async {
          calls++;
          expect(
            db.select('SELECT length(capacity) n FROM reply_space').single['n'],
            greaterThan(5),
          );
          return KoiPrintSuccess(
            jobId: request.jobId,
            bytesSent: _wire.length,
            replies: [
              KoiDeviceReply(
                [0, 65, 65, 255, 255],
                jobId: request.jobId,
                step: 4,
              ),
            ],
          );
        },
      );
      Future<Map<String, dynamic>> send() async {
        final events = <Map<String, dynamic>>[];
        await controller.handle({
          'protocolVersion': 2,
          'type': 'print',
          'requestId': 'unique',
          'receiverId': journal.receiverId,
          'program': _label,
        }, events.add);
        return events.last;
      }

      db.execute(
        "CREATE TRIGGER capacity_full BEFORE INSERT ON reply_space "
        "BEGIN SELECT RAISE(ABORT,'simulated capacity failure'); END",
      );
      expect((await send())['status'], 'unknown');
      expect(calls, 0);
      expect(db.select('SELECT * FROM receipts'), isEmpty);
      db
        ..execute('DROP TRIGGER capacity_full')
        ..execute(
          "CREATE TRIGGER terminal_full BEFORE UPDATE ON receipts "
          "WHEN NEW.pending=0 BEGIN SELECT RAISE(ABORT,'simulated terminal failure'); END",
        );
      expect((await send())['status'], 'unknown');
      expect(calls, 1);
      expect(db.select('SELECT pending FROM receipts').single['pending'], 1);
      expect(db.select('SELECT id FROM reply_space'), hasLength(1));
      db.execute('DROP TRIGGER terminal_full');
      now = now.add(const Duration(minutes: 30));
      final recovered = await send();
      expect(recovered['status'], 'transferred');
      expect(koiDecodeReplies(recovered).single.rawBytes, [
        0,
        65,
        65,
        255,
        255,
      ]);
      expect(db.select('SELECT * FROM reply_space'), isEmpty);
      expect(calls, 1);
      now = now.add(const Duration(minutes: 34));
      expect(await journal.find('unique', now), isNotNull);
      now = now.add(const Duration(minutes: 1));
      expect(await journal.find('unique', now), isNull);
    },
  );
}
