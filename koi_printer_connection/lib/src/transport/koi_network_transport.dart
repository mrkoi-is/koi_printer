// coverage:ignore-file
// 本文件仅包装 dart:io Socket。
// 操作系统 Socket 通信由集成/构建验证；网络适配器逻辑则通过 Fake 端口进行单测。

import 'dart:async';
import 'dart:io';

/// 独立于 `dart:io` 具体 Socket 类型的 TCP 抽象连接。
abstract interface class KoiNetworkConnection {
  /// 接收到的 TCP 字节流。
  Stream<List<int>> get input;

  /// 写入单个分片。
  Future<void> write(List<int> bytes);

  /// 刷新缓冲区中的待发送字节。
  Future<void> flush();

  /// 关闭网络连接。
  Future<void> close();
}

/// 网络适配器使用的 TCP 连接工厂接口。
// ignore: one_member_abstracts
abstract interface class KoiNetworkTransport {
  /// 连接到结构化的 host/port 端点。
  Future<KoiNetworkConnection> connect(
    String host,
    int port, {
    required Duration timeout,
  });
}

/// 生产环境 TCP 网络传输实现。
class SocketNetworkTransport implements KoiNetworkTransport {
  /// 创建套接字传输实例。
  const SocketNetworkTransport();

  @override
  Future<KoiNetworkConnection> connect(
    String host,
    int port, {
    required Duration timeout,
  }) async {
    final socket = await Socket.connect(host, port, timeout: timeout);
    return _SocketNetworkConnection(socket);
  }
}

class _SocketNetworkConnection implements KoiNetworkConnection {
  _SocketNetworkConnection(this._socket);

  final Socket _socket;

  @override
  Stream<List<int>> get input => _socket;

  @override
  Future<void> write(List<int> bytes) async {
    _socket.add(bytes);
  }

  @override
  Future<void> flush() => _socket.flush();

  @override
  Future<void> close() => _socket.close();
}
