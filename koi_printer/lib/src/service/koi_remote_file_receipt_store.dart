import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:koi_printer/src/service/koi_remote_receipt_store.dart';
import 'package:sqlite3/sqlite3.dart';

/// Durable native receipts. Each open store owns one SQLite connection.
/// Close it after the receiver has stopped and drained its outstanding work.
class KoiRemoteFileReceiptStore
    implements KoiRemoteReceiptStore, KoiReceiptMaintenance {
  KoiRemoteFileReceiptStore._();

  /// Opens a receipt database, creating a new identity only for a fresh file.
  /// Choose a new path for SQLite. Existing JSON journals are never imported.
  static Future<KoiRemoteFileReceiptStore> open(String path) async {
    final file = File(path).absolute;
    await file.parent.create(recursive: true);
    final store = KoiRemoteFileReceiptStore._();
    final replies = ReceivePort();
    final ready = Completer<void>();
    try {
      await Isolate.spawn(
        _serve,
        (file.path, replies.sendPort),
        onExit: replies.sendPort,
        onError: replies.sendPort,
        debugName: 'Koi receipt database',
      );
    } on Object {
      replies.close();
      rethrow;
    }
    replies.listen((message) {
      switch (message) {
        case (final SendPort port, final String id):
          store
            .._port = port
            .._id = id;
          ready.complete();
        case null:
          replies.close();
          final error = StateError('Receipt database worker stopped');
          if (!ready.isCompleted) ready.completeError(error);
          store._failPending(error, StackTrace.current);
          store._stopped.complete();
        case (final Object error, final StackTrace stack):
          if (!ready.isCompleted) {
            ready.completeError(error, stack);
          } else if (store._pending.isNotEmpty) {
            store._pending.removeFirst().completeError(error, stack);
          }
        case List<Object?>(): // Uncaught isolate error, followed by onExit.
          final error = StateError(message.join('\n'));
          if (!ready.isCompleted) ready.completeError(error);
          store._failPending(error, StackTrace.current);
        default:
          // A successful result is wrapped so a missing lookup isn't an exit.
          store._pending.removeFirst().complete((message as (Object?,)).$1);
      }
    });
    await ready.future;
    return store;
  }

  late final SendPort _port;
  late final String _id;
  final _pending = Queue<Completer<Object?>>();
  final _stopped = Completer<void>();
  bool _closing = false;

  @override
  String get receiverId => _id;

  @override
  Future<KoiRemoteReceipt?> find(String requestId, DateTime now) =>
      _run((db) => db.find(requestId, now));

  @override
  Future<({KoiRemoteReceipt receipt, bool created})> reserve(
    KoiRemoteReceipt candidate,
  ) => _run((db) => db.reserve(candidate));

  @override
  Future<void> save(KoiRemoteReceipt receipt) => _run<Null>((db) {
    db.save(receipt);
    return null;
  });

  @override
  Future<void> replaceReceipt(
    KoiRemoteReceipt before,
    KoiRemoteReceipt after,
  ) => _run<Null>((db) {
    db.replaceReceipt(before, after);
    return null;
  });

  /// Drains earlier calls, closes the handle and releases the worker.
  Future<void> close() {
    if (!_closing && !_stopped.isCompleted) {
      _closing = true;
      _port.send(null);
    }
    return _stopped.future;
  }

  Future<T> _run<T>(T Function(_Journal) operation) async {
    if (_closing || _stopped.isCompleted) {
      throw StateError('Receipt database is closed');
    }
    final result = Completer<Object?>();
    _port.send(operation);
    _pending.add(result);
    return (await result.future) as T;
  }

  void _failPending(Object error, StackTrace stack) {
    while (_pending.isNotEmpty) {
      _pending.removeFirst().completeError(error, stack);
    }
  }

  // Lock waits, fsync and JSON encoding all run off the Flutter UI isolate.
  // A single FIFO channel preserves save ordering, including the close marker.
  static Future<void> _serve((String, SendPort) args) async {
    final (path, replies) = args;
    final requests = ReceivePort();
    _Journal? journal;
    try {
      journal = _Journal.open(path);
      replies.send((requests.sendPort, journal.receiverId));
      await for (final Object? request in requests) {
        if (request == null) break;
        try {
          final operation = request as Object? Function(_Journal);
          replies.send((operation(journal),));
        } on Object catch (error, stack) {
          replies.send((error, stack));
        }
      }
    } on Object catch (error, stack) {
      replies.send((error, stack));
    } finally {
      requests.close();
      journal?.db.close();
    }
  }
}

