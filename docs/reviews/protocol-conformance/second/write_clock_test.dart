// Additional deterministic check, using the workspace test clock.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer_connection/src/transport/koi_io.dart';

void main() {
  test(
    'C02 distinguishes queue delay, blocked writes and late completion',
    () async {
      late KoiByteStreamRouter router;
      final input = StreamController<List<int>>.broadcast();
      fakeAsync((clock) {
        const limit = Duration(milliseconds: 2);
        var invalidations = 0;
        router = KoiByteStreamRouter(
          writeTimeout: limit,
          onInvalidated: () => invalidations++,
        )..attach(input.stream);
        final queue = Completer<void>();
        final release = Completer<void>();
        unawaited(router.execute(() => queue.future));
        var started = false;
        Object? failure;
        unawaited(
          router
              .request([1], (_) {
                started = true;
                return release.future;
              }, timeout: const Duration(seconds: 1))
              .then<void>(
                (_) => fail('The write did not complete'),
                onError: (Object error) {
                  failure = error;
                },
              ),
        );
        clock.elapse(const Duration(milliseconds: 50));
        expect(started, isFalse);
        expect(failure, isNull);
        queue.complete();
        clock.flushMicrotasks();
        expect(started, isTrue);
        clock.elapse(const Duration(microseconds: 1999));
        expect(failure, isNull);
        clock.elapse(const Duration(microseconds: 1));
        expect(
          failure,
          isA<TimeoutException>().having((e) => e.duration, 'duration', limit),
        );
        expect(invalidations, 1);
        release.complete();
        clock.elapse(const Duration(seconds: 2));
        expect(invalidations, 1);
        expect(clock.nonPeriodicTimerCount, 0);
      });
      await router.dispose();
      await input.close();
    },
  );
}
