import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_connection/src/model/koi_connection_exception.dart';
import 'package:koi_printer_connection/src/model/koi_reply_framing.dart';
import 'package:koi_printer_connection/src/transport/koi_reply_profiles.dart';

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

/// Tracks physical shutdown even after the adapter has detached its link.
///
/// A later connect or dispose must wait for earlier cleanup. Cancellation
/// failures belong to the operation which detached the subscription.
class KoiLinkCleanup {
  Future<void> _pending = Future.value();
  StreamSubscription<bool>? _subscription;

  /// Treats a failed Bluetooth state stream as a link loss.
  void watch(Stream<bool> states, Future<void> Function() disconnected) {
    _subscription = states.listen(
      (connected) {
        if (!connected) unawaited(disconnected());
      },
      onError: (Object error) {
        debugPrint('Printer link-state error: $error');
        unawaited(disconnected());
      },
    );
  }

  /// Starts all cleanup steps together, including the bounded physical close.
  Future<void> release({
    required Duration timeout,
    Future<void> Function()? close,
    KoiByteStreamRouter? router,
  }) {
    final cancelState = Future<void>.sync(() => _subscription?.cancel());
    _subscription = null;
    final cleanup = Future.wait<void>([
      _pending,
      if (router != null) router.dispose(),
      cancelState,
      if (close != null)
        Future<void>.sync(close).timeout(timeout).catchError((Object error) {
          debugPrint('Connection cleanup: $error');
        }),
    ]).then<void>((_) {});
    _pending = cleanup.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return cleanup;
  }
}

/// Records only the active serialized exchange, even if the link is
/// invalidated before the asynchronous frame inspector runs.
final class KoiExchangeCapture {
  /// Keep the bounded diagnostic prefix separately from the frame parser.
  KoiExchangeCapture(this.session, this.strict);

  /// Original session ID.
  final int session;

  /// Requested integrity policy.
  final bool strict;
  final _data = BytesBuilder();
  bool _truncated = false;
  bool _started = false;
  int _written = 0;

  /// Keep no more than one full native response window for malformed data.
  void add(List<int> chunk) {
    final room = 2 * 1024 * 1024 - _data.length;
    if (chunk.length > room) _truncated = true;
    if (room > 0) {
      _data.add(chunk.length > room ? chunk.sublist(0, room) : chunk);
    }
  }

  /// Report only a completed request write, excluding protocol ACKs.
  Future<void> write(
    List<int> bytes,
    Future<void> Function(List<int>) writer,
  ) async {
    final first = !_started;
    _started = true;
    await writer(bytes);
    if (first) _written = bytes.length;
  }

  /// Preserve the original transport classification and attach the evidence.
  KoiConnectionException failure(Object error, StackTrace stack) =>
      KoiConnectionException.from(
        error,
        operation: 'sendAndReceive',
        stackTrace: stack,
        bytesSent: _written,
        mayHavePrinted: _started,
        reply: _data.isEmpty
            ? null
            : KoiDeviceReply(
                _data.takeBytes(),
                integrity: KoiReplyIntegrity.invalid,
                strict: strict,
                sessionId: session,
                truncated: _truncated,
              ),
      );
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
  final _pending = <void Function()>{};
  Object? _reason;
  StackTrace? _failureStack;
  StreamSubscription<List<int>>? _subscription;
  bool _responseSynchronized = true;
  KoiExchangeCapture? _capture;

  static const _disconnectedError = KoiConnectionException(
    code: KoiConnectionErrorCode.disconnected,
    operation: 'session',
    message: 'Connection session is closed.',
  );
  void _check() {
    if (_reason != null) throw _disconnectedError;
  }

  /// Attaches the sole input listener before any response request is sent.
  void attach(Stream<List<int>> source, {void Function()? onDone}) {
    _check();
    if (_subscription != null) throw StateError('Session already attached');
    _subscription = source.listen(
      (data) {
        if (_incoming.isClosed || _reason != null || data.isEmpty) return;
        if (data.any((byte) => byte < 0 || byte > 255)) {
          invalidate(const FormatException('Invalid printer response byte'));
          return;
        }
        _capture?.add(data);
        _incoming.add(List<int>.of(data));
      },
      // Both ordinary reads and block handshakes observe the same failure
      // through their active guards. Never deliver a second stream error.
      onError: invalidate,
      onDone: () {
        invalidate();
        onDone?.call();
      },
    );
  }

  /// Immediately makes a session unusable, including writers completing late.
  void invalidate([Object? error, StackTrace? stack]) {
    if (_reason != null) return;
    _reason = error ?? _disconnectedError;
    _failureStack = stack;
    for (final cancel in _pending) {
      cancel();
    }
    onInvalidated?.call();
  }

