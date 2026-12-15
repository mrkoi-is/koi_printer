import 'dart:async';
import 'dart:math';

// A caller may keep the input map or the decoded reply list. Both the
// persisted version and the compare-and-swap snapshot must remain immutable.
Map<String, dynamic> _freezeMap(Map<dynamic, dynamic> value) =>
    Map<String, dynamic>.unmodifiable(
      {
        for (final entry in value.entries)
          entry.key as String: _freeze(entry.value),
      },
    );

Object? _freeze(Object? value) => switch (value) {
  Map() => _freezeMap(value),
  List() => List<dynamic>.unmodifiable(value.map(_freeze)),
  _ => value,
};

/// Persisted request identity and the most recent WebSocket receipt.
class KoiRemoteReceipt {
  /// Creates a reservation or a saved update of that reservation.
  KoiRemoteReceipt({
    required this.requestId,
    required this.fingerprint,
    required this.reservedAt,
    required this.expiresAt,
    required Map<String, dynamic> response,
    this.capacityBytes = 0,
  }) : response = _freezeMap(response);

  /// Decodes a previously saved reservation.
  factory KoiRemoteReceipt.fromJson(Map<String, dynamic> json) =>
      KoiRemoteReceipt(
        requestId: json['requestId'] as String,
        fingerprint: json['fingerprint'] as String,
        reservedAt: DateTime.parse(json['reservedAt'] as String).toUtc(),
        expiresAt: DateTime.parse(json['expiresAt'] as String).toUtc(),
        response: (json['response'] as Map).cast<String, dynamic>(),
      );

  /// Space requested before native transmission for the terminal record.
  final int capacityBytes;

  /// Original request identifier supplied by the caller.
  final String requestId;

  /// Canonical digest of the original manifest and options.
  final String fingerprint;

  /// Identifies the generation of this reservation.
  final DateTime reservedAt;

  /// End of the retention window after a terminal receipt is saved.
  final DateTime expiresAt;

  /// Latest receipt fields, excluding template contents and print bytes.
  final Map<String, dynamic> response;

  /// True until the original job has saved a terminal result.
  bool get isUnresolved => response['status'] == 'accepted';

  /// Keep an uncertain outcome until the operator checks the paper.
  bool get needsReview =>
      response['phase'] == 'unknown' &&
      response['mayHavePrinted'] == true &&
      response['reviewed'] != true;

  /// Drop expired diagnostic data without releasing an uncertain job ID.
  KoiRemoteReceipt compact(DateTime time) {
    if (!needsReview ||
        expiresAt.isAfter(time) ||
        response['replies'] == null) {
      return this;
    }
    return KoiRemoteReceipt(
      requestId: requestId,
      fingerprint: fingerprint,
      reservedAt: reservedAt,
      expiresAt: expiresAt,
      response: Map.of(response)
        ..remove('replies')
        ..remove('commands')
        ..remove('replyDigest')
        ..remove('synced'),
    );
  }

  /// Validate an explicit operator decision or verified editor copy.
  KoiRemoteReceipt acknowledge(bool review, Object? digest, DateTime now) {
    if (review && response['reviewed'] == true) return this;
    if (review
        ? !needsReview && !isUnresolved
        : digest == null || digest != response['replyDigest']) {
      throw StateError('Receipt acknowledgement mismatch');
    }
    if (!review && response['synced'] == true) return this;
    final end = review
        ? expiresAt
        : DateTime.parse(response['normalExpiry'] as String).toUtc();
    return KoiRemoteReceipt(
      requestId: requestId,
      fingerprint: fingerprint,
      reservedAt: reservedAt,
      expiresAt: end,
      response: {
        ...response,
        'expiresAt': end.toIso8601String(),
        if (review) ...{
          'status': 'unknown',
          'phase': 'unknown',
          'reviewed': true,
          'mayHavePrinted': true,
          'reviewedAt': now.toIso8601String(),
        } else
          'synced': true,
      },
    );
  }

