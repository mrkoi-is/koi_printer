import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/services/remote_print_history.dart';
import 'package:koi_printer_editor/widgets/native_command_dialog.dart';
import 'package:koi_printer_editor/widgets/remote_print_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import '../../../../../koi_printer/test/mock_printer_adapter.dart';

const _profile = KoiPrinterProfile(
  id: 'z',
  name: 'Fixture',
  vendor: 'Zebra',
  protocols: [KoiCommandProtocol.zpl],
  connections: [KoiConnectionType.network],
);
const _local = (
  id: 'receipt',
  receiverId: 'office',
  address: 'ws://localhost:1234',
);
KoiFirmwareBinding _hc({String profile = 'z', String model = 'HC100'}) =>
    KoiFirmwareBinding(
      deviceId: 'local',
      profileId: profile,
      model: model,
      version: 'V54.17.12Z',
      source: KoiFirmwareSource.device,
      confirmedAt: DateTime.utc(2026, 12, 14),
    );
final _rate = KoiNativeProgram(
  protocol: KoiCommandProtocol.zpl,
  instructions: const [
    ('^PR', ['A', '8', 'D']),
    ('^PR', ['4', '', '']),
  ],
);

Future<Map<String, dynamic>> _response({bool batch = false}) async {
  final program = KoiNativeProgram(
    protocol: KoiCommandProtocol.zpl,
    framing: batch ? KoiSgdFraming.batch : KoiSgdFraming.crLf,
    instructions: const [
      ('getvar device.languages', []),
      ('getvar device.languages', []),
    ],
  );
  final c = KoiRemotePrintController(
    receiptStore: KoiRemoteMemoryReceiptStore(receiverId: 'office'),
    cancel: (_) async {},
    submit: (r) async => KoiPrintSuccess(
      jobId: r.jobId,
      bytesSent: program.bytes.length,
      replies: [
        if (batch)
          KoiDeviceReply(
            [0, 255],
            sessionId: 5,
            batch: true,
            integrity: KoiReplyIntegrity.unknown,
          )
        else
          for (int i = 0; i < 2; i++)
            KoiDeviceReply([i * 255], sessionId: 5, step: i),
      ],
    ),
  );
  final events = <Map<String, dynamic>>[];
  await c.handle({
    'protocolVersion': 2,
    'type': 'print',
    'program': program.toJson(),
    'requestId': 'receipt',
  }, events.add);
  return jsonDecode(jsonEncode(events.last)) as Map<String, dynamic>;
}

