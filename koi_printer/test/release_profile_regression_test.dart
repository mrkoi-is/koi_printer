import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'mock_printer_adapter.dart';

void main() {
  test('replacing ready adapter resolves the new device profile', () async {
    SharedPreferences.setMockInitialValues({});
    final storage = KoiPrinterStorage(await SharedPreferences.getInstance());
    final db = KoiPrinterProfileDb()
      ..loadFromJsonString(
        '[{"id":"a","name":"A","protocols":["escPos"],"paperWidthMm":58,'
        '"dotsPerLine":384,"bestQrStrategy":"zk","qrEncoding":"gbk"}]',
      );
    final a = MockPrinterAdapter(connectionType: KoiConnectionType.network);
    final m = KoiPrinterManager(
      storage: storage,
      profileDb: db,
      ticketAdapter: a,
    );
    await m.connectTicketPrinter(
      const KoiNetworkConnectionConfig(deviceName: 'A', host: 'a.local'),
    );
    final b = MockPrinterAdapter(connectionType: KoiConnectionType.network);
    await b.connect(
      const KoiNetworkConnectionConfig(
        deviceName: 'Unknown B',
        host: 'b.local',
      ),
    );
    m.setTicketAdapter(b);
    final result = await m.submit(
      KoiPrintRequest(
        documents: [
          const KoiTicketDocument(
            paperSize: KoiPaperSize.mm80,
            elements: [KoiTextElement(text: 'B')],
          ),
        ],
      ),
    );
    expect(m.ticketProfile, isNull);
    expect(result.status, 'transferred');
    expect(b.sentChunks, isNotEmpty);
    await m.close();
    await a.dispose();
  });
}
