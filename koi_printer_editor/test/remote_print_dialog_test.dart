import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/koi_printer_editor.dart';
import 'package:koi_printer_editor/services/remote_print_client.dart';
import 'package:koi_printer_editor/widgets/remote_print_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeClient extends KoiRemotePrintClient {
  FakeClient(this.response);
  final Map<String, dynamic>? response;
  bool queried = false;
  final ids = <String?>[];
  final protocols = <KoiCommandProtocol?>[];
  @override
  String? get requestId => 'proof-test';
  @override
  Future<Map<String, dynamic>> send(
    Uri address,
    KoiTemplateManifest manifest, {
    void Function(String)? onStatus,
    KoiCommandProtocol? protocol,
    Duration executionTimeout = const Duration(seconds: 130),
    String? requestId,
    bool queryOnly = false,
  }) async {
    queried = queryOnly;
    ids.add(requestId);
    protocols.add(protocol);
    onStatus?.call('accepted');
    if (response == null && !queryOnly) throw StateError('Connection lost');
    return response ?? {'status': 'unknown'};
  }
}

void main() {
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
        const pending = 'koi_pending_remote_job';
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
    const key = 'koi_pending_remote_job';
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
    final state = EditorState(
      initialElements: [
        EditorElement(
          id: 'setup',
          element: const KoiLabelSetupElement(widthMm: 74, heightMm: 45),
        ),
      ],
    )..setTargetProtocol(KoiCommandProtocol.zpl);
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
    expect(find.textContaining('已传输至打印机'), findsOneWidget);
  });
}
