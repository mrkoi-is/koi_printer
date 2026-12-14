import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

// TSC TSPL/TSPL2 Programming Manual 3.0, printed pp. 129–131. The example
// E@@b explicitly combines two faults using OR. These are decoder probes,
// including combinations that might not arise on a particular device.
const Map<int, KoiTsplPrinterActivity> _activities = {
  0x40: KoiTsplPrinterActivity.normal,
  0x60: KoiTsplPrinterActivity.paused,
  0x42: KoiTsplPrinterActivity.backfeeding,
  0x43: KoiTsplPrinterActivity.cutting,
  0x45: KoiTsplPrinterActivity.error,
  0x46: KoiTsplPrinterActivity.formFeeding,
  0x4b: KoiTsplPrinterActivity.waitingForPrintKey,
  0x4c: KoiTsplPrinterActivity.waitingForLabelRemoval,
  0x50: KoiTsplPrinterActivity.printing,
  0x57: KoiTsplPrinterActivity.imaging,
};

void main() {
  test('ESC ! S decodes all combinations of the 14 named flags', () {
    var checked = 0;
    for (final entry in _activities.entries) {
      for (var mask = 0; mask < 16384; mask++) {
        bool bit(int index) => mask & (1 << index) != 0;
        final frame = [
          2,
          entry.key,
          64 +
              (bit(0) ? 1 : 0) +
              (bit(1) ? 2 : 0) +
              (bit(2) ? 8 : 0) +
              (bit(3) ? 32 : 0),
          64 + (mask >> 4 & 31),
          64 + (mask >> 9 & 15) + (bit(13) ? 32 : 0),
          3,
          13,
          10,
        ];
        final status = KoiTsplExtendedStatus.tryDecode(frame);
        if (status == null ||
            status.activity != entry.value ||
            status.paperLow != bit(0) ||
            status.ribbonLow != bit(1) ||
            status.receiveBufferFull != bit(2) ||
            status.unhealthyDots != bit(3) ||
            status.printheadOverheated != bit(4) ||
            status.motorOverheated != bit(5) ||
            status.printheadError != bit(6) ||
            status.cutterJammed != bit(7) ||
            status.insufficientMemory != bit(8) ||
            status.paperEmpty != bit(9) ||
            status.paperJammed != bit(10) ||
            status.ribbonEmpty != bit(11) ||
            status.ribbonJammed != bit(12) ||
            status.printheadOpen != bit(13)) {
          fail('Message or flags differ for $frame');
        }
        checked++;
      }
    }
    expect(checked, 163840);
  });

  test('ESC ! S validates each message byte and each frame delimiter', () {
    const frame = [2, 0x45, 0x40, 0x40, 0x62, 3, 13, 10];
    for (var byte = 0; byte < 256; byte++) {
      for (final i in [0, 1, 5, 6, 7]) {
        final probe = [...frame]..[i] = byte;
        final report = KoiTsplExtendedStatus.tryDecode(probe);
        final expected = i == 1
            ? _activities[byte]
            : byte == frame[i]
            ? KoiTsplPrinterActivity.error
            : null;
        expect(report?.activity, expected, reason: '$probe');
      }
    }
    for (var i = 0; i < frame.length; i++) {
      expect(KoiTsplExtendedStatus.tryDecode(frame.take(i).toList()), isNull);
    }
    expect(KoiTsplExtendedStatus.tryDecode([...frame, ...frame]), isNull);
  });

  // pp. 313–315. The example and printed range use five decimal digits
  // despite the six hash characters in the generic diagram.
  test('SET RESPONSE preserves the status, label count and optional ID', () {
    for (final status in const [
      '00',
      '01',
      '02',
      '03',
      '04',
      '05',
      '08',
      '09',
      '0A',
      '0B',
      '0C',
      '0D',
      '10',
      '20',
      '80',
    ]) {
      for (final count in ['00001', '99999']) {
        for (final job in [null, 'Job07']) {
          final field = job == null ? '' : ',$job';
          final wire = ascii.encode('{$status,$count$field}');
          final result = KoiTsplJobStatus.tryDecode(wire)!;
          expect(result.status, int.parse(status, radix: 16));
          expect(result.printedLabels, int.parse(count));
          expect(result.jobId, job);
        }
      }
    }
    final six = ascii.encode(
      '{00,00001,ID1}{00,00002,ID1}{00,00003,ID1}'
      '{00,00004,ID1}{00,00005,ID1}{00,00006,ID1}',
    );
    final on = KoiTsplJobStatus.tryDecodeSequence(six)!;
    expect(on.map((e) => e.printedLabels), [1, 2, 3, 4, 5, 6]);
    expect(on.map((e) => e.jobId), everyElement('ID1'));
    final batch = KoiTsplJobStatus.tryDecodeSequence(
      ascii.encode('{00,00006,CCCC}'),
    )!;
    expect(batch.single.printedLabels, 6);
    expect(batch.single.jobId, 'CCCC');
    for (final bad in [
      '{00,00000}',
      '{00,100000}',
      '{00,0001}',
      '{00,00001',
      '\x00',
    ]) {
      expect(
        KoiTsplJobStatus.tryDecodeSequence([...six, ...ascii.encode(bad)]),
        isNull,
      );
    }
  });

  test('NFC FEATURE and NFC STATUS classify the vocabulary on pp. 398–399', () {
    const features = {
      'not available': KoiTsplNfcFeature.unsupported,
      'not present': KoiTsplNfcFeature.notInstalled,
      'present': KoiTsplNfcFeature.installed,
    };
    const statuses = {
      'Idle': KoiTsplNfcStatus.idle,
      'in progress': KoiTsplNfcStatus.inProgress,
      'timed out': KoiTsplNfcStatus.timedOut,
      'successful': KoiTsplNfcStatus.successful,
    };
    for (final text in [...features.keys, ...statuses.keys]) {
      for (final end in ['', '\r\n']) {
        final data = ascii.encode(text + end);
        expect(KoiTsplNfcFeature.tryDecode(data), features[text]);
        expect(KoiTsplNfcStatus.tryDecode(data), statuses[text]);
      }
      for (var i = 0; i < text.length; i++) {
        final data = ascii.encode(text.substring(0, i));
        expect(KoiTsplNfcFeature.tryDecode(data), isNull);
        expect(KoiTsplNfcStatus.tryDecode(data), isNull);
      }
    }
  });
}