  /// Unresolved jobs remain reserved because their paper output is unknown.
  bool isRetainedAt(DateTime time) =>
      isUnresolved || needsReview || expiresAt.isAfter(time);

  /// Encodes the reservation for the receiver's private storage.
  Map<String, dynamic> toJson() => {
    'requestId': requestId,
    'fingerprint': fingerprint,
    'reservedAt': reservedAt.toIso8601String(),
    'expiresAt': expiresAt.toIso8601String(),
    'response': response,
  };

  /// Checks that a storage update still addresses the original reservation.
  bool isSameReservation(KoiRemoteReceipt other) =>
      requestId == other.requestId &&
      fingerprint == other.fingerprint &&
      reservedAt == other.reservedAt;
}

/// Atomic, receiver-scoped store for remote job receipts.
abstract interface class KoiRemoteReceiptStore {
  /// Stable receiver identifier. Native durable stores persist this value.
  String get receiverId;

  /// Looks up an unresolved request or an unexpired terminal receipt.
  FutureOr<KoiRemoteReceipt?> find(String requestId, DateTime now);

  /// Persists a new request or returns the existing reservation atomically.
  FutureOr<({KoiRemoteReceipt receipt, bool created})> reserve(
    KoiRemoteReceipt candidate,
  );

  /// Updates a pending reservation. Reject a stale generation or a late
  /// update to a terminal receipt.
  FutureOr<void> save(KoiRemoteReceipt receipt);
}

/// Atomic compare-and-set for post-transfer acknowledgements.
abstract interface class KoiReceiptMaintenance
    implements KoiRemoteReceiptStore {
  /// Only update the exact receipt returned by the preceding lookup.
  FutureOr<void> replaceReceipt(
    KoiRemoteReceipt before,
    KoiRemoteReceipt after,
  );
}

/// In-memory store for embedded controllers that do not need crash recovery.
class KoiRemoteMemoryReceiptStore
    implements KoiRemoteReceiptStore, KoiReceiptMaintenance {
  /// Creates a session-scoped store.
  KoiRemoteMemoryReceiptStore({String? receiverId})
    : receiverId = receiverId ?? koiNewRemoteReceiverId();

  @override
  final String receiverId;
  final _records = <String, KoiRemoteReceipt>{};

  @override
  KoiRemoteReceipt? find(String requestId, DateTime now) {
    final saved = _records[requestId]?.compact(now);
    if (saved != null) _records[requestId] = saved;
    return saved != null && saved.isRetainedAt(now) ? saved : null;
  }

  @override
  ({KoiRemoteReceipt receipt, bool created}) reserve(
    KoiRemoteReceipt candidate,
  ) {
    _records.updateAll((_, r) => r.compact(candidate.reservedAt));
    _records.removeWhere(
      (_, receipt) => !receipt.isRetainedAt(candidate.reservedAt),
    );
    final existing = _records[candidate.requestId];
    if (existing != null) return (receipt: existing, created: false);
    _records[candidate.requestId] = candidate;
    return (receipt: candidate, created: true);
  }

  @override
  void replaceReceipt(KoiRemoteReceipt before, KoiRemoteReceipt after) {
    if (!identical(_records[before.requestId], before) ||
        !before.isSameReservation(after)) {
      throw StateError('Stale receipt');
    }
    _records[before.requestId] = after;
  }

  @override
  void save(KoiRemoteReceipt receipt) {
    final existing = _records[receipt.requestId];
    if (existing == null ||
        !existing.isUnresolved ||
        !existing.isSameReservation(receipt)) {
      throw StateError('Receipt reservation no longer exists');
    }
    _records[receipt.requestId] = receipt;
  }
}

/// Generates a receiver identity independent of its LAN address and port.
String koiNewRemoteReceiverId() {
  final random = Random.secure();
  return List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}
