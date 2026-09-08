// coverage:ignore-file
// This file only wraps dart:io Socket. Host integration/build checks cover the
// OS socket path; network adapter policy is covered through a fake port.

import 'dart:async';
import 'dart:io';

/// A TCP connection independent of `dart:io`'s Socket type.
abstract interface class KoiNetworkConnection {
  /// Incoming TCP chunks.
  Stream<List<int>> get input;

  /// Writes one chunk.
  Future<void> write(List<int> bytes);

  /// Flushes pending bytes.
  Future<void> flush();

  /// Closes the connection.
  Future<void> close();
}

/// TCP connection factory used by the network adapter.
// ignore: one_member_abstracts
abstract interface class KoiNetworkTransport {
  /// Connects to a structured host/port endpoint.
  Future<KoiNetworkConnection> connect(
    String host,
    int port, {
    required Duration timeout,
  });
}

/// Production TCP transport.
class SocketNetworkTransport implements KoiNetworkTransport {
  /// Creates a socket transport.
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
