import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:koi_printer/koi_printer.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class KoiRemotePrintClient {
  KoiRemotePrintClient({
    this.connectTimeout = const Duration(seconds: 5),
    this.ackTimeout = const Duration(seconds: 10),
  });
  final Duration connectTimeout;
  final Duration ackTimeout;
  String? _requestId;
  void Function()? _cancel;
  Future<void> Function()? _close;
  String? _connectingPrintId;

  /// A request still waiting for its socket, cleared before handing off a frame.
  String? get connectingPrintId => _connectingPrintId;

  static String newRequestId() {
    final random = Random.secure();
    final suffix = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    return 'proof_$suffix';
  }

  static void _validateReceipt(
    Map<String, dynamic> reply, {
    required bool queryOnly,
  }) {
    final receiver = reply['receiverId'];
    final bytes = reply['bytesSent'];
    final expiry = reply['expiresAt'];
    final phase = reply['phase'];
    final confirmation = reply['confirmationLevel'];
    final possible = reply['mayHavePrinted'];
    if (reply['protocolVersion'] != 2 ||
        receiver is! String ||
        receiver.trim().isEmpty ||
        bytes is! int ||
        bytes < 0 ||
        possible is! bool ||
        (reply['status'] != 'transferred' && confirmation != 'none') ||
        (queryOnly && reply['status'] != 'unknown' && expiry == null) ||
        (expiry != null &&
            (expiry is! String || DateTime.tryParse(expiry) == null))) {
      throw const FormatException('Invalid v2 print receipt');
    }
    final valid = switch (reply['status']) {
      'accepted' =>
        expiry != null && (phase == 'accepted' || phase == 'transmitting'),
      'transferred' =>
        expiry != null &&
            possible &&
            ((phase == 'transferred' && confirmation == 'transport') ||
                (phase == 'deviceConfirmed' && confirmation == 'device')),
      'failed' =>
        (phase == 'rejected' && !possible && bytes == 0) ||
            (phase == 'unknown' && possible),
      'cancelled' =>
        (phase == 'cancelled' && !possible && bytes == 0) ||
            (phase == 'unknown' && possible),
      'unknown' => phase == 'unknown',
      _ => false,
    };
    koiDecodeReplies(reply);
    if (!valid) throw const FormatException('Inconsistent v2 print receipt');
  }

  /// Control operations are never translated into print submissions.
  Future<Map<String, dynamic>> control(
    Uri address,
    String id,
    String type, {
    String? receiverId,
    Map<String, dynamic>? receipt,
  }) async {
    if (!const {'capabilities', 'synced', 'reviewed'}.contains(type)) {
      throw ArgumentError.value(type);
    }
    final channel = WebSocketChannel.connect(address);
    try {
      await channel.ready.timeout(connectTimeout);
      channel.sink.add(
        jsonEncode({
          'protocolVersion': 2,
          'requestId': id,
          'type': type,
          'receiverId': ?receiverId,
          'replyDigest': ?receipt?['replyDigest'],
          'generation': ?receipt?['generation'],
        }),
      );
      final raw = await channel.stream.first.timeout(ackTimeout);
      final result = jsonDecode(raw as String) as Map<String, dynamic>;
      if (result['protocolVersion'] != 2 ||
          result['requestId'] != id ||
          result['receiverId'] is! String ||
          (result['receiverId'] as String).isEmpty ||
          receiverId != null && result['receiverId'] != receiverId ||
          type == 'capabilities' &&
              (result['type'] != type || result['nativeReplies'] != true) ||
          type != 'capabilities' &&
              (result[type] != true ||
                  result['generation'] != receipt?['generation'])) {
        throw const FormatException('接收端版本、身份或回执不符');
      }
      return result;
    } finally {
      await channel.sink.close();
    }
  }

  Future<Map<String, dynamic>> send(
    Uri address,
    KoiTemplateManifest manifest, {
    KoiNativeProgram? program,
    void Function(String)? onStatus,
    void Function(Map<String, dynamic>)? onReceipt,
    KoiCommandProtocol? protocol,
    bool strictCompatibility = false,
    bool previewDifferencesConfirmed = false,
    String? expectedProfileId,
    bool? rasterizeLabelChinese,
    int copies = 1,
    KoiPaperSize? paperSize,
    Duration executionTimeout = const Duration(seconds: 130),
    String? requestId,
    String? receiverId,
    bool queryOnly = false,
  }) async {
    if (_close != null) throw StateError('A remote request is already open');
    final id = requestId ?? newRequestId();
    _requestId = id;
    var peer = receiverId;
    var cancelled = false;
    var detached = false;
    var submitted = false;
    final channel = WebSocketChannel.connect(address);
    _connectingPrintId = queryOnly ? null : id;
    final finished = Completer<void>();
    final connectingCancellation = Completer<void>();
    final accepted = Completer<void>();
    final terminal = Completer<Map<String, dynamic>>();
    Map<String, dynamic> cancelledLookup() => {
      'requestId': id,
      'status': 'unknown',
      'lookupCancelled': true,
    };

    void finishWaiting(Map<String, dynamic> result) {
      if (!accepted.isCompleted) accepted.complete();
      if (!terminal.isCompleted) terminal.complete(result);
    }

    _cancel = () {
      if (cancelled || detached || terminal.isCompleted) return;
      cancelled = true;
      if (!submitted) {
        connectingCancellation.complete();
      } else if (queryOnly) {
        finishWaiting(cancelledLookup());
      } else {
        channel.sink.add(
          jsonEncode({
            'protocolVersion': 2,
            'requestId': id,
            'receiverId': ?peer,
            'type': 'cancel',
          }),
        );
      }
    };

    _close = () {
      detached = true;
      if (!submitted) {
        if (!connectingCancellation.isCompleted) {
          connectingCancellation.complete();
        }
      } else {
        finishWaiting(
          queryOnly
              ? cancelledLookup()
              : {
                  'requestId': id,
                  'receiverId': ?peer,
                  'status': 'unknown',
                  'mayHavePrinted': true,
                },
        );
      }
      return finished.future;
    };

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
          if (terminal.isCompleted || detached || (cancelled && queryOnly)) {
            return;
          }
          _validateReceipt(response, queryOnly: queryOnly);
          final responseReceiver = response['receiverId'] as String?;
          if (peer != null && peer != responseReceiver) {
            throw StateError(
              'Reply belongs to a different or unidentified receiver',
            );
          }
          peer ??= responseReceiver;
          final status = response['status'] as String;
          onReceipt?.call(response);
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
      try {
        await Future.any([
          channel.ready,
          connectingCancellation.future,
        ]).timeout(connectTimeout);
      } on Object {
        if (!cancelled && !detached) rethrow;
      }
      _connectingPrintId = null;
      if (cancelled || detached) {
        // Cancelling a lookup says nothing about the original print job.
        if (queryOnly) return cancelledLookup();
        return {
          'requestId': id,
          'receiverId': ?receiverId,
          'status': 'cancelled',
          'bytesSent': 0,
          'mayHavePrinted': false,
        };
      }
      channel.sink.add(
        jsonEncode({
          'protocolVersion': 2,
          'requestId': id,
          'receiverId': ?receiverId,
          'type': queryOnly
              ? 'status'
              : strictCompatibility
              ? 'printStrict'
              : 'print',
          if (!queryOnly && program == null) 'manifest': manifest.toJson(),
          if (!queryOnly && program != null) 'program': program.toJson(),
          'options': {
            if (previewDifferencesConfirmed)
              'previewDifferencesConfirmed': true,
            'copies': copies,
            if (paperSize != null)
              'paperSize': {
                'widthMm': paperSize.widthMm,
                'widthDots': paperSize.widthDots,
                'dpi': paperSize.dpi,
              },
            if (protocol != null) 'protocol': protocol.name,
            'expectedProfileId': ?expectedProfileId,
            'rasterizeLabelChinese': ?rasterizeLabelChinese,
          },
        }),
      );
      submitted = true;
      await accepted.future.timeout(ackTimeout);
      final result = await outcome.timeout(executionTimeout);
      if (result.error != null) {
        Error.throwWithStackTrace(result.error!, result.stack!);
      }
      return result.value!;
    } finally {
      _connectingPrintId = null;
      _cancel = null;
      try {
        await subscription.cancel();
        final closed = channel.sink.close();
        if (!submitted) {
          // An unfinished upgrade can keep the sink close future pending.
          unawaited(
            closed.then<void>((_) {}, onError: (Object _, StackTrace _) {}),
          );
        } else {
          await closed;
        }
      } finally {
        _close = null;
        finished.complete();
      }
    }
  }

  String? get requestId => _requestId;

  /// Only an explicit cancellation of a submitted print sends a cancel frame.
  void cancel() => _cancel?.call();

  /// Stop waiting locally without cancelling a print already handed to the socket.
  Future<void> close() => _close?.call() ?? Future<void>.value();
}
