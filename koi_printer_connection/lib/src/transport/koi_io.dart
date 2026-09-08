import 'dart:async';

import 'package:koi_printer_connection/src/model/koi_connection_exception.dart';

/// 串行执行器，按序串行化写入与请求/响应操作，避免并发交错。
class KoiSerialExecutor {
  Future<void> _tail = Future<void>.value();

  /// 在前序所有操作完成后执行 [operation]。
  Future<T> run<T>(Future<T> Function() operation) {
    final result = _tail.then((_) => operation());
    _tail = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }
}

/// 字节流响应路由器，负责管理传输层单输入流的唯一监听。
///
/// 在开始发送写入请求前预先创建监听 Future，确保即使打印机同步瞬时返回响应也不会发生竞态遗漏。
class KoiByteStreamRouter {
  final _incoming = StreamController<List<int>>.broadcast();
  final _serial = KoiSerialExecutor();
  final _closed = Completer<void>();
  StreamSubscription<List<int>>? _subscription;

  static const _disconnectedError = KoiConnectionException(
    code: KoiConnectionErrorCode.disconnected,
    operation: 'read',
    message: '打印机输入流已关闭。',
    retryable: true,
  );

  /// 为输入源 [source] 挂载唯一监听。
  void attach(
    Stream<List<int>> source, {
    void Function()? onDone,
  }) {
    if (_subscription != null) {
      throw StateError('KoiByteStreamRouter 仅允许挂载一个输入流。');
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

  /// 按顺序依次发送多个字节分片。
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

  /// 发送单次请求并等待下一帧响应数据。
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

  /// 关闭输入流监听与待处理响应流。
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
