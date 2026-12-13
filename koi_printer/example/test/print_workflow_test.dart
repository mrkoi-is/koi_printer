import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_example/main.dart';
import 'package:koi_printer_example/src/screens/koi_device_management_screen.dart';
import 'package:koi_printer_example/src/screens/koi_remote_receiver_screen.dart';
import 'package:koi_printer_example/src/template/koi_templates.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _ticket = KoiNetworkConnectionConfig(
  deviceName: 'Ticket',
  host: 'printer',
);
const _label = KoiNetworkConnectionConfig(deviceName: 'Label', host: 'label');
const _other = KoiNetworkConnectionConfig(
  deviceName: 'B',
  host: 'printer',
  port: 9200,
);
const _document = KoiTicketDocument(elements: [KoiTextElement(text: 'OK')]);

// Only the physical transport is substituted. The manager, queue, compiler,
// template expansion and transfer receipts are the same ones used in the app.
class _Printer extends Fake implements KoiPrinterAdapter {
  _Printer(this.config);

  @override
  final KoiConnectionConfig config;
  @override
  int sessionId = 1;
  @override
  KoiConnectionState state = KoiConnectionState.ready;
  @override
  bool get isReady => state == KoiConnectionState.ready;
  @override
  Stream<KoiConnectionState> get stateStream => const Stream.empty();
  final writes = <List<int>>[];
  bool fail = false;

  @override
  Future<void> sendChunks(List<List<int>> chunks) async {
    if (fail) throw StateError('断线');
    writes.add(chunks.expand((chunk) => chunk).toList());
  }

  @override
  Future<void> dispose() async {}
}

class _PendingServer extends KoiRemotePrintServer {
  _PendingServer(super.controller);

  final listening = Completer<List<String>>();
  int starts = 0;
  int closes = 0;

  @override
  Future<List<String>> start({int port = 0}) {
    starts++;
    return listening.future;
  }

  @override
  Future<void> close() async {
    closes++;
  }
}

