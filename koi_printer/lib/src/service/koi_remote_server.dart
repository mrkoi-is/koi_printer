import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:koi_printer/src/service/koi_remote_protocol.dart';

/// Opt-in LAN receiver. Closing the screen stops listening and closes clients.
class KoiRemotePrintServer {
  /// Creates a [KoiRemotePrintServer] instance.
  KoiRemotePrintServer(this.controller);

  /// Session controller responsible for validating and deduplicating requests.
  final KoiRemotePrintController controller;
  HttpServer? _server;
  final _clients = <WebSocket>{};

  /// Starts the receiver and returns its actual reachable LAN addresses.
  Future<List<String>> start({int port = 0}) async {
    if (_server != null) throw StateError('Receiver already started');
    final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    _server = server;
    server.listen((request) async {
      if (!WebSocketTransformer.isUpgradeRequest(request)) {
        request.response.statusCode = 400;
        await request.response.close();
        return;
      }
      final socket = await WebSocketTransformer.upgrade(request);
      _clients.add(socket);
      socket.listen(
        (raw) {
          try {
            final data = jsonDecode(raw as String) as Map<String, dynamic>;
            unawaited(
              controller
                  .handle(data, (response) {
                    if (socket.readyState == WebSocket.open) {
                      socket.add(jsonEncode(response));
                    }
                  })
                  .catchError((Object error) {
                    if (socket.readyState == WebSocket.open) {
                      socket.add(
                        jsonEncode({
                          'requestId': data['requestId'],
                          'status': 'failed',
                          'error': error.toString(),
                        }),
                      );
                    }
                  }),
            );
          } on Object catch (error) {
            socket.add(
              jsonEncode({'status': 'failed', 'error': error.toString()}),
            );
          }
        },
        onDone: () => _clients.remove(socket),
        onError: (Object _) => _clients.remove(socket),
      );
    });
    final addresses = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    return [
      for (final interface in addresses)
        for (final address in interface.addresses)
          'ws://${address.address}:${server.port}',
    ];
  }

  /// Stops new work and awaits cleanup of active resources.
  Future<void> close() async {
    await Future.wait(_clients.map((s) => s.close()));
    _clients.clear();
    await _server?.close(force: true);
    _server = null;
  }
}