Future<void> _prepare() => RemotePrintHistory.prepare(
  address: _local.address,
  job: _local,
  query: false,
  stopped: () => false,
);
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferencesStorePlatform.instance =
        InMemorySharedPreferencesStore.withData({});
    await (await SharedPreferences.getInstance()).reload();
  });
  for (final mode in KoiCompatibilityMode.values) {
    test('P1 HC100 $mode zero writes', () async {
      final device = MockPrinterAdapter(initialState: KoiConnectionState.ready);
      final queue = KoiPrintJobQueue(adapter: device);
      addTearDown(device.dispose);
      addTearDown(queue.close);
      queue.bindFirmware(_hc());
      final result = await queue.submit(
        KoiPrintRequest(
          documents: const [],
          program: _rate,
          options: KoiPrintOptions(compatibility: mode),
        ),
        profile: _profile,
      );
      expect(result, isA<KoiPrintFailure>());
      expect(
        result.diagnostics
            .where((e) => e.code == 'unsupportedPrintRate')
            .map((e) => e.path),
        ['commands[0]', 'commands[1]'],
      );
      expect(device.sentChunks, isEmpty);
      expect(result.bytesSent, 0);
      for (final fw in [
        _hc(profile: 'stale'),
        _hc(model: 'HC100 Plus'),
        null,
      ]) {
        expect(
          _rate
              .checkTarget(_profile, mode: mode, firmware: fw)
              .where((e) => e.code == 'unsupportedPrintRate'),
          isEmpty,
        );
      }
    });
  }
  test('P4 requested speed changes and omitted defaults', () {
    final trace = KoiPreviewRenderer.nativeTrace(_rate);
    expect(trace.first, endsWith('打印 2 · 走纸 8 · 回退 6'));
    expect(trace.last, endsWith('打印 4 · 走纸 6 · 回退 2'));
    expect(
      KoiPreviewRenderer.nativeTrace(_rate, firmware: _hc()),
      everyElement(endsWith('HC100 忽略调速')),
    );
  });
  for (final variant in [
    'session',
    'order',
    'repeat',
    'negative',
    'overrun',
    'length',
    'encoding',
    'digest',
    'generation',
    'frameContext',
    'stepFlag',
    'execution',
    'strictType',
    'truncatedType',
    'rejectedFlag',
    'frameBatch',
    'drop',
    'strip',
    'status',
    'batch',
    'type',
    'integrity',
    'truncated',
  ]) {
    test('P5 reject $variant even with recomputed frame checksum', () async {
      final response = await _response(batch: variant == 'batch');
      final frames = (response['replies'] as List).cast<Map<String, dynamic>>();
      final commands = (response['commands'] as List)
          .cast<Map<String, dynamic>>();
      expect(koiDecodeReplies(response).expand((r) => r.rawBytes), [0, 255]);
      switch (variant) {
        case 'order':
          frames.insert(0, frames.removeLast());
        case 'repeat':
          frames.last['step'] = 0;
        case 'negative':
          frames.first['step'] = -1;
        case 'overrun':
          frames.last['step'] = commands.length;
        case 'length':
          frames.first['length'] = 0;
        case 'encoding':
          frames.first['bytes'] = '@!';
        case 'digest':
          frames.first['sha256'] = frames.last['sha256'];
        case 'generation':
          response['generation'] = 'another';
        case 'frameContext':
          frames.last.remove('context');
        case 'stepFlag':
          commands.last['expectsReply'] = false;
        case 'execution':
          commands.last.remove('execution');
        case 'strictType':
          frames.first['strict'] = 1;
        case 'truncatedType':
          frames.first['truncated'] = 'false';
        case 'rejectedFlag':
          frames.first['rejected'] = true;
        case 'frameBatch':
          frames.first['batch'] = true;
        case 'session':
          frames.last['session'] = 6;
        case 'drop':
          frames.removeLast();
        case 'strip':
          response
            ..remove('replies')
            ..remove('replyDigest');
        case 'status':
          frames[0]
            ..['integrity'] = 'unknown'
            ..['diagnostic'] = 'unknownIntegrity';
        case 'batch':
          frames.first
            ..['batch'] = false
            ..['step'] = 0
            ..['diagnostic'] = 'unknownIntegrity';
        case 'type':
          commands.first['id'] = null;
        case 'integrity':
          frames.first['integrity'] = 'damaged';
        case 'truncated':
          frames.first
            ..['truncated'] = true
            ..['diagnostic'] = 'captureTruncated'
            ..['rejected'] = true;
      }
      if (variant != 'strip')
        response['replyDigest'] = koiReplyDigest('office', 'receipt', frames);
      expect(() => koiDecodeReplies(response), throwsFormatException);
    });
  }
  test(
    'P6 custom expiry, damaged index, deferred lookup and offline batch',
    () async {
      final now = DateTime.utc(2026, 12, 14);
      final prefs = await SharedPreferences.getInstance();
      await _prepare();
      await RemotePrintHistory.defer(_local);
      final key = prefs.getKeys().singleWhere(
        (k) => k.startsWith('koi_v2_lookup_'),
      );
      await prefs.setString('${key}_wrong', prefs.getString(key)!);
      var errors = 0;
      expect(await RemotePrintHistory.deferred(onDamaged: () => errors++), [
        _local,
      ]);
      expect(errors, 1);
      await RemotePrintHistory.restore(_local);
      final response = await _response(batch: true);
      await RemotePrintHistory.cache(
        response,
        retention: const Duration(hours: 1),
        now: now,
      );
      final expiry = now.add(const Duration(hours: 1));
      final cached = (await RemotePrintHistory.offline(
        now: expiry.subtract(const Duration(microseconds: 1)),
      )).single;
      final reply = koiDecodeReplies(cached).single;
      expect(reply.batch, isTrue);
      expect(reply.rawBytes, [0, 255]);
      expect(reply.step, isNull);
      expect(await RemotePrintHistory.offline(now: expiry), isEmpty);
      expect(
        await RemotePrintHistory.deferred(onDamaged: () => errors++),
        isEmpty,
      );
      expect(errors, 2);
    },
  );
  test('P6 duplicate sync must match digest and retain original expiry', () {
    final at = DateTime.utc(2026);
    final row = KoiRemoteReceipt(
      requestId: 'one',
      fingerprint: 'x',
      reservedAt: at,
      expiresAt: at.add(const Duration(days: 37)),
      response: {
        'replyDigest': 'abc',
        'normalExpiry': at.add(const Duration(days: 30)).toIso8601String(),
      },
    );
    final saved = row.acknowledge(false, 'abc', at);
    expect(
      saved.acknowledge(false, 'abc', at.add(const Duration(days: 1))),
      same(saved),
    );
    expect(saved.expiresAt, at.add(const Duration(days: 30)));
    expect(() => saved.acknowledge(false, 'old', at), throwsStateError);
  });
  test('P6 generation expiry and damaged cache replacement', () async {
    final now = DateTime.utc(2026, 1, 1);
    final old = await _response();
    final fresh = await _response();
    await _prepare();
    await RemotePrintHistory.cache(old, now: now);
    await RemotePrintHistory.cache(old, now: now.add(const Duration(days: 2)));
    final oldCopy = (await RemotePrintHistory.offline(now: now)).single;
    expect(
      DateTime.parse(oldCopy['localExpiry'] as String),
      now.add(const Duration(days: 30)),
    );
    await RemotePrintHistory.cache(
      fresh,
      now: now.add(const Duration(days: 10)),
    );
    final later = now.add(const Duration(days: 31));
    expect(
      (await RemotePrintHistory.offline(now: later)).single['generation'],
      fresh['generation'],
    );
    final prefs = await SharedPreferences.getInstance();
    final key = prefs.getKeys().singleWhere(
      (k) => k.startsWith('koi_v2_copy_'),
    );
    await prefs.setString(key, 'broken');
    await expectLater(
      RemotePrintHistory.offline(now: later),
      throwsFormatException,
    );
    await RemotePrintHistory.cache(fresh, now: later);
    expect(
      koiDecodeReplies((await RemotePrintHistory.offline(now: later)).single)
          .length,
      2,
    );
    expect(
      await RemotePrintHistory.offline(
        now: later.add(const Duration(days: 30)),
      ),
      isEmpty,
    );
  });
  testWidgets('P7 offline damaged siblings do not hide good records', (
    tester,
  ) async {
    await _prepare();
    await RemotePrintHistory.cache(await _response());
    await RemotePrintHistory.clear(_local.id);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('koi_v2_copy_bad', '{');
    await prefs.setString(
      'koi_v2_lookup_bad',
      '{"id":"other","address":"local"}',
    );
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: RemotePrintDialog())),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('历史与回包'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 条本地记录损坏'), findsOneWidget);
    expect(find.textContaining('receipt · transferred'), findsOneWidget);
    expect(prefs.getString('koi_v2_copy_bad'), '{');
    expect(find.textContaining('恢复查单 other'), findsNothing);
  });
  testWidgets('P8 editor HC100 preview and confirmation button agree', (
    tester,
  ) async {
    final channel = tester.binding.defaultBinaryMessenger;
    channel.setMockMethodCallHandler(
      SystemChannels.platform,
      (m) async => m.method == 'Clipboard.getData'
          ? {'text': jsonEncode(_rate.toJson())}
          : null,
    );
    addTearDown(
      () => channel.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.binding.setSurfaceSize(const Size(1200, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NativeCommandDialog(
            profile: _profile,
            firmware: _hc(),
            initialProtocol: KoiCommandProtocol.zpl,
            onProof: (_, _, _) => fail('blocked job escaped'),
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('从剪贴板导入序列 JSON'));
    await tester.pumpAndSettle();
    expect(find.textContaining('HC100 忽略调速'), findsNWidgets(2));
    for (final mode in ['兼容模式', '严格模式']) {
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, '原生打样'))
            .onPressed,
        isNull,
      );
      await tester.tap(find.text(mode));
      await tester.pumpAndSettle();
    }
  });
}
