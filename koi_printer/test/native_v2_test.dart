import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:sqlite3/sqlite3.dart';

import 'mock_printer_adapter.dart';

const _profile = KoiPrinterProfile(
  id: 'p',
  name: 'ZT610',
  vendor: 'Zebra',
  protocols: [KoiCommandProtocol.zpl, KoiCommandProtocol.cpcl],
  connections: [KoiConnectionType.ble],
);
const _key = 'media.small_label.enhanced_length_calibration';
const _hv = ('^HV <binary>', ['0', '256', '00 41', 'ff', 'F']);
KoiNativeProgram _label({bool known = true, bool twice = false}) =>
    KoiNativeProgram(
      protocol: KoiCommandProtocol.zpl,
      instructions: [
        ('^XA', []),
        if (known) ...[
          ('^FN', ['0']),
          ('^FD <hex>', ['41 ff']),
          ('^FS', []),
        ],
        _hv,
        if (twice) _hv,
        ('^XZ', []),
      ],
    );

class _Probe extends MockPrinterAdapter implements KoiFramedPrinterAdapter {
  _Probe() : super(initialState: KoiConnectionState.ready);
  final writes = <List<int>>[];
  List<int> raw = [0, 65, 65, 255, 255];
  KoiReplyIntegrity? force;
  @override
  Future<KoiDeviceReply> sendAndReceive(
    List<int> bytes, {
    Duration timeout = const Duration(seconds: 2),
    bool strict = false,
    KoiReplyFraming? framing,
  }) async {
    writes.add(List.of(bytes));
    final rule = framing!;
    expect(rule.inspect(raw), KoiReplyProgress.complete);
    return KoiDeviceReply(
      raw,
      strict: strict,
      sessionId: sessionId,
      integrity:
          force ??
          (rule.verifiesIntegrity
              ? KoiReplyIntegrity.complete
              : KoiReplyIntegrity.unknown),
    );
  }
}

