import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';
import 'package:koi_printer_connection/src/transport/koi_io.dart';

void main() {
  group('connection states and types', () {
    test('keeps the public state set stable', () {
      expect(KoiConnectionState.values.length, 7);
      expect(KoiConnectionState.values, contains(KoiConnectionState.ready));
      expect(KoiConnectionType.values.length, 4);
      expect(KoiConnectionType.values, contains(KoiConnectionType.usb));
    });

    test('policy computes linear and exponential delays', () {
      const linear = KoiConnectionPolicy(
        retryDelay: Duration(milliseconds: 100),
      );
      expect(linear.delayForRetry(5), const Duration(milliseconds: 100));

      const exponential = KoiConnectionPolicy(
        retryDelay: Duration(milliseconds: 100),
        retryStrategy: KoiRetryStrategy.exponential,
      );
      expect(exponential.delayForRetry(2), const Duration(milliseconds: 400));
      expect(
        exponential.delayForRetry(20),
        const Duration(milliseconds: 102400),
      );
    });
  });

  test('connection exception preserves code and retry metadata', () {
    const error = KoiConnectionException(
      code: KoiConnectionErrorCode.notPaired,
      operation: 'connect',
      message: 'Pair the printer first.',
    );
    expect(error.code, KoiConnectionErrorCode.notPaired);
    expect(error.retryable, isFalse);
    expect(error.toString(), contains('notPaired'));
  });

  test('generic plugin text is classified', () {
    final error = KoiConnectionException.from(
      StateError('Bluetooth adapter is disabled'),
      operation: 'connect',
    );
    expect(error.code, KoiConnectionErrorCode.bluetoothOff);
  });

  test('classifies common plugin code labels without losing specificity', () {
    expect(
      KoiConnectionException.from(
        StateError('BtcConnectionException(adapterOff)'),
        operation: 'connect',
      ).code,
      KoiConnectionErrorCode.bluetoothOff,
    );
    expect(
      KoiConnectionException.from(
        StateError('Service FF00 characteristic FF01 not found'),
        operation: 'discoverServices',
      ).code,
      KoiConnectionErrorCode.characteristicNotFound,
    );
    expect(
      KoiConnectionException.from(
        StateError('Invalid address for RFCOMM connection'),
        operation: 'connect',
      ).code,
      KoiConnectionErrorCode.invalidConfiguration,
    );
    expect(
      KoiConnectionException.from(
        StateError('operation notSupported on this platform'),
        operation: 'connect',
      ).code,
      KoiConnectionErrorCode.unsupported,
    );
    expect(
      KoiConnectionException.from(
        StateError('Invalid UUID'),
        operation: 'connect',
      ).code,
      KoiConnectionErrorCode.invalidConfiguration,
    );
    expect(
      KoiConnectionException.from(
        StateError('Invalid config'),
        operation: 'connect',
      ).code,
      KoiConnectionErrorCode.invalidConfiguration,
    );
    expect(
      KoiConnectionException.from(
        StateError('Invalid argument'),
        operation: 'connect',
      ).code,
      KoiConnectionErrorCode.invalidConfiguration,
    );
  });

  group('KoiByteStreamRouter', () {
    test(
      'owns one input subscription and forwards errors and completion',
      () async {
        final source = StreamController<List<int>>();
        final router = KoiByteStreamRouter();
        var done = false;

        router.attach(
          source.stream,
          onDone: () => done = true,
        );
        expect(
          () => router.attach(const Stream<List<int>>.empty()),
          throwsStateError,
        );

        final response = router.request(
          [0x10],
          (_) async => source.addError(StateError('input failed')),
          timeout: const Duration(milliseconds: 100),
        );
        await expectLater(response, throwsA(isStateError));
        await source.close();
        await Future<void>.delayed(Duration.zero);

        expect(done, isTrue);
        await router.dispose();
      },
    );

    test('serializes writes in order', () async {
      final router = KoiByteStreamRouter();
      final writes = <List<int>>[];

      await router.send(
        [
          [1],
          [2, 3],
        ],
        (chunk) async {
          writes.add(List<int>.from(chunk));
        },
      );

      expect(writes, [
        [1],
        [2, 3],
      ]);
      await router.dispose();
    });

    test('classifies an input stream closure as disconnected', () async {
      final source = StreamController<List<int>>();
      final router = KoiByteStreamRouter()..attach(source.stream);

      final response = router.request(
        [0x10],
        (_) async => source.close(),
        timeout: const Duration(milliseconds: 100),
      );

      await expectLater(
        response,
        throwsA(
          isA<KoiConnectionException>().having(
            (error) => error.code,
            'code',
            KoiConnectionErrorCode.disconnected,
          ),
        ),
      );
      await router.dispose();
    });

    test('rejects later requests after a response timeout', () async {
      final source = StreamController<List<int>>.broadcast();
      final router = KoiByteStreamRouter()..attach(source.stream);

      await expectLater(
        router.request(
          [0x10],
          (_) async {},
          timeout: const Duration(milliseconds: 1),
        ),
        throwsA(isA<TimeoutException>()),
      );

      source.add([0x11]);
      var wroteSecondRequest = false;
      await expectLater(
        router.request(
          [0x20],
          (_) async {
            wroteSecondRequest = true;
          },
          timeout: const Duration(milliseconds: 100),
        ),
        throwsA(
          isA<KoiConnectionException>().having(
            (error) => error.code,
            'code',
            KoiConnectionErrorCode.disconnected,
          ),
        ),
      );
      expect(wroteSecondRequest, isFalse);

      await source.close();
      await router.dispose();
    });
  });
}
