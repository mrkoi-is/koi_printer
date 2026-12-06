import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

import 'mock_printer_adapter.dart';

class StatusAdapter extends MockPrinterAdapter {
  StatusAdapter(this.responses) : super(initialState: KoiConnectionState.ready);
  final List<List<int>> responses;
  final requests = <List<int>>[];
  @override
  Future<List<int>> sendAndReceive(
    List<int> bytes, {
    Duration timeout = const Duration(seconds: 2),
  }) async {
    requests.add(List.of(bytes));
    return responses.removeAt(0);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'CON-04 status aggregates confirmed faults without guessing overheat',
    () async {
      final adapter = StatusAdapter([
        [0x76],
        [0x7a],
      ]);
      addTearDown(adapter.dispose);
      final status = await koiQueryHardwareStatus(
        adapter,
        KoiCommandProtocol.escPos,
      );
      expect(status.state, KoiPrinterHardwareState.error);
      expect(
        status.faults,
        containsAll([
          'coverOpen',
          'outOfPaper',
          'deviceError',
          'cutterError',
          'unrecoverableError',
          'autoRecoverableError',
        ]),
      );
      expect(status.faults, isNot(contains('overheated')));
      expect(adapter.requests, [
        [16, 4, 2],
        [16, 4, 3],
      ]);
    },
  );
  test('CON-04 malformed response is unknown; unsupported protocol '
      'emits no request', () async {
    final adapter = StatusAdapter([
      [0],
    ]);
    addTearDown(adapter.dispose);
    expect(
      (await koiQueryHardwareStatus(adapter, KoiCommandProtocol.escPos)).state,
      KoiPrinterHardwareState.unknown,
    );
    expect(
      (await koiQueryHardwareStatus(adapter, KoiCommandProtocol.cpcl)).state,
      KoiPrinterHardwareState.unsupported,
    );
    expect(adapter.requests, hasLength(1));
  });
  test(
    'SDK-07 bundled printer profiles load through the actual asset bundle',
    () async {
      final db = KoiPrinterProfileDb();
      await db.loadFromAsset();
      expect(db.profiles, isNotEmpty);
    },
  );
}
