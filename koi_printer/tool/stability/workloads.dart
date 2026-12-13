part of '../stability.dart';

Future<void> _quantitative({required bool pilot}) async {
  final jobs = pilot ? 30 : 10000;
  final retries = pilot ? 5 : 100;
  final reconnects = pilot ? 6 : 500;
  final cycles = pilot ? 5 : 1000;
  await _withRig('load', (rig) async {
    const width = 8;
    final clients = <_Client>[];
    Future<void> send(int i, _Client client) async {
      final id = 'print-$i';
      final reply = await client.request(_message(id));
      if (i == 0) _negativeControls(id, rig.db.receiverId, reply);
      rig.verify(id, reply);
    }

    try {
      for (var i = 0; i < width; i++) {
        clients.add(await _Client.open(rig.address));
      }
      for (var i = 0; i < jobs; i += width) {
        await Future.wait([
          for (var j = 0; j < width && i + j < jobs; j++)
            send(i + j, clients[j]),
        ]);
      }
    } finally {
      await Future.wait(clients.map((client) => client.close()));
    }
    _record('batch', {'jobs': jobs, 'width': width, 'peak': rig.sender.peak});
    await _retries(rig, retries);
    await _reconnect(rig, reconnects);
    await _cycles(rig, cycles);
  });
  await _history(pilot ? 200 : 100000);
}

void _negativeControls(String id, String receiver, _Json good) {
  var detected = 0;
  for (final (reply, outputs) in [
    (good, 0),
    (good, 2),
    ({...good, 'requestId': 'other'}, 1),
  ]) {
    if (!_matches(id, receiver, reply, 1, outputs, good['bytesSent'] as int)) {
      detected++;
    }
  }
  _check(detected == 3, 'Bad samples escaped verification');
  _record('controls', {'detected': detected});
}

Future<void> _retries(_Rig rig, int retries) async {
  const id = 'concurrent';
  final clients = <_Client>[];
  final gate = rig.sender.barrier = Completer<void>();
  try {
    // Dial before starting the job, but keep the admission under contention.
    for (var i = 0; i <= retries; i++) {
      clients.add(await _Client.open(rig.address));
    }
    final request = _message(id);
    clients.first.send(request);
    final ack = await clients.first.read(id, first: true);
    _check(ack['status'] == 'accepted', 'Original not admitted: $ack');
    for (final client in clients.skip(1)) {
      client.send(request);
    }
    final receipts = await Future.wait(
      clients.skip(1).map((c) => c.read(id, first: true)),
    );
    _check(
      receipts.every(
            (r) =>
                r['status'] == 'accepted' &&
                r['receiverId'] == rig.db.receiverId,
          ) &&
          rig.sender.active == 1 &&
          rig.printer.outputs[id] == null,
      'Retries did not overlap the first job',
    );
    _record('retryBarrier', {
      'retries': retries,
      'acceptedBeforeRelease': receipts.length,
      'submissions': rig.sender.submissions[id],
    });
    gate.complete();
    final results = await Future.wait(clients.map((c) => c.read(id)));
    _check(results.map(jsonEncode).toSet().length == 1, 'Inconsistent results');
    rig.verify(id, results.first);
    _record('retryResults', {'identical': results.length});
  } finally {
    if (!gate.isCompleted) gate.complete();
    rig.sender.barrier = null;
    await Future.wait(clients.map((client) => client.close()));
  }
}

Future<void> _reconnect(_Rig rig, int count) async {
  for (var i = 0; i < count; i++) {
    final id = 'reconnect-$i';
    final loseAll = i.isEven;
    final client = await _Client.open(rig.address);
    final sender = rig.sender;
    if (loseAll) {
      sender
        ..barrier = Completer<void>()
        ..entered = Completer<void>();
    }
    try {
      client.send(_message(id));
      if (loseAll) {
        // Disconnect without consuming any ACK while submit is still pending.
        await sender.entered!.future.timeout(_limit);
      } else {
        final accepted = await client.read(id, first: true);
        _check(accepted['status'] == 'accepted', 'Missing acceptance');
        // Leave the terminal frame unread, check the commit independently.
        final timer = Stopwatch()..start();
        while (true) {
          final saved = await rig.db.find(id, DateTime.now().toUtc());
          if (saved?.response['status'] == 'transferred') break;
          _check(timer.elapsed < _limit, 'Terminal not saved: $id');
          await Future<void>.delayed(const Duration(milliseconds: 2));
        }
      }
    } finally {
      await client.close();
      sender.barrier?.complete();
      sender
        ..barrier = null
        ..entered = null;
    }
    final next = await _Client.open(rig.address);
    try {
      rig.verify(
        id,
        await rig.status(next, id),
        fault: loseAll ? 'noAck' : 'noTerminal',
      );
    } finally {
      await next.close();
    }
  }
  _record('reconnects', {'noAck': count ~/ 2, 'noTerminal': count ~/ 2});
}