class _Journal {
  _Journal(this.db, this.receiverId);

  static _Journal open(String path) {
    final db = sqlite3.open(path);
    try {
      db
        ..execute('PRAGMA busy_timeout = 5000')
        ..execute('PRAGMA synchronous = FULL');
      return _write(db, () {
        final version = db.select('PRAGMA user_version').single.values.first;
        final legacy =
            version == 1 &&
            db
                    .select('PRAGMA table_info(receipts)')
                    .map((r) => r['name'])
                    .join(',') ==
                'id,fingerprint,reserved,expires,pending,response' &&
            db.select('PRAGMA table_info(receiver)').singleOrNull?['name'] ==
                'id';
        if (legacy) {
          // v1 records are isolated. Never resume a prior print on upgrade.
          db
            ..execute('ALTER TABLE receipts RENAME TO legacy_receipts')
            ..execute('ALTER TABLE receiver RENAME TO legacy_receiver');
        }
        if (legacy ||
            version == 0 &&
                db.select('SELECT 1 FROM sqlite_master LIMIT 1').isEmpty) {
          db
            ..execute('CREATE TABLE receiver (id TEXT PRIMARY KEY NOT NULL)')
            ..execute('INSERT INTO receiver VALUES (?)', [
              koiNewRemoteReceiverId(),
            ])
            ..execute('''
              CREATE TABLE receipts (
                id TEXT PRIMARY KEY NOT NULL,
                fingerprint TEXT NOT NULL,
                reserved INTEGER NOT NULL,
                expires INTEGER NOT NULL,
                pending INTEGER NOT NULL CHECK (pending IN (0, 1, 2)),
                response TEXT NOT NULL
              )
            ''')
            ..execute(
              'CREATE INDEX retention_v2 ON receipts (pending, expires)',
            )
            ..execute(
              'CREATE TABLE reply_space (id TEXT PRIMARY KEY, '
              'capacity BLOB NOT NULL)',
            )
            ..execute('PRAGMA user_version = 2');
        } else if (version != 2) {
          throw const FormatException('Unsupported receipt database');
        }
        final identity =
            db.select('SELECT id FROM receiver').single['id'] as String;
        if (identity.isEmpty) {
          throw const FormatException('Missing receiver ID');
        }
        return _Journal(db, identity);
      });
    } on SqliteException catch (error) {
      db.close();
      if (error.resultCode == 26) {
        throw const FormatException(
          'Not a SQLite receipt database. Choose a new path for old JSON.',
        );
      }
      rethrow;
    } on Object {
      db.close();
      rethrow;
    }
  }

  final Database db;
  final String receiverId;

  static T _write<T>(Database db, T Function() action) {
    db.execute('BEGIN IMMEDIATE');
    try {
      final result = action();
      db.execute('COMMIT');
      return result;
    } on Object {
      if (!db.autocommit) db.execute('ROLLBACK');
      rethrow;
    }
  }

