import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:koi_printer/src/service/koi_print_request.dart';
import 'package:koi_printer/src/template/koi_template_manifest.dart';
import 'package:koi_printer_command/koi_printer_command.dart';

/// Sends one receipt to a connected client.
typedef KoiRemoteReply = void Function(Map<String, dynamic> response);

/// Session-scoped request deduplication and explicit transfer acknowledgements.
class KoiRemotePrintController {
  /// Creates a [KoiRemotePrintController] instance.
  KoiRemotePrintController({required this.submit, required this.cancel});

  /// Validates and snapshots the request before scheduling transmission.
  final Future<KoiPrintResult> Function(KoiPrintRequest) submit;

  /// Cancels the matching job and disconnects an active partial transfer.
  final Future<void> Function(String) cancel;
  final _fingerprints = <String, String>{};
  final _states = <String, Map<String, dynamic>>{};
  final _listeners = <String, List<KoiRemoteReply>>{};

  /// Processes a versioned print, status, or cancellation message.
  Future<void> handle(
    Map<String, dynamic> message,
    KoiRemoteReply reply,
  ) async {
    final id = message['requestId'];
    if (id is! String || id.isEmpty) {
      reply({'status': 'failed', 'error': 'Missing requestId'});
      return;
    }
    void send(
      String status, {
      String? error,
      int bytesSent = 0,
      bool mayHavePrinted = false,
      List<KoiDiagnostic> diagnostics = const [],
    }) {
      final state = <String, dynamic>{
        'protocolVersion': 1,
        'requestId': id,
        'status': status,
        'bytesSent': bytesSent,
        'mayHavePrinted': mayHavePrinted,
        'error': ?error,
        'diagnostics': [
          for (final diagnostic in diagnostics)
            {
              'code': diagnostic.code,
              'severity': diagnostic.isError ? 'error' : 'warning',
              'message': diagnostic.message,
              'path': diagnostic.path,
              'property': ?diagnostic.property,
            },
        ],
      };
      _states[id] = state;
      for (final listener in List<KoiRemoteReply>.of(
        _listeners[id] ?? [reply],
      )) {
        try {
          listener(state);
        } on Object {
          /* Disconnected clients query status on reconnect. */
        }
      }
      if (status != 'accepted') _listeners.remove(id);
    }

    if (message['protocolVersion'] != 1) {
      reply({
        'requestId': id,
        'status': 'failed',
        'error': 'Unsupported protocolVersion',
      });
      return;
    }
    final type = message['type'];
    if (type == 'status') {
      final state = _states[id] ?? {'requestId': id, 'status': 'unknown'};
      reply(state);
      if (state['status'] == 'accepted') {
        _listeners.putIfAbsent(id, () => []).add(reply);
      }
      return;
    }
    if (type == 'cancel') {
      if (!_states.containsKey(id)) {
        reply({'requestId': id, 'status': 'unknown'});
        return;
      }
      try {
        await cancel(id);
      } on Object catch (error) {
        reply({
          'protocolVersion': 1,
          'requestId': id,
          'status': 'failed',
          'error': 'Cancellation failed: $error',
          'mayHavePrinted': true,
        });
        return;
      }
      reply(_states[id]!);
      return;
    }
    if (type != 'print') {
      reply({
        'requestId': id,
        'status': 'failed',
        'error': 'Unsupported request type',
      });
      return;
    }
    final fingerprint = sha256
        .convert(
          utf8.encode(
            jsonEncode(
              _canonical({
                'manifest': message['manifest'],
                'options': message['options'],
              }),
            ),
          ),
        )
        .toString();
    if (_fingerprints.containsKey(id)) {
      if (_fingerprints[id] != fingerprint) {
        reply({
          'requestId': id,
          'status': 'failed',
          'error': 'requestId conflict',
        });
        return;
      }
      reply(_states[id]!);
      if (_states[id]!['status'] == 'accepted') {
        _listeners.putIfAbsent(id, () => []).add(reply);
      }
      return;
    }
    _fingerprints[id] = fingerprint;
    _listeners[id] = [reply];
    try {
      final manifest = KoiTemplateManifest.fromJson(
        message['manifest'] as Map<String, dynamic>,
      );
      if (manifest.bindingErrors.isNotEmpty) {
        send('failed', error: manifest.bindingErrors.join('\n'));
        return;
      }
      final options = message['options'] as Map<String, dynamic>? ?? {};
      final copies = options['copies'] as int? ?? 1;
      final protocol = options['protocol'] as String?;
      send('accepted');
      final result = await submit(
        KoiPrintRequest(
          jobId: id,
          documents: [manifest.document],
          data: manifest.mockData,
          options: KoiPrintOptions(
            copies: copies,
            executionTimeout: Duration(
              milliseconds: options['executionTimeoutMs'] as int? ?? 120000,
            ),
            paperSize: options['paperSize'] == null
                ? null
                : KoiPaperSize(
                    widthMm: (options['paperSize'] as Map)['widthMm'] as int,
                    widthDots:
                        (options['paperSize'] as Map)['widthDots'] as int,
                    dpi: (options['paperSize'] as Map)['dpi'] as int,
                  ),
            qrEncoding: options['qrEncoding'] == null
                ? null
                : KoiQrEncoding.values.byName(options['qrEncoding'] as String),
            qrStrategy: options['qrStrategy'] == null
                ? null
                : KoiQrRenderStrategy.values.byName(
                    options['qrStrategy'] as String,
                  ),
            cutBehavior: options['cutBehavior'] == null
                ? null
                : KoiCutBehavior.values.byName(
                    options['cutBehavior'] as String,
                  ),
            protocol: protocol == null
                ? null
                : KoiCommandProtocol.values.byName(protocol),
          ),
        ),
      );
      send(
        result.status,
        error: result is KoiPrintFailure ? result.error : null,
        bytesSent: result.bytesSent,
        mayHavePrinted: result.mayHavePrinted,
        diagnostics: result.diagnostics,
      );
    } on Object catch (error) {
      send('failed', error: error.toString());
    }
  }
}

Object? _canonical(Object? value) => switch (value) {
  Map() => {
    for (final key in (value.keys.cast<String>().toList()..sort()))
      key: _canonical(value[key]),
  },
  List() => value.map(_canonical).toList(),
  _ => value,
};