Future<void> _cycles(_Rig rig, int count) async {
  await rig.server.close();
  for (var i = 0; i < count; i++) {
    await rig.start();
    final uri = Uri.parse(rig.address);
    final client = await _Client.open(rig.address);
    try {
      final saved = await rig.status(client, 'print-0');
      _check(
        saved['status'] == 'transferred' &&
            saved['receiverId'] == rig.db.receiverId,
        'Cycle $i failed',
      );
    } finally {
      await client.close();
    }
    await rig.server.close().timeout(_limit);
    try {
      final leaked = await Socket.connect(
        uri.host,
        uri.port,
        timeout: const Duration(seconds: 2),
      );
      leaked.destroy();
      throw StateError('Listener survived cycle $i');
    } on SocketException catch (error) {
      // Timeout or address exhaustion does not prove the port was released.
      _check(
        [61, 111].contains(error.osError?.errorCode),
        'Unexpected socket error $error',
      );
    }
  }
  _record('cycles', {'startedQueriedClosedAndRefused': count});
}

// Generate real request fingerprints through the production controller.
// Return "existing" so that the synthetic, interrupted jobs cannot print.
class _SeedStore implements KoiRemoteReceiptStore {
  _SeedStore(this.db);
  final KoiRemoteFileReceiptStore db;
  @override
  String get receiverId => db.receiverId;
  @override
  Future<KoiRemoteReceipt?> find(String id, DateTime now) => db.find(id, now);
  @override
  Future<void> save(KoiRemoteReceipt receipt) => db.save(receipt);
  @override
  Future<({KoiRemoteReceipt receipt, bool created})> reserve(
    KoiRemoteReceipt candidate,
  ) async {
    final result = await db.reserve(candidate);
    _check(result.created, 'Duplicate seed');
    return (receipt: result.receipt, created: false);
  }
}