  KoiRemoteReceipt? find(String id, DateTime now) {
    final rows = db.select(
      'SELECT * FROM receipts WHERE id = ? AND (pending <> 0 OR expires > ?)',
      [id, now.microsecondsSinceEpoch],
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    final saved = KoiRemoteReceipt(
      requestId: id,
      fingerprint: row['fingerprint'] as String,
      reservedAt: DateTime.fromMicrosecondsSinceEpoch(
        row['reserved'] as int,
        isUtc: true,
      ),
      expiresAt: DateTime.fromMicrosecondsSinceEpoch(
        row['expires'] as int,
        isUtc: true,
      ),
      response: jsonDecode(row['response'] as String) as Map<String, dynamic>,
    );
    final compact = saved.compact(now);
    if (!identical(saved, compact)) replaceReceipt(saved, compact);
    return compact;
  }

  void replaceReceipt(KoiRemoteReceipt before, KoiRemoteReceipt after) {
    // reserve() can also compact a reviewed record inside its transaction.
    if (db.autocommit) {
      _write(db, () => _replace(before, after));
    } else {
      _replace(before, after);
    }
  }

  void _replace(KoiRemoteReceipt before, KoiRemoteReceipt after) {
    if (!before.isSameReservation(after)) throw StateError('Stale receipt');
    db.execute(
      'UPDATE receipts SET expires=?, pending=?, response=? '
      'WHERE id=? AND fingerprint=? AND reserved=? AND response=?',
      [
        after.expiresAt.microsecondsSinceEpoch,
        if (after.needsReview) 2 else 0,
        jsonEncode(after.response),
        before.requestId,
        before.fingerprint,
        before.reservedAt.microsecondsSinceEpoch,
        jsonEncode(before.response),
      ],
    );
    if (db.updatedRows != 1) throw StateError('Stale receipt');
    if (before.isUnresolved) {
      db.execute('DELETE FROM reply_space WHERE id=?', [before.requestId]);
    }
  }

  ({KoiRemoteReceipt receipt, bool created}) reserve(
    KoiRemoteReceipt candidate,
  ) => _write(db, () {
    final now = candidate.reservedAt.microsecondsSinceEpoch;
    final existing = find(candidate.requestId, candidate.reservedAt);
    if (existing != null) return (receipt: existing, created: false);
    db
      ..execute(
        'UPDATE receipts SET response=json_remove(response, '
        r"'$.replies','$.commands','$.replyDigest','$.synced') "
        'WHERE pending=2 AND expires<=? '
        r"AND json_type(response,'$.replies') IS NOT NULL",
        [now],
      )
      ..execute('DELETE FROM receipts WHERE pending = 0 AND expires <= ?', [
        now,
      ]);
    final recent =
        db.select(
              'SELECT count(*) AS n FROM receipts '
              'WHERE pending = 1 AND expires > ?',
              [now],
            ).single['n']
            as int;
    if (recent >= 4096) {
      throw StateError('Too many recent unresolved print receipts');
    }
    db.execute(
      '''
          INSERT INTO receipts (id, fingerprint, reserved, expires, pending, response)
          VALUES (?, ?, ?, ?, ?, ?)
        ''',
      [
        candidate.requestId,
        candidate.fingerprint,
        now,
        candidate.expiresAt.microsecondsSinceEpoch,
        if (candidate.isUnresolved) 1 else 0,
        jsonEncode(candidate.response),
      ],
    );
    if (candidate.capacityBytes > 0) {
      db.execute('INSERT INTO reply_space VALUES (?, zeroblob(?))', [
        candidate.requestId,
        candidate.capacityBytes,
      ]);
    }
    return (receipt: candidate, created: true);
  });

  // The generation check and the write are one atomic statement. A delayed
  // progress callback must never resurrect a terminal or recycled request.
  void save(KoiRemoteReceipt receipt) {
    if (!receipt.isUnresolved && receipt.response.containsKey('generation')) {
      _write(db, () {
        db.execute('DELETE FROM reply_space WHERE id=?', [receipt.requestId]);
        _save(receipt);
      });
    } else {
      _save(receipt);
    }
  }

  void _save(KoiRemoteReceipt receipt) {
    db.execute(
      '''
      UPDATE receipts SET expires = ?, pending = ?, response = ?
      WHERE id = ? AND fingerprint = ? AND reserved = ? AND pending = 1
    ''',
      [
        receipt.expiresAt.microsecondsSinceEpoch,
        if (receipt.isUnresolved) 1 else if (receipt.needsReview) 2 else 0,
        jsonEncode(receipt.response),
        receipt.requestId,
        receipt.fingerprint,
        receipt.reservedAt.microsecondsSinceEpoch,
      ],
    );
    if (db.updatedRows != 1) {
      throw StateError(
        'Receipt reservation is missing, superseded or terminal',
      );
    }
  }
}
