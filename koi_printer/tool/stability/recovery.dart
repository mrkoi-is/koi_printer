part of '../stability.dart';

// Stop AFTER a real commit but BEFORE the corresponding response can be
// broadcast. The parent kills only its own worker, without closing the store.
class _Checkpoint implements KoiRemoteReceiptStore {
  _Checkpoint(this.db, this.stage, this.sender);
  final KoiRemoteFileReceiptStore db;
  final String stage;
  final _Sender sender;
  @override
  String get receiverId => db.receiverId;
  @override
  Future<KoiRemoteReceipt?> find(String id, DateTime now) => db.find(id, now);

  Future<void> _pause(String point, KoiRemoteReceipt receipt) async {
    if (point != stage) return;
    stdout.writeln(
      jsonEncode({
        'saved': receipt.response,
        'submissions': sender.total,
      }),
    );
    await stdout.flush();
    await Completer<void>().future;
  }

  @override
  Future<({KoiRemoteReceipt receipt, bool created})> reserve(
    KoiRemoteReceipt receipt,
  ) async {
    final saved = await db.reserve(receipt);
    await _pause('reserved', receipt);
    return saved;
  }

  @override
  Future<void> save(KoiRemoteReceipt receipt) async {
    await db.save(receipt);
    await _pause(receipt.isUnresolved ? 'progress' : 'terminal', receipt);
  }
}

Future<void> _worker(String path, String stage, int port) async {
  final db = await KoiRemoteFileReceiptStore.open(path);
  final sender = await _Sender.connect(port);
  final server = KoiRemotePrintServer.loopback(
    KoiRemotePrintController(
      receiptStore: _Checkpoint(db, stage, sender),
      submit: sender.submit,
      cancel: (_) async => throw StateError('Unexpected cancel'),
    ),
  );
  stdout.writeln((await server.start()).single);
}

Future<_Json> _interrupt(
  String path,
  String stage,
  String id,
  _Printer printer,
) async {
  final worker = await Process.start(Platform.resolvedExecutable, [
    'run',
    Platform.script.toFilePath(),
    'worker',
    path,
    stage,
    '${printer.server.port}',
  ]);
  worker.stderr.listen(stderr.add);
  final stream = StreamIterator(
    worker.stdout.transform(utf8.decoder).transform(const LineSplitter()),
  );
  WebSocket? client;
  final frames = <_Json>[];
  Future<void>? received;
  late final _Json checkpoint;
  try {
    _check(await stream.moveNext().timeout(_limit), 'No address from worker');
    client = await WebSocket.connect(stream.current).timeout(_limit);
    received = client.forEach(
      (raw) => frames.add(jsonDecode(raw as String) as _Json),
    );
    client.add(jsonEncode(_message(id)));
    _check(await stream.moveNext().timeout(_limit), 'No checkpoint for $id');
    checkpoint = jsonDecode(stream.current) as _Json;
  } finally {
    final killed = worker.kill(ProcessSignal.sigkill);
    final code = await worker.exitCode.timeout(_limit);
    await stream.cancel();
    await received?.timeout(_limit);
    await client?.close();
    _check(
      killed && code == -ProcessSignal.sigkill.signalNumber,
      'Unexpected worker exit $code',
    );
  }
  final receipt = checkpoint['saved'] as _Json;
  _check(
    receipt['requestId'] == id &&
        checkpoint['submissions'] == (stage == 'reserved' ? 0 : 1) &&
        (stage != 'reserved' || frames.isEmpty) &&
        frames.every(
          (frame) => frame['requestId'] == id && frame['status'] == 'accepted',
        ),
    'Wrong checkpoint or premature terminal response: $checkpoint $frames',
  );
  _record('checkpoint', {
    'worker': worker.pid,
    'stage': stage,
    'delivered': frames,
    ...checkpoint,
  });
  return receipt;
}

Future<void> _recovery() async {
  for (final stage in ['terminal', 'reserved', 'progress']) {
    final id = 'crash-$stage';
    final path = '$_root/$id.sqlite3';
    final printer = await _Printer.open();
    final saved = await _interrupt(path, stage, id, printer);
    final db = await KoiRemoteFileReceiptStore.open(path);
    final sender = await _Sender.connect(printer.server.port);
    final rig = _Rig(db, sender, printer);
    await rig.start();
    final client = await _Client.open(rig.address);
    try {
      final lookup = await rig.status(client, id);
      final retry = await client.request(_message(id));
      final conflict = await client.request(_message(id, copies: 2));
      _check(
        jsonEncode(lookup) == jsonEncode(retry) &&
            conflict['error'] == 'requestId conflict' &&
            db.receiverId == saved['receiverId'] &&
            sender.total == 0,
        'Unstable retry or identity for $id',
      );
      if (stage == 'terminal') {
        _check(
          lookup['status'] == 'transferred' &&
              jsonEncode(lookup) == jsonEncode(saved),
          'Lost terminal',
        );
      } else {
        _check(
          lookup['status'] == 'unknown' &&
              lookup['mayHavePrinted'] == true &&
              lookup['bytesSent'] == saved['bytesSent'] &&
              ((lookup['bytesSent'] as int) > 0) == (stage == 'progress'),
          'Lost uncertainty or progress: $lookup',
        );
      }
      final count = printer.outputs.remove(id) ?? 0;
      final outputBytes = printer.outputBytes.remove(id) ?? 0;
      _check(
        count == (stage == 'reserved' ? 0 : 1) &&
            outputBytes == saved['bytesSent'],
        'Unexpected output for $id: $count',
      );
      _record('recovered', {
        'id': id,
        'outputs': count,
        'outputBytes': outputBytes,
        'resubmissions': sender.total,
        'lookup': lookup,
      });
      final fresh = 'new-$stage';
      rig.verify(fresh, await client.request(_message(fresh)));
    } finally {
      await client.close();
      await rig.server.close();
      await sender.close();
      await db.close();
      await printer.close();
    }
  }
}
