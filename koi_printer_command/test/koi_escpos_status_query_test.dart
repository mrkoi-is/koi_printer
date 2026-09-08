import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

void main() {
  group('KoiEscPosStatusQuery', () {
    test('builds all DLE EOT query commands', () {
      expect(
        KoiEscPosStatusQuery.queryPrinterStatus(),
        orderedEquals([0x10, 0x04, 0x01]),
      );
      expect(
        KoiEscPosStatusQuery.queryOfflineCause(),
        orderedEquals([0x10, 0x04, 0x02]),
      );
      expect(
        KoiEscPosStatusQuery.queryErrorStatus(),
        orderedEquals([0x10, 0x04, 0x03]),
      );
      expect(
        KoiEscPosStatusQuery.queryPaperStatus(),
        orderedEquals([0x10, 0x04, 0x04]),
      );
    });

    test('parses offline causes and formats a useful description', () {
      final status = KoiEscPosStatusQuery.parseOfflineCause(0x6C);

      expect(status.coverOpen, isTrue);
      expect(status.feedButtonPressed, isTrue);
      expect(status.paperEnd, isTrue);
      expect(status.errorOccurred, isTrue);
      expect(status.toString(), contains('coverOpen=true'));
      expect(status.toString(), contains('paperEnd=true'));
    });

    test('parses error causes and formats a useful description', () {
      final status = KoiEscPosStatusQuery.parseErrorStatus(0x68);

      expect(status.cutterError, isTrue);
      expect(status.unrecoverableError, isTrue);
      expect(status.autoRecoverableError, isTrue);
      expect(status.toString(), contains('cutter=true'));
      expect(status.toString(), contains('unrecoverable=true'));
    });

    test('parses paper sensors and handles a clear status', () {
      final nearEndAndOut = KoiEscPosStatusQuery.parsePaperStatus(0x6C);
      final clear = KoiEscPosStatusQuery.parsePaperStatus(0);

      expect(nearEndAndOut.paperNearEnd, isTrue);
      expect(nearEndAndOut.paperOut, isTrue);
      expect(nearEndAndOut.toString(), contains('nearEnd=true'));
      expect(clear.paperNearEnd, isFalse);
      expect(clear.paperOut, isFalse);
    });
  });
}
