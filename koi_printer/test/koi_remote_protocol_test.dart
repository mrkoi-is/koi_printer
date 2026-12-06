import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

void main() {
  const manifest = KoiTemplateManifest(
    id: 'x',
    name: 'X',
    document: KoiTicketDocument(elements: [KoiTextElement(text: 'A')]),
  );
  Map<String, dynamic> request(String id) => {
    'protocolVersion': 1,
    'requestId': id,
    'type': 'print',
    'manifest': manifest.toJson(),
  };
  test(
    'status after reconnect follows the original job without reprinting',
    () async {
      final completed = Completer<KoiPrintResult>();
      var calls = 0;
      final controller = KoiRemotePrintController(
        submit: (_) {
          calls++;
          return completed.future;
        },
        cancel: (_) async {},
      );
      final pending = controller.handle(request('reconnect'), (_) {});
      final receipts = <Map<String, dynamic>>[];
      await controller.handle({
        'protocolVersion': 1,
        'type': 'status',
        'requestId': 'reconnect',
      }, receipts.add);
      expect(receipts.single['status'], 'accepted');
      completed.complete(const KoiPrintSuccess(bytesSent: 17));
      await pending;
      expect(receipts.map((r) => r['status']), ['accepted', 'transferred']);
      expect(calls, 1);
    },
  );
  test(
    'deduplication ignores object key order and returns diagnostics',
    () async {
      var calls = 0;
      final controller = KoiRemotePrintController(
        submit: (job) async {
          calls++;
          expect(job.options.executionTimeout, const Duration(seconds: 4));
          expect(job.options.paperSize, KoiPaperSize.mm58);
          expect(job.options.cutBehavior, KoiCutBehavior.noCut);
          expect(job.options.qrStrategy, KoiQrRenderStrategy.img);
          return const KoiPrintFailure(
            error: 'Unsupported',
            diagnostics: [
              KoiDiagnostic(
                'unsupported',
                'No cutter',
                path: 'elements[2]',
                property: 'cut',
              ),
            ],
          );
        },
        cancel: (_) async {},
      );
      final options = <String, dynamic>{
        'executionTimeoutMs': 4000,
        'paperSize': {'widthMm': 58, 'widthDots': 384, 'dpi': 203},
        'cutBehavior': 'noCut',
        'qrStrategy': 'img',
      };
      final original = {...request('canonical'), 'options': options};
      final receipts = <Map<String, dynamic>>[];
      await controller.handle(original, receipts.add);
      await controller.handle({
        ...original,
        'options': Map<String, dynamic>.fromEntries(
          options.entries.toList().reversed,
        ),
        'manifest': Map<String, dynamic>.fromEntries(
          manifest.toJson().entries.toList().reversed,
        ),
      }, receipts.add);
      expect(calls, 1);
      final diagnostic = (receipts.last['diagnostics'] as List).single as Map;
      expect(diagnostic['code'], 'unsupported');
      expect(diagnostic['severity'], 'error');
      expect(diagnostic['path'], 'elements[2]');
      expect(diagnostic['property'], 'cut');
    },
  );
  test(
    'EDT-08 accepted precedes transferred; duplicate requests never reprint',
    () async {
      var calls = 0;
      final completion = Completer<KoiPrintResult>();
      final controller = KoiRemotePrintController(
        submit: (r) {
          calls++;
          return completion.future;
        },
        cancel: (_) async {},
      );
      final replies = <Map<String, dynamic>>[];
      final pending = controller.handle(request('job'), replies.add);
      expect(replies.single['status'], 'accepted');
      await controller.handle(request('job'), replies.add);
      expect(calls, 1);
      completion.complete(const KoiPrintSuccess(bytesSent: 123));
      await pending;
      expect(replies.last['status'], 'transferred');
      expect(replies.last['bytesSent'], 123);
      final queried = <Map<String, dynamic>>[];
      await controller.handle({
        'protocolVersion': 1,
        'requestId': 'job',
        'type': 'status',
      }, queried.add);
      expect(queried.single['status'], 'transferred');
      await controller.handle({
        ...request('job'),
        'options': {'copies': 2},
      }, queried.add);
      expect(queried.last['error'], 'requestId conflict');
      expect(calls, 1);
    },
  );
  test('EDT-08 malformed, unknown, failed and cancelled jobs have '
      'explicit replies', () async {
    final results = <Map<String, dynamic>>[];
    final done = Completer<KoiPrintResult>();
    final controller = KoiRemotePrintController(
      submit: (_) => done.future,
      cancel: (_) async {
        done.complete(
          const KoiPrintFailure(
            error: 'cancel',
            cancelled: true,
            mayHavePrinted: true,
          ),
        );
      },
    );
    await controller.handle({}, results.add);
    await controller.handle({
      'protocolVersion': 2,
      'requestId': 'bad',
    }, results.add);
    await controller.handle({
      'protocolVersion': 1,
      'requestId': 'unknown',
      'type': 'status',
    }, results.add);
    expect(results.last['status'], 'unknown');
    final pending = controller.handle(request('cancel'), results.add);
    await controller.handle({
      'protocolVersion': 1,
      'requestId': 'cancel',
      'type': 'cancel',
    }, results.add);
    await pending;
    expect(
      results.any(
        (r) => r['status'] == 'cancelled' && r['mayHavePrinted'] == true,
      ),
      isTrue,
    );
    await controller.handle({
      'protocolVersion': 1,
      'requestId': 'broken',
      'type': 'print',
      'manifest': <String, dynamic>{},
    }, results.add);
    expect(results.last['status'], 'failed');
  });
  test(
    'EDT-08 real loopback WebSocket receiver returns job acknowledgements',
    () async {
      final server = KoiRemotePrintServer(
        KoiRemotePrintController(
          submit: (_) async => const KoiPrintFailure(error: 'no printer'),
          cancel: (_) async {},
        ),
      );
      final addresses = await server.start();
      addTearDown(server.close);
      final port = Uri.parse(addresses.first).port;
      final socket = await WebSocket.connect('ws://127.0.0.1:$port');
      addTearDown(socket.close);
      final messages = <Map<String, dynamic>>[];
      final terminal = Completer<void>();
      socket
        ..listen((raw) {
          final value = jsonDecode(raw as String) as Map<String, dynamic>;
          messages.add(value);
          if (value['status'] == 'failed') terminal.complete();
        })
        ..add(jsonEncode(request('loopback')));
      await terminal.future.timeout(const Duration(seconds: 2));
      expect(messages.map((m) => m['status']), ['accepted', 'failed']);
    },
  );
}
