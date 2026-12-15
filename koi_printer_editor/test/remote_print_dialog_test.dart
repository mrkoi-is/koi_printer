import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/koi_printer_editor.dart';
import 'package:koi_printer_editor/services/remote_print_client.dart';
import 'package:koi_printer_editor/widgets/remote_print_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

const _addressKey = 'koi_last_remote_ip';
const _pendingKey = 'koi_v2_pending_remote_job';
const _scopeKey = 'koi_v2_pending_remote_scope';
const _address = 'ws://127.0.0.1:8080';

class FakeClient extends KoiRemotePrintClient {
  FakeClient(this.response);
  Map<String, dynamic>? response;
  Completer<Map<String, dynamic>>? reply;
  bool queried = false;
  bool strict = false;
  bool approved = false;
  int cancellations = 0;
  final ids = <String?>[];
  final protocols = <KoiCommandProtocol?>[];
  final profiles = <String?>[];
  final rasterizeFlags = <bool?>[];
  final manifests = <KoiTemplateManifest>[];
  final receivers = <String?>[];
  @override
  String? get requestId => 'proof-test';

  @override
  void cancel() => cancellations++;

  @override
  Future<Map<String, dynamic>> send(
    Uri address,
    KoiTemplateManifest manifest, {
    KoiNativeProgram? program,
    void Function(String)? onStatus,
    void Function(Map<String, dynamic>)? onReceipt,
    KoiCommandProtocol? protocol,
    bool strictCompatibility = false,
    bool previewDifferencesConfirmed = false,
    String? expectedProfileId,
    bool? rasterizeLabelChinese,
    int copies = 1,
    KoiPaperSize? paperSize,
    Duration executionTimeout = const Duration(seconds: 130),
    String? requestId,
    String? receiverId,
    bool queryOnly = false,
  }) async {
    queried = queryOnly;
    ids.add(requestId);
    strict = strictCompatibility;
    approved = previewDifferencesConfirmed;
    protocols.add(protocol);
    profiles.add(expectedProfileId);
    manifests.add(manifest);
    rasterizeFlags.add(rasterizeLabelChinese);
    receivers.add(receiverId);
    onStatus?.call('accepted');
    final result = await reply?.future ?? response;
    if (result == null && !queryOnly) throw StateError('Connection lost');
    final receipt = result ?? {'status': 'unknown'};
    onReceipt?.call(receipt);
    return receipt;
  }
}

class _HeldPreferences extends InMemorySharedPreferencesStore {
  _HeldPreferences(this.key, Map<String, Object> initial)
    : super.withData({
        for (final entry in initial.entries)
          'flutter.${entry.key}': entry.value,
      });

  final String key;
  final started = Completer<void>();
  final release = Completer<void>();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key == 'flutter.${this.key}' && !started.isCompleted) {
      started.complete();
      await release.future;
    }
    return super.setValue(valueType, key, value);
  }
}

Widget _dialog(EditorState state, KoiRemotePrintClient client) =>
    ChangeNotifierProvider.value(
      value: state,
      child: MaterialApp(
        home: Scaffold(body: RemotePrintDialog(client: client)),
      ),
    );

