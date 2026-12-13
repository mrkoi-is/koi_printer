import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:koi_printer/src/service/koi_print_request.dart';
import 'package:koi_printer/src/service/koi_remote_receipt_store.dart';
import 'package:koi_printer/src/template/koi_template_manifest.dart';
import 'package:koi_printer_command/koi_printer_command.dart';

/// Sends one receipt to a connected client.
typedef KoiRemoteReply = void Function(Map<String, dynamic> response);

/// Request deduplication and explicit transfer acknowledgements for a receiver.
class KoiRemotePrintController {
  /// Uses an in-memory store unless a durable receiver store is supplied.
  KoiRemotePrintController({
    required this.submit,
    required this.cancel,
    KoiRemoteReceiptStore? receiptStore,
    this.targetId,
    this.retention = const Duration(days: 7),
    DateTime Function()? clock,
  }) : _store = receiptStore ?? KoiRemoteMemoryReceiptStore(),
       _clock = clock ?? DateTime.now {
    if (retention <= Duration.zero) {
      throw ArgumentError.value(retention, 'retention', 'must be positive');
    }
  }

  /// Validates and snapshots the request before scheduling transmission.
  final Future<KoiPrintResult> Function(KoiPrintRequest) submit;

  /// Cancels the matching job and disconnects an active partial transfer.
  final Future<void> Function(String) cancel;

  /// Optional identifier of the original printer or printer profile.
  final String? targetId;

  /// Time that terminal receipts remain available for lookup and deduplication.
  final Duration retention;

  /// Durable stores preserve this identity across server address changes.
  String get receiverId => _store.receiverId;

  final KoiRemoteReceiptStore _store;
  final DateTime Function() _clock;
  final _active = <String, KoiRemoteReceipt>{};
  final _unsaved = <String, _UnsavedTerminal>{};
  final _admissions = <String, _PendingAdmission>{};
  final _listeners = <String, Set<KoiRemoteReply>>{};

  DateTime get _now => _clock().toUtc();

  /// Removes a disconnected socket's reply callback from active jobs.
  void detach(KoiRemoteReply reply) {
    for (final listeners in _listeners.values) {
      listeners.remove(reply);
    }
    _listeners.removeWhere((_, listeners) => listeners.isEmpty);
  }

  /// Processes a versioned print, status, or cancellation message.
  Future<void> handle(
    Map<String, dynamic> message,
    KoiRemoteReply reply,
  ) async {
    final id = message['requestId'];
    if (id is! String || id.isEmpty) {
      reply(_state(null, 'failed', 'rejected', error: 'Missing requestId'));
      return;
    }
    if (message['protocolVersion'] != 1) {
      reply(
        _state(id, 'failed', 'rejected', error: 'Unsupported protocolVersion'),
      );
      return;
    }
    final type = message['type'];
    final expectedReceiver = message['receiverId'];
    if (expectedReceiver != null && expectedReceiver != receiverId) {
      reply(
        _state(
          id,
          'unknown',
          'unknown',
          error: 'Receiver identity mismatch',
          mayHavePrinted: true,
        ),
      );
      return;
    }
    if (type == 'status' || type == 'cancel') {
      await _query(id, reply, cancelJob: type == 'cancel');
      return;
    }
    if (type != 'print') {
      reply(
        _state(id, 'failed', 'rejected', error: 'Unsupported request type'),
      );
      return;
    }
    await _print(id, message, reply);
  }

  Future<void> _query(
    String id,
    KoiRemoteReply reply, {
    required bool cancelJob,
  }) async {
    if (_admissions[id] case final admission?) {
      if (cancelJob) admission.cancelRequested = true;
      await admission.finished.future;
      await _query(id, reply, cancelJob: false);
      return;
    }
    if (_unsaved[id] case final pending?) {
      reply((await _retryTerminal(pending)).response);
      return;
    }
    KoiRemoteReceipt? receipt;
    try {
      receipt = _active[id];
      if (receipt == null) {
        final lookup = _store.find(id, _now);
        receipt = lookup is Future<KoiRemoteReceipt?> ? await lookup : lookup;
      }
    } on Object {
      reply(
        _state(
          id,
          'unknown',
          'unknown',
          error: 'Receipt storage unavailable',
          mayHavePrinted: true,
        ),
      );
      return;
    }
    if (receipt == null) {
      reply(_state(id, 'unknown', 'unknown', mayHavePrinted: true));
      return;
    }
    if (cancelJob && _active.containsKey(id)) {
      try {
        await cancel(id);
      } on Object catch (error) {
        reply(
          _state(
            id,
            'failed',
            'unknown',
            error: 'Cancellation failed: $error',
            mayHavePrinted: true,
          ),
        );
        return;
      }
      final updated = _active[id];
      if (updated != null) {
        _replyFor(updated, reply);
      } else {
        await _query(id, reply, cancelJob: false);
      }
      return;
    }
    _replyFor(receipt, reply);
  }

