import 'dart:async';

import 'package:koi_printer_connection/src/model/koi_connection_exception.dart';

/// Serializes writes and request/response operations without blocking
/// independent printer adapters.
class KoiSerialExecutor {
  Future<void> _tail = Future<void>.value();

  /// Runs [operation] after all previous operations have settled.
  Future<T> run<T>(Future<T> Function() operation) {
    final result = _tail.then((_) => operation());
    _tail = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }
}

/// Owns the one subscription allowed on a transport input stream.
///
/// The request future is created before the write starts, so a printer that
/// answers synchronously cannot race the listener setup.
class KoiByteStreamRouter {
  final _incoming = StreamController<List<int>>.broadcast();
  final _serial = KoiSerialExecutor();
  final _closed = Completer<void>();
  StreamSubscription<List<int>>? _subscription;

  static const _disconnectedError = KoiConnectionException(
    code: KoiConnectionErrorCode.disconnected,
    operation: 'read',
    message: 'The printer input stream was closed.',
    retryable: true,
  );

  /// Attaches exactly one listener to [source].
  void attach(
    Stream<List<int>> source, {
    void Function()? onDone,
  }) {
    if (_subscription != null) {
      throw StateError('KoiByteStreamRouter can only attach one input stream.');
    }

    _subscription = source.listen(
      (data) {
        if (!_incoming.isClosed) {
          _incoming.add(List<int>.from(data));
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!_incoming.isClosed) {
          _incoming.addError(error, stackTrace);
        }
      },
      onDone: () {
        _signalClosed();
        if (!_incoming.isClosed) {
          unawaited(_incoming.close());
        }
        onDone?.call();
      },
    );
  }

  /// Sends several chunks in order.
  Future<void> send(
    Iterable<List<int>> chunks,
    Future<void> Function(List<int> chunk) writer,
  ) {
    return _serial.run(() async {
      for (final chunk in chunks) {
        await writer(chunk);
      }
    });
  }

  /// Writes a request and waits for the next response frame.
  Future<List<int>> request(
    List<int> bytes,
    Future<void> Function(List<int> data) writer, {
    required Duration timeout,
  }) {
    return _serial.run(() async {
      if (_closed.isCompleted) throw _disconnectedError;
      final response = _incoming.stream.first;
      await writer(bytes);
      final closed = _closed.future.then<List<int>>((_) {
        throw _disconnectedError;
      });
      return Future.any<List<int>>([response, closed]).timeout(timeout);
    });
  }

  /// Closes the input subscription and pending response stream.
  Future<void> dispose() async {
    _signalClosed();
    await _subscription?.cancel();
    _subscription = null;
    if (!_incoming.isClosed) {
      await _incoming.close();
    }
  }

  void _signalClosed() {
    if (!_closed.isCompleted) _closed.complete();
  }
}
