import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

import '../../../../koi_printer/test/mock_printer_adapter.dart';

class Probe extends MockPrinterAdapter {
  Probe() : super(initialState: KoiConnectionState.ready);
  int generation = 0, calls = 0;
  @override
  int get sessionId => generation;
  late Future<List<int>> Function(List<int>) reply;
  @override
  Future<KoiDeviceReply> sendAndReceive(
    List<int> bytes, {
    bool strict = false,
    Duration timeout = const Duration(seconds: 2),
  }) {
    calls++;
    return reply(bytes).then(KoiDeviceReply.new);
  }
}

List<int> zpl(int errorBit, int warningBit) {
  String status(int bit) {
    final words = ['00000000', '00000000'];
    if (bit >= 0)
      words[bit < 32 ? 1 : 0] = (1 << (bit % 32))
          .toRadixString(16)
          .padLeft(8, '0');
    return '${bit < 0 ? 0 : 1} ${words.join(" ")}';
  }

  return ascii.encode(
    '\x02PRINTER STATUS\r\nERRORS: ${status(errorBit)}\r\nWARNINGS: ${status(warningBit)}\x03',
  );
}

void check(
  KoiHardwareStatus reply,
  Set<String> faults,
  Set<String> warnings, {
  bool busy = false,
}) {
  final state = faults.isNotEmpty
      ? KoiPrinterHardwareState.error
      : busy
      ? KoiPrinterHardwareState.busy
      : KoiPrinterHardwareState.ready;
  if (state != reply.state ||
      reply.faults.length != faults.length ||
      !reply.faults.containsAll(faults) ||
      reply.warnings.length != warnings.length ||
      !reply.warnings.containsAll(warnings)) {
    fail(
      '${reply.raw} expected $state $faults $warnings, saw ${reply.state} ${reply.faults} ${reply.warnings}',
    );
  }
}