void main() {
  for (final choice in ['取消', '另存兼容模板', '仅本次转换并发送']) {
    testWidgets('Unsupported native QR: $choice', (tester) async {
      SharedPreferences.setMockInitialValues({_addressKey: _address});
      final client = FakeClient({'status': 'transferred', 'bytesSent': 1});
      final state =
          EditorState(
            initialElements: [
              EditorElement(
                id: 'qr',
                element: const KoiQrCodeElement(
                  data: 'sample',
                  strategy: KoiQrRenderStrategy.normal,
                ),
              ),
            ],
          )..setPreviewProfile(
            const KoiPrinterProfile(
              id: 'legacy',
              name: 'Legacy',
              vendor: 'test',
              protocols: [KoiCommandProtocol.escPos],
              connections: [KoiConnectionType.ble],
              supportsQrCode: false,
            ),
          );
      addTearDown(state.dispose);
      final before = state.manifest.toJsonString();
      await tester.pumpWidget(_dialog(state, client));
      await tester.pumpAndSettle();
      await tester.tap(find.text('发送打样'));
      await tester.pumpAndSettle();
      expect(client.ids, isEmpty);
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();
      expect(state.manifest.toJsonString(), before);
      final saved = await state.repository.list();
      expect(saved, hasLength(choice == '另存兼容模板' ? 1 : 0));
      expect(client.manifests, hasLength(choice == '仅本次转换并发送' ? 1 : 0));
      for (final manifest in [...saved, ...client.manifests]) {
        final doc = manifest.document as KoiTicketDocument;
        final qr = doc.elements.single as KoiQrCodeElement;
        expect(qr.strategy, KoiQrRenderStrategy.img);
        expect(qr.data, 'sample');
      }
    });
  }
  testWidgets('Strict font mismatch needs explicit approval', (tester) async {
    SharedPreferences.setMockInitialValues({_addressKey: _address});
    final client = FakeClient({'status': 'transferred', 'bytesSent': 1});
    final state =
        EditorState(
          initialElements: [
            EditorElement(
              id: 'media',
              element: const KoiLabelSetupElement(widthMm: 50, heightMm: 25),
            ),
            EditorElement(
              id: 'text',
              element: const KoiPositionedTextElement(
                x: 5,
                y: 5,
                font: '3',
                text: 'ABC',
              ),
            ),
            EditorElement(id: 'print', element: const KoiLabelPrintElement()),
          ],
        )..setPreviewProfile(
          const KoiPrinterProfile(
            id: 'label',
            name: 'label',
            vendor: 'test',
            protocols: [KoiCommandProtocol.tspl],
            connections: [KoiConnectionType.ble],
          ),
        );
    addTearDown(state.dispose);
    await tester.pumpWidget(_dialog(state, client));
    await tester.pumpAndSettle();
    await tester.tap(find.text('严格校验机型与固件'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('发送打样'));
    await tester.pumpAndSettle();
    expect(client.ids, isEmpty);
    await tester.tap(find.text('发送原始指令'));
    await tester.pumpAndSettle();
    expect(client.strict, isTrue);
    expect(client.approved, isTrue);
    expect(client.manifests.single.toJson(), state.manifest.toJson());
  });

  testWidgets('unmount before persistence completes aborts submission', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = _HeldPreferences(_scopeKey, {_addressKey: _address});
    SharedPreferencesStorePlatform.instance = prefs;
    final client = FakeClient({'status': 'transferred', 'bytesSent': 1});
    final state = EditorState();
    addTearDown(state.dispose);
    await tester.pumpWidget(_dialog(state, client));
    await tester.pumpAndSettle();
    await tester.tap(find.text('发送打样'));
    await tester.pump();
    expect(prefs.started.isCompleted, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(client.ids, isEmpty);
    prefs.release.complete();
    await tester.pumpAndSettle();
    expect(client.ids, isEmpty);
    expect(
      (await prefs.getAll()).keys,
      isNot(contains('flutter.$_pendingKey')),
    );
    expect((await prefs.getAll()).keys, isNot(contains('flutter.$_scopeKey')));
  });

  testWidgets('the template and all options use the same click-time snapshot', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = _HeldPreferences(_pendingKey, {_addressKey: _address});
    SharedPreferencesStorePlatform.instance = prefs;
    final client = FakeClient({'status': 'transferred', 'bytesSent': 1});
    final state = EditorState(
      initialElements: [
        EditorElement(
          id: 'setup',
          element: const KoiLabelSetupElement(widthMm: 80, heightMm: 50),
        ),
        EditorElement(
          id: 'text',
          element: const KoiPositionedTextElement(
            x: 20,
            y: 20,
            text: 'ORIGINAL',
          ),
        ),
      ],
    );
    addTearDown(state.dispose);
    KoiPrinterProfile profile(String id) => KoiPrinterProfile(
      id: id,
      name: id,
      vendor: 'Synthetic',
      protocols: [KoiCommandProtocol.tspl],
      connections: [KoiConnectionType.ble],
    );
    state.setPreviewProfile(profile('profile-A'));
    await tester.pumpWidget(_dialog(state, client));
    await tester.pumpAndSettle();
    await tester.tap(find.text('发送打样'));
    await tester.pump();
    expect(prefs.started.isCompleted, isTrue);
    state
      ..setPreviewProfile(profile('profile-B'))
      ..setRasterizeLabelChinese(true)
      ..updateElements([
        EditorElement(
          id: 'replacement',
          element: const KoiPositionedTextElement(
            x: 20,
            y: 20,
            text: 'REPLACEMENT',
          ),
        ),
      ]);
    prefs.release.complete();
    await tester.pumpAndSettle();
    expect(client.profiles, ['profile-A']);
    expect(client.protocols, [KoiCommandProtocol.tspl]);
    expect(client.rasterizeFlags, [null]);
    expect(jsonEncode(client.manifests.single.toJson()), contains('ORIGINAL'));
  });

  testWidgets('reopening during a pending save never sees an unsent job', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = _HeldPreferences(_scopeKey, {_addressKey: _address});
    SharedPreferencesStorePlatform.instance = prefs;
    final first = FakeClient(null);
    final state = EditorState();
    addTearDown(state.dispose);
    await tester.pumpWidget(_dialog(state, first));
    await tester.pumpAndSettle();
    await tester.tap(find.text('发送打样'));
    await tester.pump();
    expect(prefs.started.isCompleted, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    final next = FakeClient(null);
    await tester.pumpWidget(_dialog(state, next));
    await tester.pump();
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    prefs.release.complete();
    await tester.pumpAndSettle();
    expect(first.ids, isEmpty);
    expect(next.ids, isEmpty);
    expect(find.text('查询原作业'), findsNothing);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNotNull,
    );
  });

  testWidgets(
    'closing before ACK keeps the ID and ignores late replies after a new job',
    (tester) async {
      SharedPreferences.setMockInitialValues({_addressKey: _address});
      final first = FakeClient(null)..reply = Completer<Map<String, dynamic>>();
      final state = EditorState();
      addTearDown(state.dispose);
      await tester.pumpWidget(_dialog(state, first));
      await tester.pumpAndSettle();
      await tester.tap(find.text('发送打样'));
      await tester.pump();
      final original = first.ids.single;
      await tester.pumpWidget(const SizedBox.shrink());
      expect(first.cancellations, 0);
      final second = FakeClient({'status': 'unknown'});
      await tester.pumpWidget(_dialog(state, second));
      await tester.pumpAndSettle();
      await tester.tap(find.text('查询原作业'));
      await tester.pumpAndSettle();
      expect(second.queried, isTrue);
      expect(second.ids, [original]);
      await tester.tap(find.text('已核对出纸，解除限制'));
      await tester.pumpAndSettle();
      const otherAddress = 'ws://192.168.0.10:8001';
      await tester.enterText(find.byType(TextField), otherAddress);
      second.response = {
        'status': 'unknown',
        'receiverId': 'receiver-B',
        'expiresAt': '2026-12-18T00:00:00Z',
      };
      await tester.tap(find.text('发送打样'));
      await tester.pumpAndSettle();
      final replacement = second.ids.last;
      expect(replacement, isNot(original));
      first.reply!.complete({
        'status': 'transferred',
        'bytesSent': 20,
        'receiverId': 'receiver-A',
        'expiresAt': '2026-12-18T00:00:00Z',
      });
      await tester.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(_pendingKey), replacement);
      expect(jsonDecode(prefs.getString(_scopeKey)!), {
        'requestId': replacement,
        'address': otherAddress,
        'receiverId': 'receiver-B',
      });
      await tester.tap(find.text('查询原作业'));
      await tester.pumpAndSettle();
      expect(second.queried, isTrue);
      expect(second.ids, [original, replacement, replacement]);
      expect(second.receivers.last, 'receiver-B');
      expect(first.cancellations, 0);
    },
  );

  testWidgets('a concurrent receiver binding wins over a stale success', (
    tester,
  ) async {
    const id = 'previous';
    SharedPreferences.setMockInitialValues({
      _addressKey: _address,
      _pendingKey: id,
    });
    final state = EditorState();
    addTearDown(state.dispose);
    final client = FakeClient(null)..reply = Completer<Map<String, dynamic>>();
    await tester.pumpWidget(_dialog(state, client));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查询原作业'));
    await tester.pump();
    expect(client.ids, [id]);
    final prefs = await SharedPreferences.getInstance();
    final bound = jsonEncode({
      'requestId': id,
      'address': _address,
      'receiverId': 'receiver-A',
    });
    await prefs.setString(_scopeKey, bound);
    client.reply!.complete({
      'status': 'transferred',
      'bytesSent': 137,
      'receiverId': 'receiver-B',
      'expiresAt': '2026-12-18T00:00:00Z',
    });
    await tester.pumpAndSettle();
    expect(prefs.getString(_pendingKey), id);
    expect(prefs.getString(_scopeKey), bound);
    expect(find.textContaining('接收端身份不符'), findsOneWidget);
    expect(find.text('发送打样'), findsNothing);
    expect(find.text('查询原作业'), findsOneWidget);
  });

  testWidgets('closing a status lookup preserves the known receiver and job', (
    tester,
  ) async {
    const id = 'previous';
    const receiver = 'device-1';
    SharedPreferences.setMockInitialValues({
      _addressKey: 'ws://other:9001',
      _pendingKey: id,
      _scopeKey: jsonEncode({
        'requestId': id,
        'address': _address,
        'receiverId': receiver,
      }),
    });
    final state = EditorState();
    addTearDown(state.dispose);
    final first = FakeClient(null)..reply = Completer<Map<String, dynamic>>();
    await tester.pumpWidget(_dialog(state, first));
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      _address,
    );
    await tester.tap(find.text('查询原作业'));
    await tester.pump();
    expect(first.queried, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    first.reply!.complete({'status': 'transferred', 'bytesSent': 9});
    await tester.pump();
    final second = FakeClient({'status': 'transferred', 'bytesSent': 9});
    await tester.pumpWidget(_dialog(state, second));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查询原作业'));
    await tester.pumpAndSettle();
    expect(second.queried, isTrue);
    expect(second.ids, [id]);
    expect(second.receivers, [receiver]);
    expect(first.cancellations, 0);
    expect(find.text('发送打样'), findsOneWidget);
  });

  for (final key in [_addressKey, _pendingKey, _scopeKey]) {
    testWidgets('cancel while saving $key finishes with zero submissions', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = _HeldPreferences(key, {_addressKey: _address});
      SharedPreferencesStorePlatform.instance = prefs;
      final client = FakeClient({'status': 'transferred', 'bytesSent': 1});
      final state = EditorState();
      addTearDown(state.dispose);
      await tester.pumpWidget(_dialog(state, client));
      await tester.pumpAndSettle();

      await tester.tap(find.text('发送打样'));
      await tester.pump();
      expect(prefs.started.isCompleted, isTrue);
      await tester.tap(find.text('取消作业'));
      await tester.pump();
      expect(client.ids, isEmpty);
      prefs.release.complete();
      await tester.pumpAndSettle();

      expect(client.ids, isEmpty);
      expect(
        (await prefs.getAll()).keys,
        isNot(contains('flutter.$_pendingKey')),
      );
      expect(
        (await prefs.getAll()).keys,
        isNot(contains('flutter.$_scopeKey')),
      );
      expect(find.text('已取消'), findsOneWidget);
      expect(find.text('已核对出纸，解除限制'), findsNothing);
      await tester.tap(find.text('发送打样'));
      await tester.pumpAndSettle();
      expect(client.ids, hasLength(1));
    });
  }

  testWidgets('cancelled lookup before connection retains saved scope', (
    tester,
  ) async {
    const id = 'original-proof';
    final scope = jsonEncode({
      'requestId': id,
      'address': _address,
      'receiverId': 'original-receiver',
    });
    SharedPreferences.setMockInitialValues({});
    final prefs = _HeldPreferences(_addressKey, {
      _addressKey: _address,
      _pendingKey: id,
      _scopeKey: scope,
    });
    SharedPreferencesStorePlatform.instance = prefs;
    final client = FakeClient({'status': 'unknown'});
    final state = EditorState();
    addTearDown(state.dispose);
    await tester.pumpWidget(_dialog(state, client));
    await tester.pumpAndSettle();

    await tester.tap(find.text('查询原作业'));
    await tester.pump();
    expect(prefs.started.isCompleted, isTrue);
    await tester.tap(find.text('停止查单'));
    prefs.release.complete();
    await tester.pumpAndSettle();

    expect(client.ids, isEmpty);
    expect(await prefs.getAll(), containsPair('flutter.$_pendingKey', id));
    expect(await prefs.getAll(), containsPair('flutter.$_scopeKey', scope));
    expect(find.text('已停止查单，原作业状态仍待核对'), findsOneWidget);
    await tester.tap(find.text('查询原作业'));
    await tester.pumpAndSettle();
    expect(client.ids, [id]);
    expect(client.receivers, ['original-receiver']);
  });

  testWidgets('unconfirmed cancellation keeps the original ID after reopen', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({_addressKey: _address});
    final reply = Completer<Map<String, dynamic>>();
    final client = FakeClient(null)..reply = reply;
    final state = EditorState();
    addTearDown(state.dispose);
    await tester.pumpWidget(_dialog(state, client));
    await tester.pumpAndSettle();

    await tester.tap(find.text('发送打样'));
    await tester.pump();
    final id = client.ids.single;
    await tester.tap(find.text('取消作业'));
    expect(client.cancellations, 1);
    reply.complete({
      'status': 'unknown',
      'receiverId': 'original-receiver',
      'expiresAt': '2026-12-10T00:00:00Z',
    });
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());

    final query = FakeClient({'status': 'unknown'});
    await tester.pumpWidget(_dialog(state, query));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查询原作业'));
    await tester.pumpAndSettle();
    expect(query.queried, isTrue);
    expect(query.ids, [id]);
    expect(query.receivers, ['original-receiver']);
  });

  for (final status in [
    'transferred',
    'failed',
    'cancelled',
    'unknown',
    'disconnect',
  ]) {
    testWidgets(
      'EDT-08 dialog reports $status and retains unresolved request IDs',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'koi_last_remote_ip': 'ws://127.0.0.1:8080',
        });
        final client = FakeClient(
          status == 'disconnect'
              ? null
              : {
                  'status': status,
                  if (status != 'unknown') 'bytesSent': 10,
                  if (status != 'unknown') 'mayHavePrinted': true,
                  'error': 'test failure',
                },
        );
        final state = EditorState(
          initialElements: [
            EditorElement(
              id: 'text',
              element: const KoiTextElement(text: 'A'),
            ),
          ],
        );
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: state,
            child: MaterialApp(
              home: Scaffold(body: RemotePrintDialog(client: client)),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('发送打样'));
        await tester.pumpAndSettle();
        final prefs = await SharedPreferences.getInstance();
        const pending = 'koi_v2_pending_remote_job';
        final id = client.ids.single;
        expect(id, isNotNull);
        if (status == 'transferred') {
          expect(find.textContaining('已传输至打印机'), findsOneWidget);
          expect(prefs.getString(pending), isNull);
          expect(find.text('发送打样'), findsOneWidget);
        }
        if (status == 'failed') {
          expect(find.textContaining('失败:'), findsOneWidget);
          expect(find.textContaining('可能已部分打印'), findsOneWidget);
        }
        if (status == 'cancelled') {
          expect(find.textContaining('可能已部分打印'), findsOneWidget);
        }
        if (status == 'unknown') {
          expect(find.textContaining('无法确认'), findsOneWidget);
        }
        if (status == 'disconnect') {
          expect(find.textContaining('结果未确认'), findsOneWidget);
        }
        if (status != 'transferred') {
          expect(prefs.getString(pending), id);
          expect(find.text('发送打样'), findsNothing);
          expect(
            tester.widget<SelectableText>(find.byType(SelectableText)).data,
            contains(id),
          );
          await tester.tap(find.text('查询原作业'));
          await tester.pumpAndSettle();
          expect(client.queried, isTrue);
          expect(client.ids, [id, id]);
          expect(prefs.getString(pending), id);
          expect(find.text('发送打样'), findsNothing);
          await tester.tap(find.text('已核对出纸，解除限制'));
          await tester.pumpAndSettle();
          expect(find.text('发送打样'), findsOneWidget);
          expect(prefs.getString(pending), isNull);
          expect(client.ids, hasLength(2));
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        state.dispose();
      },
    );
  }

  testWidgets('Reopened dialog queries saved ID until a conclusive reply', (
    tester,
  ) async {
    const key = 'koi_v2_pending_remote_job';
    SharedPreferences.setMockInitialValues({
      'koi_last_remote_ip': 'ws://127.0.0.1:8080',
      key: 'pending-proof',
    });
    final client = FakeClient({
      'status': 'failed',
      'mayHavePrinted': false,
      'bytesSent': 0,
    });
    final state = EditorState();
    addTearDown(state.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: MaterialApp(
          home: Scaffold(body: RemotePrintDialog(client: client)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('发送打样'), findsNothing);
    await tester.tap(find.text('查询原作业'));
    await tester.pumpAndSettle();
    expect(client.queried, isTrue);
    expect(client.ids, ['pending-proof']);
    expect((await SharedPreferences.getInstance()).getString(key), isNull);
    expect(find.text('发送打样'), findsOneWidget);
  });

  testWidgets('remote proofing uses the editor label protocol', (tester) async {
    SharedPreferences.setMockInitialValues({
      'koi_last_remote_ip': 'ws://127.0.0.1:8080',
    });
    final state =
        EditorState(
            initialElements: [
              EditorElement(
                id: 'setup',
                element: const KoiLabelSetupElement(widthMm: 74, heightMm: 45),
              ),
            ],
          )
          ..setTargetProtocol(KoiCommandProtocol.zpl)
          ..setPreviewProfile(
            const KoiPrinterProfile(
              id: 'selected-zpl',
              name: 'Selected ZPL',
              vendor: 'Example',
              protocols: [KoiCommandProtocol.zpl],
              connections: [KoiConnectionType.network],
            ),
          );
    addTearDown(state.dispose);
    final client = FakeClient({'status': 'transferred', 'bytesSent': 10});
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: MaterialApp(
          home: Scaffold(body: RemotePrintDialog(client: client)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('发送打样'));
    await tester.pumpAndSettle();
    expect(client.protocols, [KoiCommandProtocol.zpl]);
    expect(client.profiles, ['selected-zpl']);
    expect(find.textContaining('已传输至打印机'), findsOneWidget);
  });

  testWidgets('empty lookup cannot bind a pending job to the wrong receiver', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'koi_last_remote_ip': 'ws://127.0.0.1:8080',
      'koi_v2_pending_remote_job': 'lost-ack',
    });
    final client = FakeClient({'status': 'unknown', 'receiverId': 'wrong'});
    final state = EditorState();
    addTearDown(state.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: state,
        child: MaterialApp(
          home: Scaffold(body: RemotePrintDialog(client: client)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'ws://127.0.0.1:9000');
    await tester.tap(find.text('查询原作业'));
    await tester.pumpAndSettle();
    const key = 'koi_v2_pending_remote_scope';
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(key), isNull);
    client.response = {
      'status': 'unknown',
      'receiverId': 'original-receiver',
      'expiresAt': '2026-01-08T00:00:00Z',
    };
    await tester.enterText(find.byType(TextField), 'ws://127.0.0.1:9001');
    await tester.tap(find.text('查询原作业'));
    await tester.pumpAndSettle();
    expect(prefs.getString(key), contains('original-receiver'));
    await tester.tap(find.text('查询原作业'));
    await tester.pumpAndSettle();
    expect(client.receivers, [null, null, 'original-receiver']);
    expect(client.ids, everyElement('lost-ack'));
  });
}