  Future<void> _print(
    String id,
    Map<String, dynamic> message,
    KoiRemoteReply reply,
  ) async {
    // A caller can reuse or edit its map while the SQLite reservation awaits.
    // Decode exactly the snapshot whose digest protects this job from replay.
    final payload = <String, dynamic>{
      'manifest': _canonical(message['manifest']),
      'options': _canonical(message['options']),
    };
    final fingerprint = sha256
        .convert(utf8.encode(jsonEncode(payload)))
        .toString();
    final candidate = _newReceipt(id, fingerprint);
    if (_admissions[id] case final pending?) {
      if (pending.fingerprint != fingerprint) {
        _replyConflict(id, reply);
        return;
      }
      await pending.finished.future;
      await _query(id, reply, cancelJob: false);
      return;
    }
    if (_unsaved[id] case final pending?) {
      if (pending.receipt.fingerprint != fingerprint) {
        _replyConflict(id, reply);
      } else {
        reply((await _retryTerminal(pending)).response);
      }
      return;
    }
    final inFlight = _active[id];
    if (inFlight != null) {
      _replyToRetry(inFlight, fingerprint, reply);
      return;
    }
    final admission = _PendingAdmission(fingerprint);
    _admissions[id] = admission;
    ({KoiRemoteReceipt receipt, bool created}) reservation;
    try {
      final reserve = _store.reserve(candidate);
      reservation =
          reserve is Future<({KoiRemoteReceipt receipt, bool created})>
          ? await reserve
          : reserve;
    } on Object {
      _finishAdmission(id, admission);
      // A write error can leave a previous receipt unobservable. Require a
      // later lookup even though this invocation did not schedule a job.
      reply(
        _state(
          id,
          'unknown',
          'unknown',
          error: 'Could not reserve request in receipt storage',
          mayHavePrinted: true,
        ),
      );
      return;
    }
    if (!reservation.created) {
      _finishAdmission(id, admission);
      _replyToRetry(reservation.receipt, fingerprint, reply);
      return;
    }
    _active[id] = candidate;
    _listen(id, reply);

    Future<void>? progressWrite;
    var observedBytes = 0;
    DateTime? lastProgress;
    var completed = false;
    void progress(int bytes) {
      if (completed) return;
      observedBytes = math.max(observedBytes, bytes);
      final now = _now;
      if (lastProgress != null &&
          now.difference(lastProgress!) < const Duration(seconds: 1)) {
        return;
      }
      if (progressWrite != null) return;
      lastProgress = now;
      final update = _update(
        candidate,
        'accepted',
        'transmitting',
        bytesSent: observedBytes,
      );
      _active[id] = update;
      progressWrite = Future<void>.sync(() => _store.save(update))
          .then((_) {
            if (!completed) _broadcast(id, update.response);
          })
          .catchError((Object _) {
            // The reservation already prevents replay after a restart.
          })
          .whenComplete(() => progressWrite = null);
    }

    late KoiRemoteReceipt terminal;
    var accepted = false;
    try {
      if (admission.cancelRequested) {
        terminal = _update(candidate, 'cancelled', 'cancelled', terminal: true);
      } else {
        final request = _decodeRequest(id, payload, progress);
        accepted = true;
        // Schedule before dispatching the ACK so a reentrant cancel cannot
        // run between acknowledgement and admission to the print queue.
        final sending = submit(request);
        _finishAdmission(id, admission);
        _broadcast(id, candidate.response);
        final result = await sending;
        final bytesSent = math.max(result.bytesSent, observedBytes);
        final deviceConfirmed =
            result is KoiPrintSuccess && result.deviceConfirmed;
        final uncertain =
            result is KoiPrintFailure &&
            (result.mayHavePrinted || bytesSent > 0);
        terminal = _update(
          candidate,
          result.status,
          switch (result) {
            KoiPrintSuccess() =>
              deviceConfirmed ? 'deviceConfirmed' : 'transferred',
            KoiPrintFailure() =>
              uncertain
                  ? 'unknown'
                  : result.cancelled
                  ? 'cancelled'
                  : 'rejected',
          },
          error: result is KoiPrintFailure ? result.error : null,
          bytesSent: bytesSent,
          mayHavePrinted: result.mayHavePrinted || uncertain,
          confirmation: result is KoiPrintSuccess
              ? (deviceConfirmed ? 'device' : 'transport')
              : 'none',
          diagnostics: result.diagnostics,
          terminal: true,
        );
      }
    } on Object catch (error) {
      terminal = _update(
        candidate,
        accepted ? 'unknown' : 'failed',
        accepted ? 'unknown' : 'rejected',
        error: error.toString(),
        bytesSent: observedBytes,
        mayHavePrinted: accepted,
        terminal: true,
      );
    }
    completed = true;
    if (progressWrite != null) await progressWrite;
    try {
      final save = _store.save(terminal);
      if (save is Future<void>) await save;
    } on Object {
      final uncertain = _update(
        candidate,
        'unknown',
        'unknown',
        error: 'Could not save terminal receipt',
        bytesSent: terminal.response['bytesSent'] as int,
        mayHavePrinted: accepted,
        terminal: true,
      );
      // Only the durable reservation is available after process loss. While
      // this controller is alive, keep the observed result for a receipt retry.
      _unsaved[id] = _UnsavedTerminal(terminal, uncertain);
      terminal = uncertain;
    }
    _active.remove(id);
    _finishAdmission(id, admission);
    _broadcast(id, terminal.response);
    _listeners.remove(id);
  }

