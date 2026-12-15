// Run this same driver in the original and updated SDK workspaces.
// dart run tool/receipt_benchmark.dart json|sqlite path/to/samples.jsonl
import 'dart:convert';
import 'dart:io';

import 'package:koi_printer/src/service/koi_remote_file_receipt_store.dart';
import 'package:koi_printer/src/service/koi_remote_receipt_store.dart';

final _now = DateTime.utc(2026, 12, 12);
const _warmups = 8;
const _samples = 100;

KoiRemoteReceipt _record(
  String receiver,
  int index, {
  int bytes = 0,
  bool terminal = false,
}) {
  final id = 'job-$index';
  final at = index < 0 ? _now.add(Duration(hours: index - 192)) : _now;
  final expiry = at.add(const Duration(days: 7));
  return KoiRemoteReceipt(
    requestId: id,
    fingerprint: id.padLeft(64, '0'),
    reservedAt: at,
    expiresAt: expiry,
    response: {
      'protocolVersion': 2,
      'requestId': id,
      'status': terminal ? 'transferred' : 'accepted',
      'phase': terminal
          ? 'transferred'
          : bytes > 0
          ? 'transmitting'
          : 'accepted',
      'confirmationLevel': terminal ? 'transport' : 'none',
      'receiverId': receiver,
      'targetId': 'escPos:bench',
      'bytesSent': bytes,
      'mayHavePrinted': terminal,
      'expiresAt': expiry.toIso8601String(),
      'diagnostics': <Object>[],
    },
  );
}

// The baseline file store has no persistent handle.
Future<void> _close(KoiRemoteFileReceiptStore store, bool sqlite) async {
  if (sqlite) await store.close();
}

Future<void> _seed(File file, int count, bool sqlite) async {
  final store = await KoiRemoteFileReceiptStore.open(file.path);
  final records = [
    for (var i = -count; i < 128; i++) _record(store.receiverId, i),
  ];
  if (sqlite) {
    for (final receipt in records) {
      await store.reserve(receipt);
    }
  } else {
    await file.writeAsString(
      jsonEncode({
        'version': 1,
        'receiverId': store.receiverId,
        'records': {for (final r in records) r.requestId: r.toJson()},
      }),
      flush: true,
    );
  }
  await _close(store, sqlite);
}

Future<void> main(List<String> args) async {
  if (args.length != 2 || !{'json', 'sqlite'}.contains(args.first)) {
    throw ArgumentError('Expected json|sqlite and a fresh .jsonl output path');
  }
  final sqlite = args.first == 'sqlite';
  final output = File(args.last)..createSync(exclusive: true);
  final root = await Directory.systemTemp.createTemp('koi-receipt-bench-');
  try {
    for (final count in [16, 1024, 4096, 8192]) {
      final seed = File('${root.path}/seed-$count');
      await _seed(seed, count, sqlite);
      for (var round = 1; round <= 3; round++) {
        for (final op in [
          'hit',
          'progress',
          'terminal',
          'miss',
          'reserve',
          'open',
          'contended',
        ]) {
          final path = '${root.path}/$count-$round-$op';
          await seed.copy(path);
          final store = await KoiRemoteFileReceiptStore.open(path);
          if (op == 'open') await _close(store, sqlite);
          final other = op == 'contended'
              ? await KoiRemoteFileReceiptStore.open(path)
              : null;
          final samples = <int>[];
          final failures = <String>[];
          final mainOp = {'hit', 'progress', 'terminal'}.contains(op);
          final n = mainOp ? _samples : 5;
          try {
            for (var i = 0; i < (mainOp ? _warmups : 1) + n; i++) {
              final index = (i * 37) % 128;
              final r = _record(
                store.receiverId,
                op == 'reserve' || op == 'contended' ? 128 + i : index,
                bytes: op == 'progress' || op == 'terminal' ? 32 + i : 0,
                terminal: op == 'terminal',
              );
              final lookup = switch (op) {
                'miss' => 'missing-$i',
                'hit' when i.isEven => 'job--${1 + (i * 71) % count}',
                _ => r.requestId,
              };
              final watch = Stopwatch()..start();
              try {
                switch (op) {
                  case 'hit':
                  case 'miss':
                    final value = await store.find(lookup, _now);
                    watch.stop();
                    if (op == 'hit'
                        ? value?.requestId != lookup
                        : value != null) {
                      throw StateError('Unexpected lookup result');
                    }
                  case 'open':
                    final opened = await KoiRemoteFileReceiptStore.open(path);
                    watch.stop();
                    await _close(opened, sqlite);
                  case 'reserve':
                    final result = await store.reserve(r);
                    watch.stop();
                    if (!result.created) throw StateError('Rejected');
                  case 'contended':
                    final results = await Future.wait([
                      store.reserve(r),
                      other!.reserve(r),
                    ]);
                    watch.stop();
                    if (results.where((v) => v.created).length != 1) {
                      throw StateError('Invalid reservation count');
                    }
                  default:
                    await store.save(r);
                    watch.stop();
                }
                if (i >= (mainOp ? _warmups : 1)) {
                  samples.add(watch.elapsedMicroseconds);
                }
              } on Object catch (error) {
                failures.add('$error');
              }
            }
          } finally {
            await _close(store, sqlite);
            if (other != null) await _close(other, sqlite);
          }
          if (op == 'progress' || op == 'terminal') {
            final check = await KoiRemoteFileReceiptStore.open(path);
            for (final i in [_warmups, _warmups + n ~/ 2, _warmups + n - 1]) {
              final found = await check.find('job-${(i * 37) % 128}', _now);
              if (found?.response['bytesSent'] != 32 + i ||
                  found?.isUnresolved != (op == 'progress')) {
                failures.add('Lost $op update at $i');
              }
            }
            await _close(check, sqlite);
          }
          final row = {
            'engine': args.first,
            'count': count,
            'round': round,
            'op': op,
            'us': samples,
            'errors': failures,
          };
          await output.writeAsString(
            '${jsonEncode(row)}\n',
            mode: FileMode.append,
            flush: true,
          );
          if (failures.isNotEmpty || samples.length != n) {
            throw StateError('$row');
          }
          samples.sort();
          stdout.writeln(
            '$count $round $op P95=${samples[(n * 0.95).ceil() - 1]}us',
          );
          await File(path).delete();
        }
      }
      await seed.delete();
    }
  } finally {
    await root.delete(recursive: true);
  }
}
