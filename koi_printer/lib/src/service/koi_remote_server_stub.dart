import 'package:koi_printer/src/service/koi_remote_protocol.dart';

/// Web facade: receiving requires a native app.
class KoiRemotePrintServer {
  /// Keeps the same constructor contract as the native receiver.
  KoiRemotePrintServer(this.controller);

  /// Matches the native local-only receiver constructor.
  KoiRemotePrintServer.loopback(this.controller);

  /// Job controller, retained for parity with the native receiver.
  final KoiRemotePrintController controller;

  /// Receiving sockets are unavailable on web.
  Future<List<String>> start({int port = 0}) =>
      Future.error(UnsupportedError('The receiver requires a native app'));

  /// No socket resources exist in the web facade.
  Future<void> close() async {}
}
