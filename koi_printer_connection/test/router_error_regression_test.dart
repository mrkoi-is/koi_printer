import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer_connection/src/transport/koi_io.dart';

void main() {
  const request = [0x1d, 0x28, 0x43, 3, 0, 0, 53, 0];

  test(
    'ESC/POS retries a malformed block with NAK and ACKs the replacement',
    () async {
      final input = StreamController<List<int>>();
      final router = KoiByteStreamRouter()..attach(input.stream);
      addTearDown(() async {
        await router.dispose();
        await input.close();
      });
      final writes = <List<int>>[];
      const retransmission = [0x37, 0x71, 0x40, 65, 66, 0];
      final result = await router.request(request, (bytes) async {
        writes.add(bytes);
        switch (bytes) {
          case [0x1d, ...]:
            input.add([0x37, 0x71, 0x40, 65, 0]);
          case [0x15]:
            input.add(retransmission);
        }
      }, timeout: const Duration(seconds: 1));
      expect(writes, [
        request,
        [0x15],
        [0x06],
      ]);
      expect(result, retransmission);
    },
  );

  test(
    'ESC/POS cancels repeated malformed blocks and retires the session',
    () async {
      final input = StreamController<List<int>>();
      final router = KoiByteStreamRouter()..attach(input.stream);
      addTearDown(() async {
        await router.dispose();
        await input.close();
      });
      final writes = <List<int>>[];
      try {
        await router.request(request, (bytes) async {
          writes.add(bytes);
          if (bytes.first != 0x18) input.add([0x37, 0x72, 0x40, 0]);
        }, timeout: const Duration(seconds: 1));
        fail('Expected invalid blocks to cancel');
      } on FormatException {
        expect(writes, [
          request,
          [0x15],
          [0x18],
        ]);
      }
      await expectLater(
        router.send([
          [0x0a],
        ], (_) async => fail('Invalidated router wrote')),
        throwsA(isA<Exception>()),
      );
    },
  );

  test(
    'ESC/POS does not ACK or return a partial block after the deadline',
    () async {
      final input = StreamController<List<int>>();
      final router = KoiByteStreamRouter()..attach(input.stream);
      addTearDown(() async {
        await router.dispose();
        await input.close();
      });
      final writes = <List<int>>[];
      await expectLater(
        router.request(request, (bytes) async {
          writes.add(bytes);
          input.add([0x37, 0x71, 0x40, 65]);
        }, timeout: const Duration(milliseconds: 50)),
        throwsA(isA<TimeoutException>()),
      );
      expect(writes, [request]);
    },
  );

  test(
    'CON-02 early read error is observed once with zero uncaught Zone errors',
    () async {
      final errors = <Object>[];
      final done = Completer<void>();
      var caught = 0;
      unawaited(
        runZonedGuarded(() async {
          final input = StreamController<List<int>>.broadcast();
          final router = KoiByteStreamRouter()..attach(input.stream);
          try {
            await router.request([1], (_) async {
              input.addError(StateError('read before write finished'));
              await Future<void>.delayed(const Duration(milliseconds: 10));
            }, timeout: const Duration(milliseconds: 50));
          } on Object {
            caught++;
          }
          await router.dispose();
          await input.close();
          done.complete();
        }, (e, s) => errors.add(e)),
      );
      await done.future.timeout(const Duration(seconds: 1));
      expect(caught, 1);
      expect(errors, isEmpty);
    },
  );
  test(
    'CON-03 queued jobs fail promptly after a permanently blocked write',
    () async {
      final router = KoiByteStreamRouter(
        writeTimeout: const Duration(milliseconds: 5),
      );
      final blocked = Completer<void>();
      var secondWrote = false;
      final first = expectLater(
        router.send([
          [1],
        ], (_) => blocked.future),
        throwsA(isA<TimeoutException>()),
      );
      final second = expectLater(
        router.send(
          [
            [2],
          ],
          (_) async {
            secondWrote = true;
          },
        ),
        throwsA(isA<Exception>()),
      );
      await Future.wait([first, second]);
      expect(secondWrote, isFalse);
      blocked.complete();
      await router.dispose();
    },
  );
}
