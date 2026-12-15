import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:koi_printer/koi_native_program.dart';
import 'package:koi_printer/src/service/koi_compatibility.dart';
import 'package:koi_printer/src/service/koi_print_request.dart';
import 'package:koi_printer/src/service/koi_remote_receipt_store.dart';
import 'package:koi_printer/src/template/koi_template_manifest.dart';
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart'
    show koiReplyFramingForNativeRequest;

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
    this.compatibility = KoiCompatibilityMode.compatible,
    this.retention = const Duration(days: 30),
    this.syncGrace = const Duration(days: 7),
    DateTime Function()? clock,
  }) : _store = receiptStore ?? KoiRemoteMemoryReceiptStore(),
       _clock = clock ?? DateTime.now {
    if (syncGrace.isNegative) throw ArgumentError.value(syncGrace);
    if (retention <= Duration.zero) {
      throw ArgumentError.value(retention, 'retention', 'must be positive');
    }
  }

  /// Validates and snapshots the request before scheduling transmission.
  final Future<KoiPrintResult> Function(KoiPrintRequest) submit;

  /// Cancels the matching job and disconnects an active partial transfer.
  final Future<void> Function(String) cancel;

  /// Local minimum policy. Sender settings cannot weaken it.
  final KoiCompatibilityMode compatibility;

  /// Optional identifier of the original printer or printer profile.
  final String? targetId;

  /// Time that terminal receipts remain available for lookup and deduplication.
  final Duration retention;

  /// Additional time for unsynchronized reply data, counted exactly once.
  final Duration syncGrace;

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
    if (message['protocolVersion'] != 2) {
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
    if (type == 'capabilities') {
      reply({
        'protocolVersion': 2,
        'receiverId': receiverId,
        'requestId': id,
        'type': type,
        'nativeReplies': true,
        'strict': compatibility == KoiCompatibilityMode.strict,
        'targetId': ?targetId,
      });
      return;
    }
    if (type == 'synced' || type == 'reviewed') {
      final store = _store;
      try {
        if (expectedReceiver != receiverId ||
            store is! KoiReceiptMaintenance ||
            _active.containsKey(id) ||
            _admissions.containsKey(id) ||
            _unsaved.containsKey(id)) {
          throw StateError('Receipt is not available for update');
        }
        final saved = await _store.find(id, _now);
        if (saved == null ||
            saved.response['generation'] != message['generation'] ||
            message['generation'] == null) {
          throw StateError('Stale receipt');
        }
        final updated = saved.acknowledge(
          type == 'reviewed',
          message['replyDigest'],
          _now,
        );
        if (!identical(saved, updated)) {
          await store.replaceReceipt(saved, updated);
        }
        reply(updated.response);
      } on Object catch (error) {
        reply(
          _state(
            id,
            'unknown',
            'unknown',
            error: error.toString(),
            mayHavePrinted: true,
          ),
        );
      }
      return;
    }
    if (type == 'status' || type == 'cancel') {
      await _query(id, reply, cancelJob: type == 'cancel');
      return;
    }
    if (type != 'print' && type != 'printStrict') {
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
      // Older receivers reject unknown operations instead of silently
      // accepting a strict job with a compatibility option they ignore.
      if (message['type'] == 'printStrict') 'strict': true,
      if (message.containsKey('program'))
        'program': _canonical(message['program']),
      'manifest': _canonical(message['manifest']),
      'options': _canonical(message['options']),
    };
    final fingerprint = sha256
        .convert(utf8.encode(jsonEncode(payload)))
        .toString();
    late final KoiRemoteReceipt candidate;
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
      var capacity = 0;
      if (payload.containsKey('program')) {
        final program = KoiNativeProgram.fromJson(payload['program']);
        if (payload['manifest'] != null) throw const FormatException('作业类型冲突');
        capacity = 8192 + program.steps.length * 2048;
        // An oversized or malformed frame stops this job immediately.
        // Reserve the largest possible *single* extra diagnostic prefix.
        var extra = 0;
        for (final exchange in program.exchanges) {
          if (exchange.owners.isEmpty) continue;
          final request = program.steps[exchange.owners.first].request;
          final frame = koiReplyFramingForNativeRequest(request);
          final max = exchange.owners.length > 1
              ? 2 * 1024 * 1024
              : frame?.maxBytes ?? 2 * 1024 * 1024;
          capacity += 4 * ((max + 2) ~/ 3);
          extra = math.max(extra, 2 * 1024 * 1024 - max);
        }
        capacity += 4 * ((extra + 2) ~/ 3);
      }
      candidate = _newReceipt(id, fingerprint, capacity);
      final reserve = _store.reserve(candidate);
      reservation =
          reserve is Future<({KoiRemoteReceipt receipt, bool created})>
          ? await reserve
          : reserve;
    } on FormatException catch (error) {
      _finishAdmission(id, admission);
      reply(_state(id, 'failed', 'rejected', error: error.message));
      return;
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
        final request = _decodeRequest(id, payload, progress, compatibility);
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
          replies: result.replies,
          program: request.program,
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
    final expiry = original.expiresAt;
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

  KoiRemoteReceipt _newReceipt(String id, String fingerprint, int capacity) {
    final now = _now;
    final until = now.add(retention);
    return KoiRemoteReceipt(
      requestId: id,
      fingerprint: fingerprint,
      reservedAt: now,
      capacityBytes: capacity,
      expiresAt: until,
      response: {
        'generation': koiNewRemoteReceiverId(),
        ..._state(id, 'accepted', 'accepted', expiresAt: until),
      },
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
    List<KoiDeviceReply> replies = const [],
    KoiNativeProgram? program,
    bool terminal = false,
  }) {
    final normal = terminal ? _now.add(retention) : original.expiresAt;
    final expiry = replies.isEmpty ? normal : normal.add(syncGrace);
    final commands = program == null
        ? null
        : _commandProgress(program, replies, phase, bytesSent);
    final context = commands == null || replies.isEmpty
        ? null
        : _contextDigest(original.response['generation'], commands);
    final frames = [
      for (final r in replies)
        {
          'context': ?context,
          'step': r.step,
          'batch': r.batch,
          'session': r.sessionId,
          'integrity': r.integrity.name,
          'strict': r.strict,
          if (r.truncated) 'truncated': true,
          'rejected': r.rejected,
          'diagnostic': r.diagnostic,
          'length': r.rawBytes.length,
          'sha256': sha256.convert(r.rawBytes).toString(),
          'bytes': base64Encode(r.rawBytes),
        },
    ];
    return KoiRemoteReceipt(
      requestId: original.requestId,
      fingerprint: original.fingerprint,
      reservedAt: original.reservedAt,
      expiresAt: expiry,
      response: {
        'generation': original.response['generation'],
        'commands': ?commands,
        if (frames.isNotEmpty) ...{
          'replies': frames,
          'replyDigest': koiReplyDigest(receiverId, original.requestId, frames),
          'synced': false,
          'normalExpiry': normal.toIso8601String(),
        },
        ..._state(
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
      },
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
    'protocolVersion': 2,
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
  KoiCompatibilityMode minimum,
) {
  if (message.containsKey('program') && message['manifest'] != null) {
    throw const FormatException('Mixed native and template job');
  }
  final program = message.containsKey('program')
      ? KoiNativeProgram.fromJson(message['program'])
      : null;
  final manifest = program != null
      ? null
      : KoiTemplateManifest.fromJson(
          message['manifest'] as Map<String, dynamic>,
        );
  if (manifest != null && manifest.bindingErrors.isNotEmpty) {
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
    program: program,
    documents: [if (manifest != null) manifest.document],
    data: manifest?.mockData ?? const {},
    expectedProfileId: options['expectedProfileId'] as String?,
    onTransferProgress: progress,
    options: KoiPrintOptions(
      compatibility: message['strict'] == true
          ? KoiCompatibilityMode.strict
          : minimum,
      previewDifferencesConfirmed:
          options['previewDifferencesConfirmed'] == true,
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

// A completed transfer is not confirmation that paper was produced.
// For an in-label query the owner index is not a write boundary.
List<Map<String, dynamic>> _commandProgress(
  KoiNativeProgram program,
  List<KoiDeviceReply> replies,
  String phase,
  int bytesSent,
) {
  final split =
      program.framing != null && program.framing != KoiSgdFraming.batch;
  final ends = <int>[];
  if (split) {
    var offset = 0;
    for (final transfer in program.exchanges) {
      offset += transfer.bytes.length;
      ends.add(offset);
    }
  }
  final captures = {for (final r in replies) r.step: r};
  final stop = split && replies.lastOrNull?.rejected == true
      ? replies.last.step
      : null;
  String status(int i, bool expects) {
    final frame = captures[i];
    if (frame != null) {
      return frame.rejected
          ? 'diagnostic'
          : frame.diagnostic == null
          ? 'received'
          : 'unverified';
    }
    if (expects && captures[null]?.batch == true) return 'batch';
    if ((stop != null && i > stop) || (bytesSent == 0 && phase == 'rejected')) {
      return 'notSent';
    }
    if (phase == 'deviceConfirmed' ||
        phase == 'transferred' ||
        (split && bytesSent >= ends[i]) ||
        (!split && bytesSent >= program.bytes.length)) {
      return expects ? 'missing' : 'transferred';
    }
    if (split && i > 0 && bytesSent < ends[i - 1]) return 'notSent';
    return 'unknown';
  }

  return [
    for (final (i, step) in program.steps.indexed)
      {
        'id': step.command.id,
        'expectsReply': step.request.reply != null,
        'execution': status(i, step.request.reply != null),
      },
  ];
}

String _contextDigest(Object? generation, List<dynamic> commands) => sha256
    .convert(utf8.encode(jsonEncode([generation, _canonical(commands)])))
    .toString();

Object? _canonical(Object? value) => switch (value) {
  Map() => {
    for (final key in (value.keys.cast<String>().toList()..sort()))
      key: _canonical(value[key]),
  },
  List() => value.map(_canonical).toList(),
  _ => value,
};

/// Digest scoped to the receiver and request, independent of JSON key order.
String koiReplyDigest(String receiver, String job, List<dynamic> frames) =>
    sha256
        .convert(utf8.encode(jsonEncode([receiver, job, _canonical(frames)])))
        .toString();

/// Checks every byte and its attribution before caching or showing a result.
List<KoiDeviceReply> koiDecodeReplies(Map<String, dynamic> receipt) {
  try {
    return _decodeFrames(receipt);
  } on Object catch (error) {
    // Normalize invalid JSON casts and enum names only at the wire boundary.
    if (error is! TypeError && error is! ArgumentError) rethrow;
    throw const FormatException('无效回包字段');
  }
}

List<KoiDeviceReply> _decodeFrames(Map<String, dynamic> receipt) {
  final frames = receipt['replies'];
  final commands = (receipt['commands'] as List?) ?? const [];
  final expected = <int, String>{};
  final progress = commands.any((c) => c is Map && c.containsKey('execution'));
  for (final (index, step) in commands.indexed) {
    if (step is! Map<String, dynamic> ||
        step['id'] is! String ||
        step['expectsReply'] is! bool) {
      throw const FormatException('回包的指令元数据不完整');
    }
    if (!progress) continue;
    final execution = step['execution'];
    if (const {
      'diagnostic',
      'received',
      'unverified',
      'batch',
    }.contains(execution)) {
      if (step['expectsReply'] != true) {
        throw const FormatException('向无回包指令分配了数据');
      }
      expected[index] = execution as String;
    } else if (!const {
          'missing',
          'transferred',
          'notSent',
          'unknown',
        }.contains(execution) ||
        (execution == 'missing' && step['expectsReply'] != true) ||
        (execution == 'transferred' && step['expectsReply'] == true)) {
      throw const FormatException('回包执行状态不符');
    }
  }
  if (frames == null &&
      !receipt.containsKey('replyDigest') &&
      expected.isEmpty) {
    return const [];
  }
  final id = receipt['requestId'] as String;
  if (frames is! List ||
      frames.isEmpty ||
      receipt['replyDigest'] !=
          koiReplyDigest(receipt['receiverId'] as String, id, frames)) {
    throw const FormatException('回包归属或摘要不符');
  }
  final context = _contextDigest(receipt['generation'], commands);
  var last = -1;
  int? session;
  final decoded = frames
      .map((item) {
        final f = item as Map;
        final bytes = base64Decode(f['bytes'] as String);
        final step = f['step'] as int?;
        final batch = f['batch'] as bool;
        if (((progress || f.containsKey('context')) &&
                f['context'] != context) ||
            (f.containsKey('truncated') && f['truncated'] is! bool) ||
            bytes.length != f['length'] ||
            sha256.convert(bytes).toString() != f['sha256'] ||
            (batch
                ? step != null ||
                      frames.length != 1 ||
                      commands
                              .where(
                                (c) => c is Map && c['expectsReply'] == true,
                              )
                              .length <
                          2
                : step == null ||
                      step < 0 ||
                      step >= commands.length ||
                      step <= last ||
                      (commands[step] as Map)['expectsReply'] != true)) {
          throw const FormatException('无效的逐指令回包');
        }
        if (step != null) last = step;
        final reply = KoiDeviceReply(
          bytes,
          jobId: id,
          step: step,
          batch: batch,
          sessionId: f['session'] as int,
          strict: f['strict'] as bool,
          truncated: f['truncated'] == true,
          integrity: KoiReplyIntegrity.values.byName(f['integrity'] as String),
        );
        session ??= reply.sessionId;
        if (session != reply.sessionId ||
            (reply.truncated && reply.integrity != KoiReplyIntegrity.invalid)) {
          throw const FormatException('回包会话或截断标记不符');
        }
        if (progress) {
          if (batch) {
            if (expected.length !=
                    commands
                        .where((c) => (c as Map)['expectsReply'] == true)
                        .length ||
                expected.values.any((v) => v != 'batch')) {
              throw const FormatException('整批回包归属不符');
            }
            expected.clear();
          } else {
            final state = reply.rejected
                ? 'diagnostic'
                : reply.diagnostic == null
                ? 'received'
                : 'unverified';
            if (expected.remove(step) != state) {
              throw const FormatException('指令回包与执行状态不符');
            }
          }
        }
        if (reply.rejected != f['rejected'] ||
            reply.diagnostic != f['diagnostic']) {
          throw const FormatException('回包校验结果不一致');
        }
        return reply;
      })
      .toList(growable: false);
  if (expected.isNotEmpty) throw const FormatException('缺少已记录的回包');
  return decoded;
}
