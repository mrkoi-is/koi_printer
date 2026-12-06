import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer/src/service/koi_remote_server_stub.dart' as web;

void main() {
  test('web receiver facade explicitly rejects listening', () async {
    final controller = KoiRemotePrintController(
      submit: (_) async => const KoiPrintFailure(error: 'no printer'),
      cancel: (_) async {},
    );
    final server = web.KoiRemotePrintServer(controller);
    expect(server.controller, same(controller));
    await expectLater(server.start(), throwsUnsupportedError);
    await server.close();
  });
}