Future<void> _history(int historical) async {
  final path = '$_root/history.sqlite3';
  final db = await KoiRemoteFileReceiptStore.open(path);
  final now = DateTime.now().toUtc();
  var stamp = now;
  var submitted = 0;
  final seed = KoiRemotePrintController(
    receiptStore: _SeedStore(db),
    clock: () => stamp,
    submit: (_) async => throw StateError('Unexpected seed submission'),
    cancel: (_) async {},
  );
  final samples = {0, historical ~/ 2, historical - 1};
  Future<void> reserve(String id) async {
    _Json? reply;
    await seed.handle(_message(id), (r) => reply = r);
    _check(
      reply?['expiresAt'] != null && reply?['status'] == 'unknown',
      'Missing reservation: $id $reply',
    );
  }

  try {
    for (var i = 0; i < historical; i++) {
      // At most 1,008 pending receipts fall in any one seven-day window.
      stamp = now.subtract(Duration(days: 8, minutes: (historical - i) * 10));
      await reserve('old-$i');
      if ((i + 1) % 10000 == 0) _record('seed', {'rows': i + 1});
    }
    stamp = now;
    for (var i = 0; i < 128; i++) {
      await reserve('recent-$i');
    }
    final sql = sqlite3.open(path, mode: OpenMode.readOnly);
    try {
      final counts = sql.select(
        'SELECT count(*) AS total, sum(expires > ?) AS recent '
        'FROM receipts WHERE pending=1',
        [now.microsecondsSinceEpoch],
      ).single;
      _check(
        counts['total'] == historical + 128 && counts['recent'] == 128,
        'Wrong fixture: $counts',
      );
    } finally {
      sql.close();
    }
    final controller = KoiRemotePrintController(
      receiptStore: db,
      clock: () => now,
      cancel: (_) async {},
      submit: (job) async {
        submitted++;
        return KoiPrintSuccess(jobId: job.jobId, bytesSent: 1);
      },
    );
    Future<_Json> handle(_Json message) async {
      final replies = <_Json>[];
      await controller.handle(message, replies.add);
      return replies.last;
    }

    for (final index in samples) {
      final id = 'old-$index';
      final saved = await handle(_message(id, query: true));
      final retry = await handle(_message(id));
      _check(
        saved['status'] == 'unknown' &&
            saved['mayHavePrinted'] == true &&
            saved['expiresAt'] != null &&
            jsonEncode(saved) == jsonEncode(retry) &&
            submitted == 0,
        'Lost historical ID $id',
      );
    }
    final fresh = await handle(_message('fresh'));
    _check(
      fresh['status'] == 'transferred' && submitted == 1,
      'History blocked new jobs',
    );
    for (var i = 128; i < 4096; i++) {
      await reserve('recent-$i');
    }
    final full = await handle(_message('overflow'));
    final retained = await handle(_message('recent-0', query: true));
    final retry = await handle(_message('recent-0'));
    final audit = sqlite3.open(path, mode: OpenMode.readOnly);
    late final int pending;
    try {
      final row = audit.select(
        'SELECT count(*) AS total, sum(pending) AS pending, '
        'sum(pending=1 AND expires>?) AS recent FROM receipts',
        [now.microsecondsSinceEpoch],
      ).single;
      pending = row['pending'] as int;
      _check(
        row['total'] == historical + 4097 &&
            pending == historical + 4096 &&
            row['recent'] == 4096,
        'Wrong admission boundary: $row',
      );
    } finally {
      audit.close();
    }
    _check(
      full['status'] == 'unknown' &&
          full['error'] != null &&
          retained['expiresAt'] != null &&
          retained['status'] == 'unknown' &&
          jsonEncode(retained) == jsonEncode(retry) &&
          await db.find('overflow', now) == null &&
          submitted == 1,
      'Admission limit failed',
    );
    _record('history', {
      'historical': historical,
      'recent': 128,
      'replayed': samples.toList(),
      'newSubmissions': submitted,
      'rejectedAt': 4096,
      'verifiedPending': pending,
      'overflow': full['status'],
    });
  } finally {
    await db.close();
  }
}

