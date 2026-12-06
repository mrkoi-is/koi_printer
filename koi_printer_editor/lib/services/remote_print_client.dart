import 'dart:async';
import 'dart:convert';

import 'package:koi_printer/koi_printer.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class KoiRemotePrintClient {
  KoiRemotePrintClient({
    this.connectTimeout = const Duration(seconds: 5),
    this.ackTimeout = const Duration(seconds: 10),
  });
  final Duration connectTimeout;
  final Duration ackTimeout;
  WebSocketChannel? _channel;
  String? _requestId;
  bool _cancelRequested = false;
  bool _submitted = false;
  Future<Map<String, dynamic>> send(
    Uri address,
    KoiTemplateManifest manifest, {
    void Function(String)? onStatus,
    KoiCommandProtocol? protocol,
    Duration executionTimeout = const Duration(seconds: 130),
    String? requestId,
    bool queryOnly = false,
  }) async {
    final id = requestId ?? 'proof_${DateTime.now().microsecondsSinceEpoch}';
    _requestId = id;
    _cancelRequested = false;
    _submitted = false;
    final channel = WebSocketChannel.connect(address);
    _channel = channel;
    final accepted = Completer<void>();
    final terminal = Completer<Map<String, dynamic>>();
    void fail(Object error, StackTrace stack) {
      if (!accepted.isCompleted) accepted.complete();
      if (!terminal.isCompleted) terminal.completeError(error, stack);
    }

    // Observe terminal errors before awaiting connection or acceptance.
    final outcome = terminal.future
        .then<
          ({Map<String, dynamic>? value, Object? error, StackTrace? stack})
        >(
          (v) => (value: v, error: null, stack: null),
          onError: (Object e, StackTrace s) =>
              (value: null, error: e, stack: s),
        );
    final subscription = channel.stream.listen(
      (raw) {
        try {
          final response = jsonDecode(raw as String) as Map<String, dynamic>;
          if (response['requestId'] != id) return;
          final status = response['status'] as String;
          onStatus?.call(status);
          if (!accepted.isCompleted) accepted.complete();
          if (status != 'accepted' && !terminal.isCompleted) {
            terminal.complete(response);
          }
        } on Object catch (error, stack) {
          fail(error, stack);
        }
      },
      onError: fail,
      onDone: () => fail(
        StateError(
          'Disconnected; query the original request ID before printing again',
        ),
        StackTrace.current,
      ),
    );
    try {
      await channel.ready.timeout(connectTimeout);
      if (_cancelRequested) {
        // Cancelling a lookup says nothing about the original print job.
        if (queryOnly) return {'requestId': id, 'status': 'unknown'};
        return {
          'requestId': id,
          'status': 'cancelled',
          'mayHavePrinted': false,
        };
      }
      channel.sink.add(
        jsonEncode({
          'protocolVersion': 1,
          'requestId': id,
          'type': queryOnly ? 'status' : 'print',
          if (!queryOnly) 'manifest': manifest.toJson(),
          'options': {
            'copies': 1,
            if (protocol != null) 'protocol': protocol.name,
          },
        }),
      );
      _submitted = true;
      await accepted.future.timeout(ackTimeout);
      final result = await outcome.timeout(executionTimeout);
      if (result.error != null) {
        Error.throwWithStackTrace(result.error!, result.stack!);
      }
      return result.value!;
    } finally {
      await subscription.cancel();
      await channel.sink.close();
      if (identical(_channel, channel)) _channel = null;
    }
  }

  String? get requestId => _requestId;
  void cancel() {
    _cancelRequested = true;
    if (!_submitted) return;
    _channel?.sink.add(
      jsonEncode({
        'protocolVersion': 1,
        'requestId': _requestId,
        'type': 'cancel',
      }),
    );
  }

  Future<void> close() async {
    await _channel?.sink.close();
    _channel = null;
  }
}
