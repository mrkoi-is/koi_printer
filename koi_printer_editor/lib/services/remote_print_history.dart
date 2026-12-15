import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/services/remote_print_lock.dart'
    if (dart.library.js_interop) 'package:koi_printer_editor/services/remote_print_lock_web.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef PendingRemoteJob = ({String id, String address, String? receiverId});

/// Serializes the foreground job and durable offline history across dialogs.
/// Only the dialog holding the same request ID can update or clear its scope.
abstract final class RemotePrintHistory {
  static const _addressKey = 'koi_last_remote_ip';
  static const _pendingKey = 'koi_v2_pending_remote_job';
  static const _scopeKey = 'koi_v2_pending_remote_scope';
  static Completer<void>? _tail;
  static const _backlog = 'koi_v2_lookup_';
  static const _copy = 'koi_v2_copy_';
  static const _reserve = 'koi_v2_reserve';
  static String _key(String receiver, String id) =>
      '$_copy${base64Url.encode(utf8.encode(jsonEncode([receiver, id])))}';

  /// Move a pending lookup out of the foreground without losing its identity.
  static Future<void> defer(PendingRemoteJob job) => _locked((prefs) async {
    if (_pending(prefs) != job) throw StateError('待核对作业已变更');
    if (!await prefs.setString(
      '$_backlog${job.id}',
      jsonEncode({
        'id': job.id,
        'address': job.address,
        'receiver': job.receiverId,
      }),
    )) {
      throw StateError('无法保留查询凭据');
    }
    await _remove(prefs, job.id);
  });

  static Future<List<PendingRemoteJob>> deferred({
    void Function()? onDamaged,
  }) => _locked((prefs) {
    final jobs = <PendingRemoteJob>[];
    for (final key in prefs.getKeys().where((k) => k.startsWith(_backlog))) {
      try {
        final job = _decodeJob(prefs.getString(key)!);
        if (key != '$_backlog${job.id}' ||
            job.id.isEmpty ||
            job.address.isEmpty) {
          throw const FormatException('查单凭据身份不符');
        }
        jobs.add(job);
      } on Object catch (error) {
        if (onDamaged == null ||
            (error is! FormatException && error is! TypeError)) {
          rethrow;
        }
        onDamaged();
      }
    }
    return jobs;
  });

  static PendingRemoteJob _decodeJob(String value) {
    final item = jsonDecode(value) as Map;
    return (
      id: item['id'] as String,
      address: item['address'] as String,
      receiverId: item['receiver'] as String?,
    );
  }

  static Future<void> restore(PendingRemoteJob job) => _locked((prefs) async {
    final key = '$_backlog${job.id}';
    if (_pending(prefs) != null || _decodeJob(prefs.getString(key)!) != job) {
      throw StateError('待核对作业已变更');
    }
    await _saveScope(prefs, job);
    if (!await prefs.setString(_pendingKey, job.id)) throw StateError('查单恢复失败');
    await prefs.remove(key);
  });

  /// Acknowledge only a verified local copy. Failed writes leave the lookup.
  static Future<void> cache(
    Map<String, dynamic> receipt, {
    Duration retention = const Duration(days: 30),
    DateTime? now,
  }) => _locked((prefs) async {
    if (retention <= Duration.zero ||
        receipt['protocolVersion'] != 2 ||
        receipt['status'] == 'accepted') {
      throw const FormatException('无效的终态回执');
    }
    final id = receipt['requestId'] as String;
    final receiver = receipt['receiverId'] as String;
    final job = _pending(prefs);
    if (job?.id != id || job?.receiverId != receiver) {
      throw StateError('回执身份不符');
    }
    koiDecodeReplies(receipt);
    final key = _key(receiver, id);
    final at = (now ?? DateTime.now()).toUtc();
    var expiry = at.add(retention).toIso8601String();
    // A reused job ID must not inherit the previous generation's expiry.
    // Only a validated copy may inherit a deadline.
    if (prefs.containsKey(key)) {
      try {
        final prior = _verifiedCopy(prefs, key);
        final old = prior['localExpiry'] as String;
        if (prior['generation'] == receipt['generation'] &&
            DateTime.parse(old).isAfter(at)) {
          expiry = old;
        }
      } on FormatException {
        // Replace the broken copy with the receiver's verified response.
      }
    }
    final value = jsonEncode({...receipt, 'localExpiry': expiry});
    if (!await prefs.setString(key, value)) throw StateError('本地回包空间不足');
    await prefs.reload();
    if (prefs.getString(key) != value) throw StateError('本地副本校验失败');
  });

  static Map<String, dynamic> _verifiedCopy(
    SharedPreferences prefs,
    String key,
  ) {
    try {
      final item = jsonDecode(prefs.getString(key)!) as Map<String, dynamic>;
      if (item['protocolVersion'] != 2 ||
          item['status'] == 'accepted' ||
          key !=
              _key(item['receiverId'] as String, item['requestId'] as String)) {
        throw const FormatException('回包副本身份不符');
      }
      DateTime.parse(item['localExpiry'] as String);
      koiDecodeReplies(item);
      return item;
    } on Object catch (error) {
      if (error is! TypeError) rethrow;
      throw const FormatException('本地回包字段损坏');
    }
  }

  /// Keep corrupt copies for diagnosis, isolating them only when the caller
  /// can surface a warning. Strict callers still get the original failure.
  static Future<List<Map<String, dynamic>>> offline({
    DateTime? now,
    void Function()? onDamaged,
  }) => _locked((prefs) async {
    final results = <Map<String, dynamic>>[];
    for (final key
        in prefs.getKeys().where((key) => key.startsWith(_copy)).toList()) {
      late final Map<String, dynamic> item;
      try {
        item = _verifiedCopy(prefs, key);
      } on FormatException {
        if (onDamaged == null) rethrow;
        onDamaged();
        continue;
      }
      if (!DateTime.parse(item['localExpiry'] as String)
          .isAfter(now ?? DateTime.now())) {
        if (!await prefs.remove(key)) await prefs.reload();
        continue;
      }
      results.add(item);
    }
    return results;
  });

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
        try {
          return await action(prefs);
        } on Object {
          // The plugin mutates its in-memory cache before the disk write.
          // Never show a failed or quota-rejected copy as synchronized.
          await prefs.reload();
          rethrow;
        }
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
    if (query) {
      try {
        await prefs.setString(_addressKey, address);
      } on Object {
        // An existing lookup does not need space for a new address.
      }
      return;
    }
    Future<void> reserve() async {
      await prefs.setString(_addressKey, address);
      if (stopped()) return;
      if (!await prefs.setString(_pendingKey, job.id)) {
        throw StateError('未能保存请求 ID，已停止发送');
      }
      if (!stopped()) await _saveScope(prefs, job);
    }

    try {
      try {
        await reserve();
      } on Object {
        if (prefs.getString(_reserve) == null ||
            !await prefs.remove(_reserve)) {
          rethrow;
        }
        if (!stopped()) await reserve();
      }
      if (!stopped() && prefs.getString(_reserve) == null) {
        try {
          await prefs.setString(_reserve, ' ' * 8192);
        } on Object {
          // The minimal lookup was already saved. Refill on a later job.
        }
      }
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