Future<bool> _continuous(
  Duration duration, {
  bool injectFailure = false,
}) async {
  var missed = 0;
  var persistent = false;
  await _withRig('continuous', (
    rig,
  ) async {
    const interval = Duration(seconds: 2);
    // The schedule must not depend on how quickly the prior job completes.
    // Reserve enough clients for the 20 second deadline, one request per link.
    final clients = <_Client>[];
    final free = <_Client>[];
    final pending = <Future<void>>{};
    Object? failure;
    StackTrace? trace;
    void checkFailure() {
      if (failure != null) Error.throwWithStackTrace(failure!, trace!);
    }

    try {
      for (var i = 0; i < 12; i++) {
        clients.add(await _Client.open(rig.address));
      }
      free.addAll(clients);
      final clock = Stopwatch()..start();
      final start = DateTime.now().toUtc();
      var last = start;
      var largestGap = Duration.zero;
      var count = 0;
      var completed = 0;
      var maxLatency = 0;
      var sumLatency = 0;
      final fds = Directory(Platform.isMacOS ? '/dev/fd' : '/proc/self/fd');

      void heartbeat() {
        final current = DateTime.now().toUtc();
        final gap = current.difference(last);
        if (gap > largestGap) largestGap = gap;
        final elapsed = clock.elapsed;
        // A descriptor may close between readdir and stat on macOS.
        // Keep the heartbeat and leave a visible gap in that metric only.
        final injected = injectFailure && count == 5;
        int? descriptors;
        _Json? sampleError;
        try {
          if (injected) {
            throw FileSystemException(
              'Injected descriptor race',
              fds.path,
              const OSError('Bad file descriptor', 9),
            );
          }
          descriptors = fds.listSync(followLinks: false).length;
          missed = 0;
        } on FileSystemException catch (error) {
          missed++;
          if (missed >= 2) persistent = true;
          sampleError = {
            'metric': 'fds',
            'code': error.osError?.errorCode ?? 'filesystem',
            'message': error.toString(),
            'injected': injected,
          };
        }
        _record('heartbeat', {
          'receiver': rig.db.receiverId,
          'elapsedMs': elapsed.inMilliseconds,
          'gapMs': gap.inMilliseconds,
          'jobs': count,
          'completed': completed,
          'pending': pending.length,
          'rssBytes': ProcessInfo.currentRss,
          'fds': descriptors,
          'sampleError': ?sampleError,
          'tcpClients': rig.printer.connections.length,
          'wsClients': clients
              .where((c) => c.socket.readyState == WebSocket.open)
              .length,
          'inFlight': rig.sender.active,
          'outstanding': rig.sender.submissions.length,
          'rate': count * 1000000 / (elapsed.inMicroseconds + 1),
          'meanLatencyUs': completed == 0 ? 0 : sumLatency ~/ completed,
          'maxLatencyUs': maxLatency,
        });
        _check(
          gap.inSeconds < 20 &&
              !gap.isNegative &&
              (current.difference(start) - elapsed).abs().inSeconds < 5,
          'Lost continuity: $gap',
        );
        last = current;
      }

      Future<void> verify(_Client client, String id, int dispatched) async {
        final sent = await client.read(id);
        final saved = await rig.status(client, id);
        _check(
          jsonEncode(saved) == jsonEncode(sent),
          'Status mismatch for $id',
        );
        final us = clock.elapsedMicroseconds - dispatched;
        _check(us < _limit.inMicroseconds, 'Slow receipt for $id: $us us');
        rig.verify(id, saved, latencyUs: us);
        if (us > maxLatency) maxLatency = us;
        sumLatency += us;
        completed++;
      }

      void dispatch() {
        final id = 'steady-$count';
        _check(free.isNotEmpty, 'No available client at $id');
        final client = free.removeLast();
        // Reproduce a slow response across two ticks and a heartbeat in the
        // pilot only. Several jobs must still reach the same receiver in time.
        final slow = duration == const Duration(seconds: 30) && count == 4;
        if (slow) {
          final gate = rig.sender.barrier = Completer<void>();
          Timer(const Duration(milliseconds: 4500), () {
            rig.sender.barrier = null;
            gate.complete();
          });
        }
        client.send(_message(id));
        final dispatched = clock.elapsedMicroseconds;
        _record('dispatch', {
          'id': id,
          'elapsedUs': dispatched,
          'pending': pending.length + 1,
          if (slow) 'delayMs': 4500,
        });
        // Track even a late request so teardown waits for its reply and
        // accounts for its output before reporting the missed slot.
        late final Future<void> task;
        task = verify(client, id, dispatched)
            .timeout(_limit)
            .catchError((Object error, StackTrace stack) {
              failure ??= error;
              trace ??= stack;
            })
            .whenComplete(() {
              pending.remove(task);
              free.add(client);
            });
        pending.add(task);
        _check(
          dispatched >= (interval * count).inMicroseconds &&
              dispatched < (interval * (count + 1)).inMicroseconds,
          'Missed scheduled dispatch for $id',
        );
        count++;
      }

      heartbeat();
      while (interval * count < duration) {
        checkFailure();
        dispatch();
        // Timers can round down. Recheck against the same monotonic clock.
        final next = interval * count;
        while (clock.elapsed < next) {
          await Future<void>.delayed(
            next - clock.elapsed + const Duration(milliseconds: 1),
          );
        }
        if (count % 5 == 0) heartbeat();
      }
      await Future.wait(pending);
      checkFailure();
      final wallRemaining = duration - DateTime.now().toUtc().difference(start);
      if (wallRemaining > Duration.zero) {
        await Future<void>.delayed(
          wallRemaining + const Duration(milliseconds: 2),
        );
      }
      _check(
        completed == count &&
            count * interval.inSeconds == duration.inSeconds &&
            clock.elapsed >= duration &&
            DateTime.now().toUtc().difference(start) >= duration,
        'Incomplete run',
      );
      _record('continuous', {
        'jobs': count,
        'elapsedMs': clock.elapsedMilliseconds,
        'maxGapMs': largestGap.inMilliseconds,
        'start': start.toIso8601String(),
      });
    } finally {
      await Future.wait(pending);
      await Future.wait(clients.map((client) => client.close()));
    }
  });
  return !persistent && missed == 0;
}
