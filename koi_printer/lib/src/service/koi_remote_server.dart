import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:koi_printer/src/service/koi_remote_protocol.dart';

/// Opt-in LAN receiver. Closing the screen stops listening and closes clients.
class KoiRemotePrintServer {
  /// Creates a [KoiRemotePrintServer] instance.
  KoiRemotePrintServer(this.controller) : _loopback = false;

  /// Listens only on 127.0.0.1 for a local sender or a device-free test.
  KoiRemotePrintServer.loopback(this.controller) : _loopback = true;

  final bool _loopback;

  /// Controller responsible for validating and deduplicating requests.
  final KoiRemotePrintController controller;
  HttpServer? _server;
  Future<List<String>>? _starting;
  Future<void>? _closing;
  final _requests = <Future<void>>{};
  final _clients = <WebSocket, KoiRemoteReply>{};

  /// Starts the receiver and returns its actual reachable LAN addresses.
  /// Returns an empty list if [close] interrupts startup.
  Future<List<String>> start({int port = 0}) async {
    if (_server != null || _starting != null || _closing != null) {
      throw StateError('Receiver already started or stopping');
    }
    try {
      return await (_starting = _bind(port));
    } finally {
      _starting = null;
    }
  }

  Future<List<String>> _bind(int port) async {
    final server = await HttpServer.bind(
      _loopback ? InternetAddress.loopbackIPv4 : InternetAddress.anyIPv4,
      port,
    );
    late List<InternetAddress> addresses;
    try {
      addresses = _loopback
          ? [server.address]
          : [
              for (final interface in await NetworkInterface.list(
                type: InternetAddressType.IPv4,
              ))
                ...interface.addresses,
            ];
    } on Object {
      await server.close(force: true);
      rethrow;
    }
    if (_closing != null) {
      await server.close(force: true);
      return [];
    }
    _server = server;
    server.listen((request) async {
      if (!identical(_server, server) ||
          !WebSocketTransformer.isUpgradeRequest(request)) {
        request.response.statusCode = 400;
        await request.response.close();
        return;
      }
      WebSocket socket;
      try {
        socket = await WebSocketTransformer.upgrade(request);
      } on IOException {
        // Closing the listener can interrupt the HTTP upgrade.
        return;
      }
      if (!identical(_server, server)) {
        await socket.close();
        return;
      }
      void reply(Map<String, dynamic> response) {
        if (socket.readyState == WebSocket.open) {
          socket.add(jsonEncode(response));
        }
      }

      void removeClient() {
        _clients.remove(socket);
        controller.detach(reply);
      }

      _clients[socket] = reply;
      socket.listen(
        (raw) {
          if (!identical(_server, server)) return;
          try {
            final data = jsonDecode(raw as String) as Map<String, dynamic>;
            // Track work before any submit callback can reenter close().
            final task =
                Future<void>.microtask(() => controller.handle(data, reply))
                    .catchError((Object error) {
                      reply({
                        'requestId': data['requestId'],
                        'status': 'unknown',
                        'mayHavePrinted': true,
                        'error': error.toString(),
                      });
                    });
            _requests.add(task);
            unawaited(task.whenComplete(() => _requests.remove(task)));
          } on Object catch (error) {
            socket.add(
              jsonEncode({'status': 'failed', 'error': error.toString()}),
            );
          }
        },
        onDone: removeClient,
        onError: (Object _) => removeClient(),
      );
    });
    return [
      for (final address in addresses) 'ws://${address.address}:${server.port}',
    ];
  }

  /// Stops admission, detaches clients and waits for pending receipt writes.
  /// The caller can safely close its receipt store after this completes.
  Future<void> close() =>
      _closing ??= _stop().whenComplete(() => _closing = null);

  Future<void> _stop() async {
    final starting = _starting;
    if (starting != null) {
      // The start caller receives any bind failure. No listener survived it.
      await starting.then<void>((_) {}, onError: (Object _) {});
    }
    final server = _server;
    _server = null;
    final clients = Map<WebSocket, KoiRemoteReply>.of(_clients);
    _clients.clear();
    clients.values.forEach(controller.detach);
    await Future.wait([
      if (server != null) server.close(force: true),
      for (final socket in clients.keys) socket.close(),
      ..._requests,
    ]);
  }
}
