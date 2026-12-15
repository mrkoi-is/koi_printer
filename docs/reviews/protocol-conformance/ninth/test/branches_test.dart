import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/services/remote_print_history.dart';
import 'package:koi_printer_editor/widgets/native_command_dialog.dart';
import 'package:koi_printer_editor/widgets/remote_print_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _Full extends InMemorySharedPreferencesStore {
  _Full() : super.withData({});
  bool full = true;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (full && key.startsWith('flutter.koi_v2_copy_')) return false;
    return super.setValue(valueType, key, value);
  }
}

KoiNativeProgram _label(
  String a,
  String b,
  String owner, {
  bool fs = false,
  String count = '3',
}) => KoiNativeProgram(
  protocol: KoiCommandProtocol.zpl,
  instructions: [
    ('^XA', []),
    ('^FN', [a]),
    ('^FD <hex>', ['00 ff 41']),
    ('^FS', []),
    ('^FN', [b]),
    ('^FD <hex>', ['42']),
    ('^FS', []),
    ('^HV <binary>', [owner, count, '00 41', 'ff', 'F']),
    if (fs) ('^FS', []),
    ('^XZ', []),
  ],
);

const _read = 'getvar device.languages';
const _wire = '! U1 getvar "device.languages"\r\n';
KoiNativeProgram _query(KoiSgdFraming framing) => KoiNativeProgram(
  protocol: KoiCommandProtocol.zpl,
  framing: framing,
  instructions: const [(_read, []), (_read, []), (_read, [])],
);