void main() {
  late Probe probe;
  setUp(() => probe = Probe());
  tearDown(() => probe.dispose());
  test(
    'CPCL ESC h all bytes, reset remains until explicit acknowledgement',
    () async {
      for (final b in [...List.generate(256, (i) => i), 16, 16, 0]) {
        probe.reply = (q) async {
          expect(q, [27, 104]);
          return [b];
        };
        final s = await koiQueryHardwareStatus(probe, KoiCommandProtocol.cpcl);
        check(
          s,
          {if (b & 2 != 0) 'outOfPaper', if (b & 4 != 0) 'coverOpen'},
          {if (b & 8 != 0) 'batteryLow', if (b & 16 != 0) 'resetPending'},
          busy: b.isOdd,
        );
        expect(s.raw, [b]);
      }
      expect(probe.calls, 259);
    },
  );
  test(
    'ESC/POS fixed bits, all first bytes and all detail bytes on error',
    () async {
      for (var b = 0; b < 256; b++) {
        final valid = b & 147 == 18;
        final details = valid && b & 64 != 0;
        for (var d = 0; d < (details ? 256 : 1); d++) {
          final queries = <List<int>>[];
          probe.reply = (q) async {
            queries.add(q);
            return [queries.length == 1 ? b : d];
          };
          final s = await koiQueryHardwareStatus(
            probe,
            KoiCommandProtocol.escPos,
          );
          expect(queries, [
            [16, 4, 2],
            if (details) [16, 4, 3],
          ]);
          expect(s.raw, [b, if (details) d]);
          if (!valid) {
            expect(s.state, KoiPrinterHardwareState.unknown);
            continue;
          }
          check(s, {
            if (b & 4 != 0) 'coverOpen',
            if (b & 8 != 0) 'feedButtonPressed',
            if (b & 32 != 0) 'outOfPaper',
            if (details) 'deviceError',
            if (details && d & 147 == 18) ...{
              if (d & 4 != 0) 'recoverableError',
              if (d & 8 != 0) 'cutterError',
              if (d & 32 != 0) 'unrecoverableError',
              if (d & 64 != 0) 'autoRecoverableError',
            },
          }, {});
        }
      }
    },
  );
  test('ZPL HQES error and warning bits independently and together', () async {
    const errors = [
      'outOfPaper',
      'ribbonOut',
      'coverOpen',
      'cutterError',
      'printheadOverTemperature',
      'motorOverTemperature',
      'badPrintheadElement',
      'printheadDetectionError',
      'invalidFirmwareConfig',
      'printheadThermistorOpen',
      null,
      null,
      'paperJamDuringRetract',
      'presenterNotRunning',
      'paperFeedError',
      'clearPaperPathFailed',
      'paused',
      'retractTimedOut',
      'blackMarkCalibrationError',
      'blackMarkNotFound',
    ];
    const warnings = [
      'calibrateMedia',
      'cleanPrinthead',
      'replacePrinthead',
      'paperLow',
      'paperBeforeHead',
      'blackMarkDetected',
      'paperAfterHead',
      'presenterLoopReady',
      'presenterSensor',
      'retractReady',
      'paperRetracting',
      'paperAtBin',
    ];
    for (var e = -1; e < 64; e++) {
      for (var w = -1; w < 64; w++) {
        probe.reply = (q) async {
          expect(q, ascii.encode('~HQES'));
          return zpl(e, w);
        };
        check(
          await koiQueryHardwareStatus(probe, KoiCommandProtocol.zpl),
          {
            if (e >= 0) 'deviceError',
            if (e >= 0 && e < errors.length && errors[e] != null) errors[e]!,
          },
          {
            if (w >= 0)
              if (w < warnings.length) warnings[w] else 'deviceWarning',
          },
        );
      }
    }
  });
  test('TSPL every activity and every six-bit flag combination', () async {
    final frame = [2, 64, 64, 64, 64, 3, 13, 10];
    probe.reply = (q) async {
      if (q.length != 3 || q.first != 27 || q[1] != 33 || q.last != 83)
        fail('unexpected request $q');
      return frame;
    };
    for (final a in '@`BCEFKLPW'.codeUnits) {
      frame[1] = a;
      for (var w = 0; w < 64; w++) {
        frame[2] = 64 + w;
        final warnings = {
          if (w & 1 != 0) 'paperLow',
          if (w & 2 != 0) 'ribbonLow',
          if (w & 8 != 0) 'receiveBufferFull',
          if (w & 32 != 0) 'badPrintheadElement',
          if (w & 20 != 0) 'deviceWarning',
        };
        for (var m = 0; m < 64; m++) {
          frame[3] = 64 + m;
          for (var t = 0; t < 64; t++) {
            frame[4] = 64 + t;
            check(
              await koiQueryHardwareStatus(probe, KoiCommandProtocol.tspl),
              {
                if (a == 69 || m + t > 0) 'deviceError',
                if (m & 1 != 0) 'printheadOverTemperature',
                if (m & 2 != 0) 'motorOverTemperature',
                if (m & 4 != 0) 'printheadError',
                if (m & 8 != 0) 'cutterError',
                if (m & 16 != 0) 'insufficientMemory',
                if (t & 1 != 0) 'outOfPaper',
                if (t & 2 != 0) 'paperJam',
                if (t & 4 != 0) 'ribbonOut',
                if (t & 8 != 0) 'ribbonJam',
                if (t & 32 != 0) 'coverOpen',
              },
              warnings,
              busy: a != 64 || w & 8 != 0,
            );
          }
        }
      }
    }
    expect(probe.calls, 2621440);
  }, timeout: const Timeout(Duration(minutes: 5)));
  for (final p in KoiCommandProtocol.values) {
    for (final delayed in [1, if (p == KoiCommandProtocol.escPos) 2]) {
      test(
        '$p late response at exchange $delayed discarded after reconnect',
        () async {
          final gate = Completer<List<int>>();
          final pending = Completer<void>();
          probe.reply = (q) async {
            if (probe.calls < delayed) return [82];
            pending.complete();
            return gate.future;
          };
          final result = koiQueryHardwareStatus(probe, p);
          await pending.future;
          probe.generation++;
          final ready = switch (p) {
            KoiCommandProtocol.escPos => [18],
            KoiCommandProtocol.cpcl => [0],
            KoiCommandProtocol.zpl => zpl(-1, -1),
            KoiCommandProtocol.tspl => [2, 64, 64, 64, 64, 3, 13, 10],
          };
          gate.complete(p == KoiCommandProtocol.escPos ? [82] : ready);
          final old = await result;
          expect(old.state, KoiPrinterHardwareState.unknown);
          expect(old.raw, isEmpty);
          expect(probe.calls, delayed);
          probe.reply = (q) async => ready;
          check(await koiQueryHardwareStatus(probe, p), {}, {});
        },
      );
    }
  }
}