void main() {
  late KoiPrinterStorage storage;
  late KoiPrinterManager manager;
  late _Printer ticket;
  late _Printer label;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = KoiPrinterStorage(await SharedPreferences.getInstance());
    await storage.saveTicketPrinter(
      const KoiDeviceInfo(name: 'Ticket', config: _ticket),
    );
    await storage.saveLabelPrinter(
      const KoiDeviceInfo(name: 'Label', config: _label),
    );
    ticket = _Printer(_ticket);
    label = _Printer(_label);
    manager = KoiPrinterManager(
      storage: storage,
      ticketAdapter: ticket,
      labelAdapter: label,
    );
  });

  tearDown(() async {
    globalTicketDevices.clear();
    globalLabelDevices.clear();
    await manager.close();
    manager.dispose();
  });

  Future<void> mount(WidgetTester tester, Widget home) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider.value(value: storage),
          ChangeNotifierProvider.value(value: manager),
        ],
        child: MaterialApp(home: home),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('both test menus transfer valid receipts and TSPL labels', (
    tester,
  ) async {
    await mount(tester, const KoiDeviceManagementScreen());
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.byType(PopupMenuButton<String>).at(i));
      await tester.pumpAndSettle();
      await tester.tap(find.text('测试打印'));
      await tester.pumpAndSettle();
      expect(find.textContaining('已传输'), findsOneWidget);
    }
    // ESC/POS GS v 0, 25 bytes per row, 200 rows.
    final receipt = String.fromCharCodes(ticket.writes.single);
    const header = '\x1dv0\x00\x19\x00\xc8\x00';
    expect(receipt, contains(header));
    expect(
      receipt.length - receipt.indexOf(header) - header.length,
      greaterThanOrEqualTo(25 * 200),
    );
    final commands = String.fromCharCodes(label.writes.single);
    expect(commands, contains('SIZE 80 mm, 50 mm'));
    expect(commands, contains('PRINT 1'));
    expect(commands, isNot(contains('CUT')));
  });

  testWidgets('preview selects TSPL when switching from a receipt to a label', (
    tester,
  ) async {
    globalLabelDevices.add(KoiBoundDevice(name: 'Label', config: _label));
    await mount(tester, PreviewScreen(onNavigateToDeviceManagement: () {}));
    await tester.tap(find.byType(DropdownButton<int>));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('寄件标签 (6种样式)').last);
    await tester.tap(find.text('寄件标签 (6种样式)').last);
    await tester.pumpAndSettle();
    for (final style in KoiLabelStyle.values) {
      if (style != KoiLabelStyle.style1) {
        await tester.tap(find.byIcon(Icons.tune));
        await tester.pumpAndSettle();
        final selector = find.byType(DropdownButton<KoiLabelStyle>);
        await tester.ensureVisible(selector);
        await tester.pumpAndSettle();
        await tester.tap(selector);
        await tester.pumpAndSettle();
        await tester.tap(find.text(style.name).last);
        await tester.pumpAndSettle();
        await tester.tapAt(const Offset(10, 100));
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('Style${style.index + 1}'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.print));
      await tester.pumpAndSettle();
      expect(find.textContaining('已传输'), findsOneWidget);
      expect(label.writes, hasLength(style.index + 1));
      expect(String.fromCharCodes(label.writes.last), contains('PRINT 1'));
    }
    expect(ticket.writes, isEmpty);
  });

  testWidgets(
    'offline, changed target and partial transfer never report success',
    (tester) async {
      await mount(tester, const Scaffold(body: Text('send')));
      final context = tester.element(find.text('send'));
      Future<void> send(KoiConnectionConfig config) async {
        await executePrintJob(
          context,
          KoiBoundDevice(name: config.deviceName, config: config),
          [_document],
          false,
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('已传输'), findsNothing);
        expect(find.textContaining('已加入后台队列'), findsNothing);
      }

      ticket.state = KoiConnectionState.disconnected;
      await send(_ticket);
      expect(find.textContaining('未连接'), findsOneWidget);
      ticket.state = KoiConnectionState.ready;
      ticket.fail = true;
      await send(_ticket);
      expect(find.textContaining('可能已部分打印'), findsOneWidget);
      ticket.fail = false;
      await storage.saveTicketPrinter(
        const KoiDeviceInfo(name: 'B', config: _other),
      );
      await send(_other);
      await send(_ticket);
      expect(ticket.writes, isEmpty);
    },
  );

  testWidgets('shipment preflights every box before sending the first one', (
    tester,
  ) async {
    await mount(tester, const Scaffold(body: Text('send')));
    final context = tester.element(find.text('send'));
    final device = KoiBoundDevice(name: 'Ticket', config: _ticket);
    final docs = const KoiShipmentTemplate().build(
      const ShipmentBatch(
        province: '湖北省',
        entries: [ShipmentEntry(schoolName: '一中', tabletCount: 11)],
      ),
      const KoiPrintConfig(),
    );
    await executePrintJob(context, device, [
      ...docs,
      const KoiTicketDocument(elements: [KoiTextElement(text: '{{missing}}')]),
    ], false);
    await tester.pumpAndSettle();
    expect(ticket.writes, isEmpty);
    expect(find.textContaining('打印失败'), findsOneWidget);
    await executePrintJob(context, device, docs, false);
    await tester.pumpAndSettle();
    expect(ticket.writes, hasLength(2));
    expect(find.textContaining('已传输'), findsOneWidget);
  });

  testWidgets('receiver locks the target and start button until listening', (
    tester,
  ) async {
    final servers = <_PendingServer>[];
    await mount(
      tester,
      KoiRemoteReceiverScreen(
        openReceiptStore: () async => KoiRemoteMemoryReceiptStore(),
        createServer: (controller) {
          final server = _PendingServer(controller);
          servers.add(server);
          return server;
        },
      ),
    );
    final button = find.text('启动接收');
    await tester.tap(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(servers.single.starts, 1);
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged,
      isNull,
    );
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    servers.single.listening.complete(['ws://localhost:4000']);
    await tester.pumpAndSettle();
    expect(servers.single.closes, 1);
  });

  testWidgets('closing during store open does not create a listener', (
    tester,
  ) async {
    final opening = Completer<KoiRemoteReceiptStore>();
    var starts = 0;
    await mount(
      tester,
      KoiRemoteReceiverScreen(
        openReceiptStore: () => opening.future,
        createServer: (controller) {
          starts++;
          return _PendingServer(controller);
        },
      ),
    );
    await tester.tap(find.text('启动接收'));
    await tester.pumpWidget(const SizedBox.shrink());
    opening.complete(KoiRemoteMemoryReceiptStore());
    await tester.pumpAndSettle();
    expect(starts, 0);
  });

  testWidgets('failed start releases the receiver and permits a retry', (
    tester,
  ) async {
    final servers = <_PendingServer>[];
    await mount(
      tester,
      KoiRemoteReceiverScreen(
        openReceiptStore: () async => KoiRemoteMemoryReceiptStore(),
        createServer: (controller) {
          final server = _PendingServer(controller);
          servers.add(server);
          return server;
        },
      ),
    );
    await tester.tap(find.text('启动接收'));
    await tester.pump();
    servers.single.listening.completeError(StateError('Bind failed'));
    await tester.pumpAndSettle();
    expect(servers.single.closes, 1);
    expect(find.textContaining('Bind failed'), findsOneWidget);
    await tester.tap(find.text('启动接收'));
    await tester.pump();
    servers.last.listening.complete(['ws://localhost:4000']);
    await tester.pumpAndSettle();
    await tester.tap(find.text('停止接收'));
    await tester.pumpAndSettle();
    expect(servers.last.closes, 1);
    expect(find.text('已停止接收'), findsOneWidget);
  });

  test(
    'detaching before reading ACK then restarting recovers one print',
    () async {
      final directory = await Directory.systemTemp.createTemp('koi-default-');
      addTearDown(() => directory.delete(recursive: true));
      final db = await openReceiverReceiptStore(directory: directory.uri);
      addTearDown(db.close);
      KoiRemotePrintController controller(KoiRemoteReceiptStore store) =>
          createReceiverController(
            manager,
            label: false,
            protocol: KoiCommandProtocol.escPos,
            receiptStore: store,
          )!;
      final bound = controller(db);
      final received = Completer<void>();
      final release = Completer<void>();
      final first = KoiRemotePrintServer(
        KoiRemotePrintController(
          receiptStore: db,
          submit: (request) async {
            received.complete();
            await release.future;
            return bound.submit(request);
          },
          cancel: (_) async => fail('detaching the client must not cancel'),
        ),
      );
      addTearDown(() async {
        if (!release.isCompleted) release.complete();
        await first.close();
      });
      final port = Uri.parse((await first.start()).first).port;
      final client = await WebSocket.connect('ws://127.0.0.1:$port');
      client.add(
        jsonEncode({
          'protocolVersion': 1,
          'requestId': 'detached',
          'type': 'print',
          'manifest': const KoiTemplateManifest(
            id: 'id',
            name: 'test',
            document: _document,
          ).toJson(),
        }),
      );
      await received.future.timeout(const Duration(seconds: 5));
      await client.close();
      release.complete();
      await first.close();
      await db.close();

      final reopened = await openReceiverReceiptStore(directory: directory.uri);
      addTearDown(reopened.close);
      expect(reopened.receiverId, db.receiverId);
      final second = KoiRemotePrintServer(controller(reopened));
      addTearDown(second.close);
      final next = Uri.parse((await second.start()).first).port;
      Future<String> status(String id, String receiver) async {
        final connection = await WebSocket.connect('ws://127.0.0.1:$next');
        try {
          connection.add(
            jsonEncode({
              'protocolVersion': 1,
              'type': 'status',
              'receiverId': receiver,
              'requestId': id,
            }),
          );
          final response = jsonDecode(
            await connection.first as String,
          ) as Map<String, dynamic>;
          return response['status'] as String;
        } finally {
          await connection.close();
        }
      }

      expect(await status('detached', db.receiverId), 'transferred');
      expect(await status('detached', 'old-receiver'), 'unknown');
      expect(await status('old-test-id', db.receiverId), 'unknown');
      expect(ticket.writes, hasLength(1));
    },
  );

  test('remote receiver refuses a changed binding or a new session', () async {
    KoiRemotePrintController? start() => createReceiverController(
      manager,
      label: false,
      protocol: KoiCommandProtocol.escPos,
    );
    final controller = start()!;
    Future<String> submit(String id, {String? expectedProfileId}) async {
      final responses = <Map<String, dynamic>>[];
      await controller.handle({
        'protocolVersion': 1,
        'type': 'print',
        'requestId': id,
        if (expectedProfileId != null)
          'options': {'expectedProfileId': expectedProfileId},
        'manifest': const KoiTemplateManifest(
          id: 'id',
          name: 'name',
          document: _document,
        ).toJson(),
      }, responses.add);
      return responses.last['status'] as String;
    }

    expect(await submit('1'), 'transferred');
    expect(await submit('profile', expectedProfileId: 'unmatched'), 'failed');
    await storage.saveTicketPrinter(
      const KoiDeviceInfo(name: 'B', config: _other),
    );
    expect(start(), isNull);
    expect(await submit('2'), 'failed');
    await storage.saveTicketPrinter(
      const KoiDeviceInfo(name: 'Ticket', config: _ticket),
    );
    ticket.sessionId++;
    expect(await submit('3'), 'failed');
    expect(ticket.writes, hasLength(1));
  });

  testWidgets(
    'the receiver can recover receipts while its printer is offline',
    (
      tester,
    ) async {
      final store = KoiRemoteMemoryReceiptStore();
      final first = KoiRemotePrintController(
        receiptStore: store,
        submit: (_) async => const KoiPrintSuccess(bytesSent: 9),
        cancel: (_) async {},
      );
      await first.handle({
        'protocolVersion': 1,
        'type': 'print',
        'requestId': 'original',
        'manifest': const KoiTemplateManifest(
          id: 'id',
          name: 'name',
          document: _document,
        ).toJson(),
      }, (_) {});
      ticket.state = KoiConnectionState.disconnected;
      late _PendingServer server;
      await mount(
        tester,
        KoiRemoteReceiverScreen(
          openReceiptStore: () async => store,
          createServer: (controller) {
            return server = _PendingServer(controller);
          },
        ),
      );
      await tester.tap(find.text('启动接收'));
      await tester.pumpAndSettle();
      server.listening.complete(['ws://localhost:4000']);
      await tester.pumpAndSettle();
      expect(find.textContaining('可查询原作业'), findsOneWidget);
      final replies = <Map<String, dynamic>>[];
      await server.controller.handle({
        'protocolVersion': 1,
        'type': 'status',
        'requestId': 'original',
        'receiverId': store.receiverId,
      }, replies.add);
      expect(replies.single['status'], 'transferred');
      expect(ticket.writes, isEmpty);
    },
  );
}