void main() {
  final source = File(Platform.environment['KOI_TSC_NINTH']!);
  test('TSC manual pp.17,50,321 and exact MB listings', () {
    final listings = source
        .readAsLinesSync()
        .skip(1)
        .map((s) => s.split('\t'))
        .toList();
    expect(listings, hasLength(41));
    final mb = listings.singleWhere((row) => row.first == 'MB240 Series');
    expect(mb[1], 'A2.17_EZD');
    expect(
      mb[3].split(', '),
      unorderedEquals(['MB240', 'MB340', 'MB240T', 'MB340T']),
    );
    for (final model in [
      ...mb[3].split(', '),
      'MB241',
      'ML240P',
      'MB240 Series',
      'mb240',
      'MB240 ',
      null,
    ]) {
      for (final id in ['p', 'stale']) {
        const profile = KoiPrinterProfile(
          id: 'p',
          name: 'TSC',
          vendor: 'TSC',
          protocols: [KoiCommandProtocol.tspl],
          connections: [KoiConnectionType.network],
        );
        final firmware = KoiFirmwareBinding(
          model: model,
          deviceId: 'manual',
          profileId: id,
          version: mb[1],
          confirmedAt: DateTime.utc(2026),
          source: KoiFirmwareSource.manual,
        );
        final verified =
            const {'MB240', 'MB340', 'MB240T', 'MB340T'}.contains(model) &&
            id == 'p';
        for (final mode in KoiCompatibilityMode.values) {
          for (final (command, arg, code) in [
            ('EXPORT CONFIG', 'Save2026.CFG', 'unsupportedFirmware'),
            ('SET MENULOCK', 'ON', null),
            ('SET RESPONSE', 'ON', 'unknownFirmware'),
          ]) {
            final expected = verified ? code : 'unknownFirmware';
            final issues = KoiNativeProgram(
              protocol: KoiCommandProtocol.tspl,
              instructions: [
                (command, [arg]),
              ],
            ).checkTarget(profile, mode: mode, firmware: firmware);
            expect(
              issues
                  .where((i) => i.code != 'unverifiedRaw')
                  .map((i) => (i.code, i.isError)),
              [
                if (expected != null)
                  (
                    expected,
                    mode == KoiCompatibilityMode.strict ||
                        expected == 'unsupportedFirmware',
                  ),
              ],
              reason: '$model $id $mode $command',
            );
          }
        }
      }
    }
  });

  for (final protocol in [KoiCommandProtocol.cpcl, KoiCommandProtocol.zpl]) {
    for (final framing in KoiSgdFraming.values) {
      test('$protocol $framing scoped verb evidence and pause simulation', () {
        const setter = 'setvar "device.unpause" ""';
        const get = 'getvar "device.languages"';
        const resume = 'do "device.unpause" "now"';
        String wrap(List<String> ops) => switch (framing) {
          KoiSgdFraming.crLf => ops.map((s) => '! U1 $s\r\n').join(),
          KoiSgdFraming.space => ops.map((s) => '! U1 $s ').join(),
          KoiSgdFraming.batch => '! U ' + ops.join(' ') + ' END \r\n',
        };
        final sequence = wrap([get, setter, resume, setter]);
        for (final mode in KoiCompatibilityMode.values) {
          for (final text in [
            sequence,
            '^FD$sequence^FS',
            sequence + 'binary',
            wrap([get, resume]),
            wrap(['setvar "other" "device.unpause"']),
          ]) {
            final issues = koiCompatibilityIssues(
              KoiLabelDocument(elements: [KoiRawCommandElement(text)]),
              protocol,
              mode: mode,
              profileId: 'p',
            );
            expect(
              issues
                  .where((e) => e.code == 'ambiguousSgdSetter')
                  .map((e) => (e.path, e.isError)),
              [
                if (text == sequence)
                  for (final i in [1, 3])
                    (
                      'elements[0].commands[$i]',
                      mode == KoiCompatibilityMode.strict,
                    ),
              ],
            );
          }
        }
        for (final verb in ['do', 'setvar']) {
          final program = KoiNativeProgram(
            protocol: protocol,
            framing: framing,
            instructions: [
              ('$verb device.pause', []),
              (_read, []),
              ('do device.unpause', []),
              ('do device.reset', []),
            ],
          );
          expect(
            program.bytes,
            ascii.encode(
              wrap([
                '$verb "device.pause" ""',
                get,
                resume,
                'do "device.reset" ""',
              ]),
            ),
          );
          final trace = KoiPreviewRenderer.nativeTrace(program);
          expect(trace[0], endsWith('未知 → 暂停'));
          expect(trace[1], endsWith('暂停 → 暂停'));
          expect(trace[2], endsWith('暂停 → 解除暂停'));
          expect(trace[3], endsWith('解除暂停 → 未知'));
        }
      });
    }
  }
  test('ZPL field identity, duplicates, upper bounds and final FS', () {
    for (final fs in [true, false]) {
      for (final (a, b, owner, count, expected) in [
        ('1', '2', '1', '3', 3),
        ('1', '2', '2', '3', 1),
        ('1', '2', '1', '2', null),
        ('1', '2', '3', '3', null),
        ('1', '1', '1', '3', null),
      ]) {
        final program = _label(a, b, owner, count: count, fs: fs);
        expect(program.verificationLength(7), expected);
        expect(program.verificationLength(-1), isNull);
        expect(program.verificationLength(8), isNull);
        expect(program.verificationLength(4), isNull);
        final text = KoiPreviewRenderer.nativeTrace(program)[7];
        expect(
          text,
          endsWith(expected == null ? '等待设备回包' : '预期字段 $expected 字节'),
        );
      }
    }
    final program = KoiNativeProgram(
      protocol: KoiCommandProtocol.zpl,
      instructions: const [('~PP', []), ('~PS', [])],
    );
    expect(KoiPreviewRenderer.nativeTrace(program).last, endsWith('暂停 → 解除暂停'));
  });

  testWidgets(
    'two fields survive editor import, verification trace and export',
    (tester) async {
      var clip = jsonEncode(_label('1', '2', '1', fs: true).toJson());
      final channel = tester.binding.defaultBinaryMessenger;
      channel.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.getData') return {'text': clip};
        if (call.method == 'Clipboard.setData')
          clip = (call.arguments as Map)['text'] as String;
        return null;
      });
      addTearDown(
        () => channel.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.binding.setSurfaceSize(const Size(1300, 1600));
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
      expect(find.textContaining('预期字段 3 字节'), findsOneWidget);
      await tester.tap(find.text('原生打样'));
      await tester.pumpAndSettle();
      expect(
        sent.single.bytes,
        ascii.encode(
          '^XA^FN1^FH_^FD_00_FF_41^FS^FN2^FH_^FD_42^FS^FH_^HV1,3,_00_41,_FF,F^FS^XZ',
        ),
      );
    },
  );

  for (final framing in [KoiSgdFraming.crLf, KoiSgdFraming.space]) {
    test(
      'TCP EOF after partial bytes in $framing stops subsequent writes and persists evidence',
      () async {
        final tcp = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        final bytes = <int>[];
        final peers = <Socket>[];
        final listener = tcp.listen((socket) {
          peers.add(socket);
          socket.listen((part) async {
            bytes.addAll(part);
            if (bytes.length ==
                _wire.length - (framing == KoiSgdFraming.space ? 1 : 0)) {
              socket.add([34, 0, 255]);
              await socket.flush();
              await socket.close();
            }
          });
        });
        final adapter = KoiNetworkAdapter();
        final queue = KoiPrintJobQueue(adapter: adapter);
        addTearDown(() async {
          await queue.close();
          await adapter.dispose();
          for (final s in peers) {
            s.destroy();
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
        final dir = await Directory.systemTemp.createTemp('ninth-');
        addTearDown(() => dir.delete(recursive: true));
        final path = dir.path + '/db';
        final store = await KoiRemoteFileReceiptStore.open(path);
        addTearDown(store.close);
        final controller = KoiRemotePrintController(
          receiptStore: store,
          submit: queue.submit,
          cancel: queue.cancel,
        );
        final events = <Map<String, dynamic>>[];
        final msg = {
          'protocolVersion': 2,
          'requestId': 'broken',
          'type': 'print',
          'program': _query(framing).toJson(),
          'receiverId': store.receiverId,
        };
        await controller.handle(msg, events.add);
        final result = events.last;
        expect(result['phase'], 'unknown', reason: result.toString());
        final reply = koiDecodeReplies(result).single;
        expect(reply.data, isNull);
        expect(reply.rawBytes, [34, 0, 255]);
        expect(reply.step, 0);
        expect(
          (result['commands'] as List).map((e) => (e as Map)['execution']),
          ['diagnostic', 'notSent', 'notSent'],
        );
        expect(
          bytes,
          ascii.encode(
            framing == KoiSgdFraming.space
                ? '! U1 getvar "device.languages" '
                : _wire,
          ),
        );
        await store.close();
        final fresh = await KoiRemoteFileReceiptStore.open(path);
        addTearDown(fresh.close);
        final retry = KoiRemotePrintController(
          receiptStore: fresh,
          submit: (_) => throw StateError('duplicate'),
          cancel: queue.cancel,
        );
        await retry.handle(msg, events.add);
        expect(koiDecodeReplies(events.last).single.rawBytes, [34, 0, 255]);
        final saved = await fresh.find(
          'broken',
          DateTime.now().add(const Duration(days: 100)),
        );
        expect(saved!.needsReview, isTrue);
      },
    );
  }

  testWidgets(
    'deferred sync has no phantom copy and history distinguishes a skipped step',
    (tester) async {
      final prefs = _Full();
      SharedPreferencesStorePlatform.instance = prefs;
      await (await SharedPreferences.getInstance()).reload();
      const job = (
        id: 'retry',
        receiverId: 'receiver',
        address: 'ws://localhost:1234',
      );
      final events = <Map<String, dynamic>>[];
      final controller = KoiRemotePrintController(
        receiptStore: KoiRemoteMemoryReceiptStore(receiverId: job.receiverId),
        cancel: (_) async {},
        submit: (request) async => KoiPrintFailure(
          jobId: job.id,
          error: 'invalid',
          mayHavePrinted: true,
          bytesSent: 2 * _wire.length,
          replies: [
            KoiDeviceReply([65], step: 0, jobId: job.id),
            KoiDeviceReply(
              [0, 255],
              step: 1,
              jobId: job.id,
              truncated: true,
              integrity: KoiReplyIntegrity.invalid,
            ),
          ],
        ),
      );
      await controller.handle({
        'protocolVersion': 2,
        'requestId': job.id,
        'type': 'print',
        'program': _query(KoiSgdFraming.crLf).toJson(),
      }, events.add);
      final receipt = events.last;
      await RemotePrintHistory.prepare(
        address: job.address,
        job: job,
        query: false,
        stopped: () => false,
      );
      await expectLater(RemotePrintHistory.cache(receipt), throwsStateError);
      expect(await RemotePrintHistory.offline(), isEmpty);
      expect((await RemotePrintHistory.read()).pending, job);
      prefs.full = false;
      await RemotePrintHistory.cache(receipt);
      await RemotePrintHistory.clear(job.id);
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: RemotePrintDialog())),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('历史与回包'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('retry · unknown'));
      await tester.pumpAndSettle();
      for (final text in [
        '1. $_read · 已收到完整回包',
        '2. $_read · 回包校验失败',
        '3. $_read · 未发送',
        '仅保留前缀',
        '00 ff',
      ]) {
        expect(find.textContaining(text), findsOneWidget);
      }
    },
  );
}
