import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:koi_printer_editor/services/remote_print_lock.dart'
    if (dart.library.js_interop) 'package:koi_printer_editor/services/remote_print_lock_web.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef PendingRemoteJob = ({String id, String address, String? receiverId});

/// Serializes the editor's single pending print across overlapping dialogs.
/// Only the dialog holding the same request ID can update or clear its scope.
abstract final class RemotePrintHistory {
  static const _addressKey = 'koi_last_remote_ip';
  static const _pendingKey = 'koi_pending_remote_job';
  static const _scopeKey = 'koi_pending_remote_scope';
  static Completer<void>? _tail;

  static Future<T> _locked<T>(
    FutureOr<T> Function(SharedPreferences) action,
  ) async {
    final previous = _tail;
    final done = _tail = Completer<void>();
    try {
      if (previous != null) await previous.future;
      final prefs = await SharedPreferences.getInstance();
      return await withRemotePrintLock(() async {
        // The plugin cache belongs to this tab. Read the latest pending ID
        // under the same lock as the following compare-and-write.
        if (kIsWeb) await prefs.reload();
        return action(prefs);
      });
    } finally {
      if (identical(_tail, done)) _tail = null;
      done.complete();
    }
  }

  static Future<({String address, PendingRemoteJob? pending})> read() =>
      _locked((prefs) {
        final last = prefs.getString(_addressKey) ?? '';
        final pending = _pending(prefs);
        return (address: pending?.address ?? last, pending: pending);
      });

  static PendingRemoteJob? _pending(SharedPreferences prefs) {
    final id = prefs.getString(_pendingKey);
    if (id == null) return null;
    final raw = prefs.getString(_scopeKey);
    if (raw != null) {
      try {
        final stored = jsonDecode(raw);
        if (stored is Map &&
            stored['requestId'] == id &&
            stored['address'] is String) {
          return (
            id: id,
            address: stored['address'] as String,
            receiverId: stored['receiverId'] as String?,
          );
        }
      } on Object {
        // Older editor versions saved just the ID and last address.
      }
    }
    return (
      id: id,
      address: prefs.getString(_addressKey) ?? '',
      receiverId: null,
    );
  }

  static Future<void> _saveScope(
    SharedPreferences prefs,
    PendingRemoteJob job,
  ) async {
    final saved = await prefs.setString(
      _scopeKey,
      jsonEncode({
        'requestId': job.id,
        'address': job.address,
        'receiverId': ?job.receiverId,
      }),
    );
    if (!saved) throw StateError('未能保存接收端信息');
  }

  static Future<void> prepare({
    required String address,
    required PendingRemoteJob job,
    required bool query,
    required bool Function() stopped,
  }) => _locked((prefs) async {
    if (stopped()) return;
    if (_pending(prefs) != (query ? job : null)) {
      throw StateError('待核对作业已变更，请检查当前请求 ID');
    }
    await prefs.setString(_addressKey, address);
    if (query || stopped()) return;
    try {
      if (!await prefs.setString(_pendingKey, job.id)) {
        throw StateError('未能保存请求 ID，已停止发送');
      }
      if (!stopped()) await _saveScope(prefs, job);
    } on Object {
      await _remove(prefs, job.id);
      rethrow;
    }
    if (stopped()) await _remove(prefs, job.id);
  });

  static Future<void> bindReceiver(PendingRemoteJob job) =>
      _locked((prefs) async {
        final current = _pending(prefs);
        if (current == null || current.id != job.id) return;
        if (current.receiverId == null) {
          await _saveScope(prefs, job);
        } else if (current.receiverId != job.receiverId) {
          // Another tab can bind this ID while both lookups await a reply.
          throw StateError('回执与已记录的接收端身份不符');
        }
      });

  static Future<void> clear(String id) =>
      _locked((prefs) => _remove(prefs, id));

  static Future<void> _remove(SharedPreferences prefs, String id) async {
    if (prefs.getString(_pendingKey) != id) return;
    if (!await prefs.remove(_pendingKey)) {
      throw StateError('未能清除已核对的作业记录');
    }
    await prefs.remove(_scopeKey);
  }
}