  Future<T> _guard<T>(Future<T> future, Duration? timeout) async {
    // Retain cancellation listeners only while their reads/writes are active.
    // A long-lived session may process many thousands of completed packets.
    final closed = Completer<T>();
    void cancel() => closed.completeError(_reason!, _failureStack);
    if (_reason != null) {
      cancel();
    } else {
      _pending.add(cancel);
    }
    try {
      final race = Future.any([future, closed.future]);
      return timeout == null ? await race : await race.timeout(timeout);
    } on Object catch (error, stack) {
      invalidate(error, stack);
      rethrow;
    } finally {
      _pending.remove(cancel);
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
    KoiReplyFraming? framing,
    bool collectResponseWindow = false,
    int responseWindowByteLimit = 64,
    KoiExchangeCapture? capture,
  }) {
    final snapshot = List<int>.of(bytes);
    return execute(() async {
      if (!_responseSynchronized) throw _disconnectedError;
      _capture = capture;
      try {
        if (KoiEscPosHandshake.forRequest(snapshot) case final handshake?) {
          return await _requestEscPosHandshake(
            snapshot,
            writer,
            handshake,
            timeout,
          );
        }
        final rule =
            framing ??
            (collectResponseWindow
                ? null
                : koiReplyFramingForRequest(snapshot));
        final waitForDeadline = rule?.waitForDeadline ?? collectResponseWindow;
        final response = Completer<List<int>>();
        final received = <int>[];
        final view = UnmodifiableListView(received);
        var extraAfterFrame = false;
        Timer? responseDeadline;
        // Convert errors to data before writing, even when writing is blocked.
        final observed = response.future
            .then<({List<int>? data, Object? error, StackTrace? stack})>(
              (data) => (data: data, error: null, stack: null),
              onError: (Object error, StackTrace stack) =>
                  (data: null, error: error, stack: stack),
            );
        void inspect(bool deadlineElapsed) {
          try {
            switch (rule!.inspect(view)) {
              case KoiReplyProgress.complete:
                response.complete(received);
              case KoiReplyProgress.incomplete:
                if (deadlineElapsed) {
                  response.completeError(
                    TimeoutException('Incomplete printer reply', timeout),
                  );
                }
              case KoiReplyProgress.invalid:
                response.completeError(
                  const FormatException('Invalid printer reply frame'),
                );
            }
          } on Object catch (error, stack) {
            response.completeError(error, stack);
          }
        }

        final subscription = _incoming.stream.listen(
          (data) {
            if (response.isCompleted) {
              if (rule != null && data.isNotEmpty) extraAfterFrame = true;
              return;
            }
            if (rule != null) {
              if (data.length > rule.maxBytes - received.length) {
                response.completeError(
                  const FormatException('Printer reply exceeds byte limit'),
                );
                return;
              }
              received.addAll(data);
              if (!waitForDeadline) inspect(false);
            } else if (collectResponseWindow) {
              // Bound diagnostic data while still treating any extra bytes as
              // ambiguous. TCP reads do not define message boundaries.
              received.addAll(
                data.take(responseWindowByteLimit - received.length),
              );
            } else {
              response.complete(data);
            }
          },
          onDone: () {
            if (!response.isCompleted) {
              response.completeError(_disconnectedError);
            }
          },
        );
        try {
          await _guard(Future<void>.sync(() => writer(snapshot)), writeTimeout);
          if (waitForDeadline) {
            responseDeadline = Timer(timeout, () {
              if (response.isCompleted) return;
              if (received.isEmpty) {
                response.completeError(
                  TimeoutException('No status reply', timeout),
                );
              } else if (rule != null) {
                inspect(true);
              } else {
                response.complete(received);
              }
            });
          }
          final result = await _guard(
            observed,
            waitForDeadline ? null : timeout,
          );
          if (result.error != null) {
            invalidate(result.error);
            Error.throwWithStackTrace(result.error!, result.stack!);
          }
          if (extraAfterFrame) {
            throw const FormatException('Extra data after printer reply frame');
          }
          return result.data!;
        } on Object {
          _responseSynchronized = false;
          rethrow;
        } finally {
          responseDeadline?.cancel();
          await subscription.cancel();
        }
      } finally {
        _capture = null;
      }
    });
  }

  Future<List<int>> _requestEscPosHandshake(
    List<int> bytes,
    Future<void> Function(List<int>) writer,
    KoiEscPosHandshake handshake,
    Duration timeout,
  ) async {
    final clock = Stopwatch()..start();
    Duration remaining() {
      final left = timeout - clock.elapsed;
      if (left <= Duration.zero) {
        throw TimeoutException('ESC/POS handshake timed out', timeout);
      }
      return left;
    }

    Future<void> write(List<int> data) {
      final left = remaining();
      return _guard(
        Future<void>.sync(() => writer(data)),
        left < writeTimeout ? left : writeTimeout,
      );
    }

    final result = <int>[];
    final frame = <int>[];
    var received = Completer<void>();
    var trailing = false;
    var retried = false;
    var blocks = 0;

    void startNextBlock() {
      frame.clear();
      received = Completer<void>();
    }

    final listener = _incoming.stream.listen((data) {
      if (data.isEmpty) return;
      if (received.isCompleted) {
        trailing = true;
        return;
      }
      final end = data.indexOf(0);
      final room = handshake.maxBlockBytes + 1 - frame.length;
      frame.addAll(data.take(end < 0 || room <= end ? room : end + 1));
      if (end >= 0) {
        trailing = end < data.length - 1;
        received.complete();
      }
    });
    try {
      await write(bytes);
      while (true) {
        await _guard(received.future, remaining());
        final more = handshake.moreBlocks(frame);
        if (trailing || (more == null && retried)) {
          await write(const [0x18]);
          throw const FormatException('Invalid ESC/POS response block');
        }
        if (more == null) {
          retried = true;
          startNextBlock();
          await write(const [0x15]);
          continue;
        }
        result.addAll(frame);
        blocks++;
        if (!more) {
          await write(const [0x06]);
          if (trailing) {
            throw const FormatException('Extra data after final ESC/POS block');
          }
          return List.unmodifiable(result);
        }
        if (blocks >= 16384) {
          await write(const [0x18]);
          throw const FormatException('Too many ESC/POS response blocks');
        }
        retried = false;
        startNextBlock();
        await write(const [0x06]);
      }
    } finally {
      await listener.cancel();
    }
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
