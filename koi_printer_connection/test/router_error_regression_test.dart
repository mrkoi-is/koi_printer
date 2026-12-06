import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer_connection/src/transport/koi_io.dart';

void main() {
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