void main() {
  late _Probe device;
  late KoiPrintJobQueue queue;
  late DateTime now;
  setUp(() {
    now = DateTime.utc(2026, 12, 14);
    device = _Probe();
    queue = KoiPrintJobQueue(adapter: device);
    addTearDown(queue.close);
  });
  Future<KoiPrintResult> run(KoiNativeProgram program, {bool strict = false}) =>
      queue.submit(
        KoiPrintRequest(
          documents: const [],
          program: program,
          options: KoiPrintOptions(
            compatibility: strict
                ? KoiCompatibilityMode.strict
                : KoiCompatibilityMode.compatible,
          ),
        ),
        profile: _profile,
      );
  KoiRemotePrintController controller(KoiRemoteReceiptStore store) =>
      KoiRemotePrintController(
        receiptStore: store,
        clock: () => now,
        submit: (request) => queue.submit(request, profile: _profile),
        cancel: queue.cancel,
      );
  Future<Map<String, dynamic>> exchange(
    KoiRemotePrintController peer, {
    String type = 'print',
    String id = 'x',
    int version = 2,
    Map<String, dynamic>? receipt,
  }) async {
    final events = <Map<String, dynamic>>[];
    await peer.handle({
      'type': type,
      'requestId': id,
      'receiverId': peer.receiverId,
      'protocolVersion': version,
      if (type == 'print') 'program': _label().toJson(),
      if (receipt != null) ...{
        'generation': receipt['generation'],
        'replyDigest': receipt['replyDigest'],
      },
    }, events.add);
    return events.last;
  }

  test(
    'literal verification requires the final trailer even after FF',
    () async {
      final label = _label();
      final request = label.steps[4].request;
      final frame = koiReplyFramingForNativeRequest(
        request,
        expectedPayloadBytes: 2,
      )!;
      for (var n = 0; n < 5; n++) {
        expect(
          frame.inspect(device.raw.take(n).toList()),
          KoiReplyProgress.incomplete,
        );
      }
      expect(frame.inspect([...device.raw, 255]), KoiReplyProgress.invalid);
      expect(
        () =>
            koiReplyFramingForNativeRequest(request, expectedPayloadBytes: 257),
        throwsArgumentError,
      );
      final result = await run(label);
      expect(result, isA<KoiPrintSuccess>());
      expect(device.writes.single, label.bytes);
      expect(result.replies.single.step, 4);
      expect(result.replies.single.jobId, result.jobId);
      expect(result.replies.single.data, [0, 65, 65, 255, 255]);
      expect(KoiPreviewRenderer.nativeTrace(label)[4], contains('预期字段 2 字节'));
      device.raw.clear();
      expect(result.replies.single.data, hasLength(5));
      expect(
        () => result.replies.single.rawBytes.clear(),
        throwsUnsupportedError,
      );
    },
  );
  test('unverified length never becomes a strict business value', () async {
    final program = _label(known: false);
    final request = program.steps[1].request;
    device.raw.removeLast();
    final reply = await device.queryNative(request, strict: true);
    expect(reply.rawBytes, [0, 65, 65, 255]);
    expect(reply.data, isNull);
    expect(reply.rejected, isTrue);
    final result = await run(program);
    expect(result.replies.single.diagnostic, 'unknownIntegrity');
    expect(result.replies.single.data, [0, 65, 65, 255]);
  });
  test(
    'ambiguous responses are indivisible and strict rejection precedes I/O',
    () async {
      final label = _label(twice: true);
      expect(
        (await run(label, strict: true)).diagnostics.map((d) => d.code),
        contains('ambiguousBatch'),
      );
      expect(device.writes, isEmpty);
      final result = await run(label);
      expect(device.writes.single, label.bytes);
      expect(result.replies.single.batch, isTrue);
      expect(result.replies.single.step, isNull);
      expect(result.replies.single.data, isNull);
      expect(result.replies.single.rawBytes, device.raw);
    },
  );
  for (final protocol in [KoiCommandProtocol.cpcl, KoiCommandProtocol.zpl]) {
    for (final framing in KoiSgdFraming.values) {
      test(
        '$protocol $framing strict verified SGD and ambiguous ownership',
        () async {
          queue.bindFirmware(
            KoiFirmwareBinding(
              profileId: 'p',
              model: 'ZT610',
              version: 'V96.21.38Z',
              source: KoiFirmwareSource.device,
              deviceId: 'local',
              confirmedAt: now,
            ),
          );
          final program = KoiNativeProgram(
            protocol: protocol,
            framing: framing,
            instructions: const [('getvar $_key', []), ('getvar $_key', [])],
          );
          device.raw = ascii.encode('"enabled"');
          final result = await run(program, strict: true);
          if (framing == KoiSgdFraming.batch) {
            expect(device.writes, isEmpty);
            expect(result, isA<KoiPrintFailure>());
            expect((await run(program)).replies.single.batch, isTrue);
            expect(
              device.writes.single,
              ascii.encode('! U getvar "$_key" getvar "$_key" END \r\n'),
            );
          } else {
            expect(result, isA<KoiPrintSuccess>());
            final suffix = framing == KoiSgdFraming.space ? ' ' : '\r\n';
            expect(
              device.writes,
              List.filled(2, ascii.encode('! U1 getvar "$_key"$suffix')),
            );
            expect(result.replies.map((e) => e.step), [0, 1]);
            device.force = KoiReplyIntegrity.unknown;
            final failed = await run(program, strict: true);
            expect(failed, isA<KoiPrintFailure>());
            expect(failed.replies.single.data, isNull);
            expect(failed.replies.single.rawBytes, device.raw);
            expect(device.writes, hasLength(3));
          }
        },
      );
    }
  }
  for (final disk in [false, true]) {
    test(
      'v2 persists and scopes bytes, sync shortens grace disk=$disk',
      () async {
        final dir = await Directory.systemTemp.createTemp('koi-v2');
        addTearDown(() => dir.delete(recursive: true));
        final path = '${dir.path}/v2.db';
        final memory = KoiRemoteMemoryReceiptStore();
        Future<KoiRemoteReceiptStore> open() async {
          if (!disk) return memory;
          final store = await KoiRemoteFileReceiptStore.open(path);
          addTearDown(store.close);
          return store;
        }

        final store = await open();
        final peer = controller(store);
        expect((await exchange(peer, version: 1))['phase'], 'rejected');
        expect(
          (await exchange(peer, type: 'capabilities'))['nativeReplies'],
          true,
        );
        expect(device.writes, isEmpty);
        final first = await exchange(peer);
        expect(first['status'], 'transferred');
        expect(
          first['expiresAt'],
          now.add(const Duration(days: 37)).toIso8601String(),
        );
        final again = controller(await open());
        final recovered = await exchange(again, type: 'status');
        expect(koiDecodeReplies(recovered).single.rawBytes, [
          0,
          65,
          65,
          255,
          255,
        ]);
        expect(
          () => koiDecodeReplies({...first, 'requestId': 'other'}),
          throwsFormatException,
        );
        expect(
          () => koiDecodeReplies({...first, 'receiverId': 'other'}),
          throwsFormatException,
        );
        expect(
          (await exchange(
            again,
            type: 'synced',
            receipt: {...first, 'replyDigest': 'bad'},
          ))['status'],
          'unknown',
        );
        expect(
          (await exchange(again, type: 'synced', receipt: first))['synced'],
          true,
        );
        expect((await exchange(again))['synced'], true);
        expect(device.writes, hasLength(1));
        await exchange(again, id: 'unsynced');
        now = now.add(const Duration(days: 30));
        expect(await store.find('x', now), isNull);
        expect(await store.find('unsynced', now), isNotNull);
        now = now.add(const Duration(days: 7));
        expect(await store.find('unsynced', now), isNull);
      },
    );
    test(
      'uncertain outcome retains only identity until review disk=$disk',
      () async {
        final dir = await Directory.systemTemp.createTemp('koi-v2');
        addTearDown(() => dir.delete(recursive: true));
        final KoiRemoteReceiptStore store;
        if (disk) {
          final file = await KoiRemoteFileReceiptStore.open(
            '${dir.path}/v2.db',
          );
          addTearDown(file.close);
          store = file;
        } else {
          store = KoiRemoteMemoryReceiptStore();
        }
        device.force = KoiReplyIntegrity.invalid;
        final peer = controller(store);
        final failed = await exchange(peer);
        expect(failed['phase'], 'unknown');
        expect(koiDecodeReplies(failed).single.data, isNull);
        now = now.add(const Duration(days: 38));
        final retained = await exchange(peer);
        expect(retained['replies'], isNull);
        expect(retained['mayHavePrinted'], true);
        expect(device.writes, hasLength(1));
        await exchange(peer, id: 'other');
        expect(device.writes, hasLength(2));
        expect(
          (await exchange(
            peer,
            type: 'reviewed',
            receipt: retained,
          ))['reviewed'],
          true,
        );
        expect(await store.find('x', now), isNull);
      },
    );
  }
  test('v1 reservations cannot leak across the database upgrade', () async {
    final dir = await Directory.systemTemp.createTemp('koi-v1');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/v1.db';
    sqlite3.open(path)
      ..execute('CREATE TABLE receiver (id TEXT)')
      ..execute("INSERT INTO receiver VALUES ('old')")
      ..execute(
        'CREATE TABLE receipts(id,fingerprint,reserved, '
        'expires,pending,response)',
      )
      ..execute("INSERT INTO receipts VALUES ('x','old',0,0,1,'{}')")
      ..execute('PRAGMA user_version=1')
      ..close();
    final current = await KoiRemoteFileReceiptStore.open(path);
    addTearDown(current.close);
    expect(current.receiverId, isNot('old'));
    expect(await current.find('x', now), isNull);
  });
}
