import 'dart:async';

import 'package:koi_printer_connection/src/model/koi_connection_exception.dart';

/// Serial operations consume failures without hiding them from their caller.
class KoiSerialExecutor {
  Future<void> _tail = Future<void>.value();

  /// Controls function.
  Future<T> run<T>(Future<T> Function() operation) {
    final result = _tail.then((_) => operation());
    _tail = result.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return result;
  }
}

/// One immutable connection session. Closing invalidates active and queued I/O.
class KoiByteStreamRouter {
  /// Creates a [KoiByteStreamRouter] instance.
  KoiByteStreamRouter({
    this.writeTimeout = const Duration(seconds: 10),
    this.operationTimeout = const Duration(seconds: 120),
    this.onInvalidated,
  });

  /// Maximum duration of one transport write.
  final Duration writeTimeout;

  /// Maximum session operation duration, excluding queue wait time.
  final Duration operationTimeout;

  /// Called once when this session becomes unusable.
  final void Function()? onInvalidated;
  final _incoming = StreamController<List<int>>.broadcast();
  final _serial = KoiSerialExecutor();
  final _closed = Completer<void>();
  StreamSubscription<List<int>>? _subscription;
  bool _responseSynchronized = true;

  static const _disconnectedError = KoiConnectionException(
    code: KoiConnectionErrorCode.disconnected,
    operation: 'session',
    message: 'Connection session is closed.',
  );
  void _check() {
    if (_closed.isCompleted) throw _disconnectedError;
  }

  /// Attaches the sole input listener before any response request is sent.
  void attach(Stream<List<int>> source, {void Function()? onDone}) {
    _check();
    if (_subscription != null) throw StateError('Session already attached');
    _subscription = source.listen(
      (data) {
        if (!_incoming.isClosed) _incoming.add(List<int>.from(data));
      },
      onError: (Object error, StackTrace stack) {
        if (!_incoming.isClosed) _incoming.addError(error, stack);
        invalidate(error);
      },
      onDone: () {
        invalidate();
        onDone?.call();
      },
    );
  }

  /// Immediately makes a session unusable, including writers completing late.
  Object _reason = _disconnectedError;

  /// Controls invalidate.
  void invalidate([Object? error]) {
    if (_closed.isCompleted) return;
    _reason = error ?? _disconnectedError;
    _closed.complete();
    onInvalidated?.call();
  }

  Future<T> _guard<T>(Future<T> future, Duration timeout) async {
    // Install both listeners immediately; neither a late write nor read error
    // may escape as an unhandled Zone error.
    final closed = _closed.future.then<T>(
      (_) => Error.throwWithStackTrace(_reason, StackTrace.current),
    );
    try {
      return await Future.any([future, closed]).timeout(timeout);
    } on Object catch (error) {
      invalidate(error);
      rethrow;
    }
  }

  /// Controls function.
  Future<T> execute<T>(Future<T> Function() operation) => _serial.run(() async {
    _check();
    return _guard(Future<T>.sync(operation), operationTimeout);
  });

  /// Snapshots and sends all chunks, stopping immediately on session
  /// invalidation.
  Future<void> send(
    Iterable<List<int>> chunks,
    Future<void> Function(List<int>) writer,
  ) {
    final snapshot = chunks.map(List<int>.of).toList();
    return execute(() async {
      for (final chunk in snapshot) {
        _check();
        await _guard(Future<void>.sync(() => writer(chunk)), writeTimeout);
        _check();
      }
    });
  }

  /// Installs response error handling before writing and waiting for a
  /// response.
  Future<List<int>> request(
    List<int> bytes,
    Future<void> Function(List<int>) writer, {
    required Duration timeout,
  }) {
    final snapshot = List<int>.of(bytes);
    return execute(() async {
      if (!_responseSynchronized) throw _disconnectedError;
      final response = Completer<List<int>>();
      // Convert errors to data before writing, even when writing is blocked.
      final observed = response.future
          .then<({List<int>? data, Object? error, StackTrace? stack})>(
            (data) => (data: data, error: null, stack: null),
            onError: (Object error, StackTrace stack) =>
                (data: null, error: error, stack: stack),
          );
      final subscription = _incoming.stream.listen(
        (data) {
          if (!response.isCompleted) response.complete(data);
        },
        onError: (Object error, StackTrace stack) {
          if (!response.isCompleted) response.completeError(error, stack);
        },
        onDone: () {
          if (!response.isCompleted) response.completeError(_disconnectedError);
        },
      );
      try {
        await _guard(Future<void>.sync(() => writer(snapshot)), writeTimeout);
        final result = await _guard(observed, timeout);
        if (result.error != null) {
          Error.throwWithStackTrace(result.error!, result.stack!);
        }
        return result.data!;
      } on Object {
        _responseSynchronized = false;
        rethrow;
      } finally {
        await subscription.cancel();
      }
    });
  }

  /// Invalidates this session and releases its input subscription.
  Future<void> dispose() async {
    invalidate();
    try {
      final cancellation = _subscription?.cancel();
      _subscription = null;
      await cancellation;
    } finally {
      _subscription = null;
      if (!_incoming.isClosed) await _incoming.close();
    }
  }
}