  Future<KoiRemoteReceipt> _retryTerminal(_UnsavedTerminal pending) {
    return pending.saving ??= _saveRecoveredTerminal(pending).whenComplete(
      () => pending.saving = null,
    );
  }

  Future<KoiRemoteReceipt> _saveRecoveredTerminal(
    _UnsavedTerminal pending,
  ) async {
    final original = pending.receipt;
    final expiry = _now.add(retention);
    final recovered = KoiRemoteReceipt(
      requestId: original.requestId,
      fingerprint: original.fingerprint,
      reservedAt: original.reservedAt,
      expiresAt: expiry,
      response: {...original.response, 'expiresAt': expiry.toIso8601String()},
    );
    try {
      await _store.save(recovered);
    } on Object {
      return pending.uncertain;
    }
    _unsaved.remove(original.requestId);
    return recovered;
  }

  KoiRemoteReceipt _newReceipt(String id, String fingerprint) {
    final now = _now;
    final until = now.add(retention);
    return KoiRemoteReceipt(
      requestId: id,
      fingerprint: fingerprint,
      reservedAt: now,
      expiresAt: until,
      response: _state(id, 'accepted', 'accepted', expiresAt: until),
    );
  }

  KoiRemoteReceipt _update(
    KoiRemoteReceipt original,
    String status,
    String phase, {
    String? error,
    int bytesSent = 0,
    bool mayHavePrinted = false,
    String confirmation = 'none',
    List<KoiDiagnostic> diagnostics = const [],
    bool terminal = false,
  }) {
    final expiry = terminal ? _now.add(retention) : original.expiresAt;
    return KoiRemoteReceipt(
      requestId: original.requestId,
      fingerprint: original.fingerprint,
      reservedAt: original.reservedAt,
      expiresAt: expiry,
      response: _state(
        original.requestId,
        status,
        phase,
        error: error,
        bytesSent: bytesSent,
        mayHavePrinted: mayHavePrinted,
        confirmation: confirmation,
        diagnostics: diagnostics,
        expiresAt: expiry,
      ),
    );
  }

  Map<String, dynamic> _state(
    String? id,
    String status,
    String phase, {
    String? error,
    int bytesSent = 0,
    bool mayHavePrinted = false,
    String confirmation = 'none',
    List<KoiDiagnostic> diagnostics = const [],
    DateTime? expiresAt,
  }) => {
    'protocolVersion': 1,
    'requestId': ?id,
    'status': status,
    'phase': phase,
    'confirmationLevel': confirmation,
    'receiverId': receiverId,
    'targetId': ?targetId,
    'bytesSent': bytesSent,
    'mayHavePrinted': mayHavePrinted,
    'expiresAt': ?expiresAt?.toIso8601String(),
    'error': ?error,
    'diagnostics': [
      for (final item in diagnostics)
        {
          'code': item.code,
          'severity': item.isError ? 'error' : 'warning',
          'message': item.message,
          'path': item.path,
          'property': ?item.property,
        },
    ],
  };

