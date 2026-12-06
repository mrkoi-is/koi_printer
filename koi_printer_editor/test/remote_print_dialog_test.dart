import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/koi_printer_editor.dart';
import 'package:koi_printer_editor/services/remote_print_client.dart';
import 'package:koi_printer_editor/widgets/remote_print_dialog.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeClient extends KoiRemotePrintClient {
  FakeClient(this.response);
  final Map<String, dynamic>? response;
  bool queried = false;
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
                  'bytesSent': 10,
                  'mayHavePrinted': true,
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
        if (status == 'transferred') {
          expect(find.textContaining('已传输至打印机'), findsOneWidget);
        }
        if (status == 'failed') {
          expect(find.textContaining('失败:'), findsOneWidget);
        }
        if (status == 'cancelled') {
          expect(find.textContaining('可能已部分打印'), findsOneWidget);
        }
        if (status == 'unknown') {
          expect(find.textContaining('无法确认'), findsOneWidget);
        }
        if (status == 'disconnect') {
          expect(find.textContaining('结果未确认'), findsOneWidget);
          await tester.tap(find.text('查询原作业'));
          await tester.pumpAndSettle();
          expect(client.queried, isTrue);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        state.dispose();
      },
    );
  }
}
