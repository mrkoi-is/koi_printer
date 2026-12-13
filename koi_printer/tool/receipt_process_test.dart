// Run with dart run tool/receipt_process_test.dart from the SDK package.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:koi_printer/src/service/koi_remote_file_receipt_store.dart';
import 'package:koi_printer/src/service/koi_remote_receipt_store.dart';

Future<void> main(List<String> args) async {
  if (args.isNotEmpty) {
    final store = await KoiRemoteFileReceiptStore.open(args.single);
    try {
      stdout.writeln('ready ${store.receiverId}');
      await stdin.first;
      final now = DateTime.utc(2026);
      final result = await store.reserve(
        KoiRemoteReceipt(
          requestId: 'same-id',
          fingerprint: 'same-content',
          reservedAt: now,
          expiresAt: now.add(const Duration(days: 7)),
          response: {'status': 'accepted'},
        ),
      );
      stdout.writeln(result.created ? 'created' : 'existing');
    } finally {
      await store.close();
    }
    return;
  }

  final folder = await Directory.systemTemp.createTemp('koi-process-');
  final path = '${folder.path}/receipts.sqlite3';
  final workers = <Process>[];
  try {
    for (var i = 0; i < 2; i++) {
      workers.add(
        await Process.start(Platform.resolvedExecutable, [
          'run',
          Platform.script.toFilePath(),
          path,
        ]),
      );
    }
    final lines = workers.map((worker) {
      worker.stderr.listen(stderr.add);
      return StreamIterator(
        worker.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );
    }).toList();
    Future<String> read(StreamIterator<String> messages) async {
      if (!await messages.moveNext().timeout(const Duration(seconds: 60))) {
        throw StateError('Worker exited early');
      }
      return messages.current;
    }

    final ready = await Future.wait(lines.map(read));
    if (ready.toSet().length != 1 || !ready.first.startsWith('ready ')) {
      throw StateError('Receiver identity mismatch: $ready');
    }
    for (final worker in workers) {
      worker.stdin.writeln('go');
    }
    await Future.wait(workers.map((worker) => worker.stdin.close()));
    final results = await Future.wait(lines.map(read));
    await Future.wait(lines.map((line) => line.cancel()));
    final exits = await Future.wait(workers.map((worker) => worker.exitCode));
    workers.clear();
    if (!results.contains('created') ||
        !results.contains('existing') ||
        exits.any((code) => code != 0)) {
      throw StateError('Unexpected reservation outcomes: $results, $exits');
    }
    final reopened = await KoiRemoteFileReceiptStore.open(path);
    try {
      final saved = await reopened.find('same-id', DateTime.utc(2027));
      if ('ready ${reopened.receiverId}' != ready.first ||
          saved?.fingerprint != 'same-content') {
        throw StateError('Missing or changed reservation after process exit');
      }
    } finally {
      await reopened.close();
    }
    stdout.writeln('Two processes, one receiver, one reservation: $results');
  } finally {
    for (final worker in workers) {
      worker.kill();
    }
    await folder.delete(recursive: true);
  }
}