  void _replyToRetry(
    KoiRemoteReceipt receipt,
    String fingerprint,
    KoiRemoteReply reply,
  ) {
    if (receipt.fingerprint != fingerprint) {
      _replyConflict(receipt.requestId, reply);
      return;
    }
    _replyFor(receipt, reply);
  }

  void _replyConflict(String id, KoiRemoteReply reply) => reply(
    _state(
      id,
      'failed',
      'unknown',
      error: 'requestId conflict',
      mayHavePrinted: true,
    ),
  );

  void _finishAdmission(String id, _PendingAdmission admission) {
    if (admission.finished.isCompleted) return;
    _admissions.remove(id);
    admission.finished.complete();
  }

  void _replyFor(KoiRemoteReceipt receipt, KoiRemoteReply reply) {
    final id = receipt.requestId;
    if (receipt.response['status'] != 'accepted') {
      reply(receipt.response);
    } else if (_active[id] case final live?) {
      _listen(id, reply);
      reply(live.response);
    } else {
      reply({
        ...receipt.response,
        'status': 'unknown',
        'phase': 'unknown',
        'mayHavePrinted': true,
      });
    }
  }

  void _listen(String id, KoiRemoteReply reply) =>
      _listeners.putIfAbsent(id, () => {}).add(reply);

  void _broadcast(String id, Map<String, dynamic> state) {
    for (final listener in List<KoiRemoteReply>.of(_listeners[id] ?? {})) {
      try {
        listener(state);
      } on Object {
        detach(listener);
      }
    }
  }
}

class _UnsavedTerminal {
  _UnsavedTerminal(this.receipt, this.uncertain);

  final KoiRemoteReceipt receipt;
  final KoiRemoteReceipt uncertain;
  Future<KoiRemoteReceipt>? saving;
}

class _PendingAdmission {
  _PendingAdmission(this.fingerprint);

  final String fingerprint;
  final finished = Completer<void>();
  bool cancelRequested = false;
}

KoiPrintRequest _decodeRequest(
  String id,
  Map<String, dynamic> message,
  void Function(int bytesSent) progress,
) {
  final manifest = KoiTemplateManifest.fromJson(
    message['manifest'] as Map<String, dynamic>,
  );
  if (manifest.bindingErrors.isNotEmpty) {
    throw FormatException(manifest.bindingErrors.join('\n'));
  }
  final options = message['options'] as Map<String, dynamic>? ?? {};
  final protocol = options['protocol'] as String?;
  final paperSize = options['paperSize'] as Map<String, dynamic>?;
  final qrEncoding = options['qrEncoding'] as String?;
  final qrStrategy = options['qrStrategy'] as String?;
  final cutBehavior = options['cutBehavior'] as String?;
  return KoiPrintRequest(
    jobId: id,
    documents: [manifest.document],
    data: manifest.mockData,
    expectedProfileId: options['expectedProfileId'] as String?,
    onTransferProgress: progress,
    options: KoiPrintOptions(
      copies: options['copies'] as int? ?? 1,
      rasterizeLabelChinese: options['rasterizeLabelChinese'] as bool?,
      executionTimeout: Duration(
        milliseconds: options['executionTimeoutMs'] as int? ?? 120000,
      ),
      paperSize: paperSize == null
          ? null
          : KoiPaperSize(
              widthMm: paperSize['widthMm'] as int,
              widthDots: paperSize['widthDots'] as int,
              dpi: paperSize['dpi'] as int,
            ),
      qrEncoding: qrEncoding == null
          ? null
          : KoiQrEncoding.values.byName(qrEncoding),
      qrStrategy: qrStrategy == null
          ? null
          : KoiQrRenderStrategy.values.byName(qrStrategy),
      cutBehavior: cutBehavior == null
          ? null
          : KoiCutBehavior.values.byName(cutBehavior),
      protocol: protocol == null
          ? null
          : KoiCommandProtocol.values.byName(protocol),
    ),
  );
}

Object? _canonical(Object? value) => switch (value) {
  Map() => {
    for (final key in (value.keys.cast<String>().toList()..sort()))
      key: _canonical(value[key]),
  },
  List() => value.map(_canonical).toList(),
  _ => value,
};
