part of '../stability.dart';

_Json _message(
  String id, {
  String? receiver,
  bool query = false,
  int copies = 1,
}) => {
  'type': query ? 'status' : 'print',
  'protocolVersion': 2,
  'requestId': id,
  'receiverId': ?receiver,
  if (!query) ...{
    'manifest': KoiTemplateManifest(
      id: 'local',
      name: 'Loopback',
      document: KoiLabelDocument(
        elements: [
          const KoiLabelSetupElement(widthMm: 80, heightMm: 50),
          KoiPositionedTextElement(x: 10, y: 10, text: id),
        ],
      ),
    ).toJson(),
    'options': {'protocol': 'zpl', 'copies': copies},
  },
};

class _Client {
  _Client(this.socket) : messages = StreamIterator<dynamic>(socket);
  final WebSocket socket;
  final StreamIterator<dynamic> messages;
  static Future<_Client> open(String address) async =>
      _Client(await WebSocket.connect(address).timeout(_limit));

  void send(_Json message) => socket.add(jsonEncode(message));

  Future<_Json> read(String id, {bool first = false}) async {
    while (await messages.moveNext().timeout(_limit)) {
      final reply = jsonDecode(messages.current as String) as _Json;
      _check(
        reply['requestId'] == id && reply['protocolVersion'] == 2,
        'Unexpected reply for $id: $reply',
      );
      if (first || reply['status'] != 'accepted') return reply;
    }
    throw StateError('Premature close on $id');
  }

  Future<_Json> request(_Json message) {
    send(message);
    return read(message['requestId'] as String);
  }

  Future<void> close() async {
    await socket.close().timeout(_limit);
    await messages.cancel();
  }
}

// Count complete frames at the TCP endpoint, independently of receipts and
// write fragmentation. A visible marker in each ZPL document identifies it.
class _Printer {
  _Printer(this.server) {
    server.listen((client) {
      connections.add(client);
      var buffer = '';
      client
          .cast<List<int>>()
          .transform(ascii.decoder)
          .listen(
            (data) {
              buffer += data;
              const terminator = '^XZ\n';
              while (buffer.contains(terminator)) {
                final end = buffer.indexOf(terminator) + terminator.length;
                final frame = buffer.substring(0, end);
                buffer = buffer.substring(end);
                _check(
                  frame.startsWith('^XA') &&
                      '^XA'.allMatches(frame).length == 1 &&
                      '^PQ'.allMatches(frame).length == 1 &&
                      frame.endsWith('^PQ1,0,0,N\n^XZ\n'),
                  'Invalid ZPL framing: $frame',
                );
                final marker = RegExp(r'\^FD([a-zA-Z0-9-]+)\^FS')
                    .allMatches(frame)
                    .single
                    .group(1)!;
                outputs.update(marker, (n) => n + 1, ifAbsent: () => 1);
                outputBytes[marker] = frame.length;
                total++;
                client.writeln(marker);
              }
            },
            onDone: () {
              _check(buffer.isEmpty, 'Truncated job on TCP close');
              connections.remove(client);
              client.destroy();
            },
          );
    });
  }
  final ServerSocket server;
  final outputs = <String, int>{};
  final outputBytes = <String, int>{};
  int total = 0;
  final connections = <Socket>{};
  static Future<_Printer> open() async =>
      _Printer(await ServerSocket.bind(InternetAddress.loopbackIPv4, 0));

  Future<void> close() async {
    await server.close();
    final timer = Stopwatch()..start();
    while (connections.isNotEmpty) {
      _check(timer.elapsed < _limit, 'TCP connection survived teardown');
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  }
}

class _Sender {
  _Sender(this.socket)
    : acks = StreamIterator<String>(
        socket
            .cast<List<int>>()
            .transform(ascii.decoder)
            .transform(const LineSplitter()),
      );
  final Socket socket;
  final StreamIterator<String> acks;
  final submissions = <String, int>{};
  int total = 0;
  int active = 0;
  int cancelled = 0;
  int peak = 0;
  Completer<void>? barrier;
  Completer<void>? entered;
  Future<void> _previous = Future<void>.value();

  static Future<_Sender> connect(int port) async =>
      _Sender(await Socket.connect(InternetAddress.loopbackIPv4, port));
  Future<KoiPrintResult> submit(KoiPrintRequest job) async {
    final id = job.jobId;
    submissions.update(id, (n) => n + 1, ifAbsent: () => 1);
    total++;
    active++;
    if (active > peak) peak = active;
    // Count queued submissions, but never interleave bytes on a single link.
    final prior = _previous;
    final done = Completer<void>();
    _previous = done.future;
    try {
      await prior.timeout(_limit);
      final ready = entered;
      if (ready != null && !ready.isCompleted) ready.complete();
      if (barrier != null) await barrier!.future.timeout(_limit);
      _check(
        job.options.copies == 1 &&
            job.options.protocol == KoiCommandProtocol.zpl,
        'Unexpected submission: $id',
      );
      final result = const KoiZplRenderer().render(job.documents.single);
      _check(result.isValid, 'Invalid sample $id: ${result.diagnostics}');
      final bytes = result.chunks.expand((c) => c).toList();
      socket.add(bytes);
      await socket.flush();
      job.onTransferProgress?.call(bytes.length);
      // Synchronize with the observer; this is not a device confirmation.
      _check(
        await acks.moveNext().timeout(_limit) && acks.current == id,
        'Wrong TCP marker: $id',
      );
      return KoiPrintSuccess(jobId: id, bytesSent: bytes.length);
    } finally {
      active--;
      done.complete();
    }
  }

  Future<void> close() async {
    await socket.close();
    await acks.cancel();
    socket.destroy();
  }
}

bool _matches(
  String id,
  String receiver,
  _Json reply,
  int? submissions,
  int? outputs,
  int? outputBytes,
) =>
    submissions == 1 &&
    outputs == 1 &&
    reply['requestId'] == id &&
    reply['status'] == 'transferred' &&
    reply['confirmationLevel'] == 'transport' &&
    reply['receiverId'] == receiver &&
    (outputBytes ?? 0) > 0 &&
    reply['bytesSent'] == outputBytes;

class _Rig {
  _Rig(this.db, this.sender, this.printer) {
    server = KoiRemotePrintServer.loopback(
      KoiRemotePrintController(
        receiptStore: db,
        submit: sender.submit,
        cancel: (_) async {
          sender.cancelled++;
        },
      ),
    );
  }

  final KoiRemoteFileReceiptStore db;
  final _Sender sender;
  final _Printer printer;
  late final KoiRemotePrintServer server;
  late String address;

  Future<void> start() async {
    address = (await server.start()).single;
  }

  Future<_Json> status(_Client client, String id) =>
      client.request(_message(id, receiver: db.receiverId, query: true));

  void verify(String id, _Json reply, {int? latencyUs, String? fault}) {
    final submissions = sender.submissions.remove(id);
    final outputs = printer.outputs.remove(id);
    final outputBytes = printer.outputBytes.remove(id);
    _check(
      _matches(id, db.receiverId, reply, submissions, outputs, outputBytes),
      'Mismatch for $id ($submissions submissions, $outputs outputs): $reply',
    );
    _record('job', {
      'id': id,
      'submitted': submissions,
      'outputs': outputs,
      'outputBytes': outputBytes,
      'fault': ?fault,
      'receipt': reply,
      'latencyUs': ?latencyUs,
    });
  }
}

Future<void> _withRig(String name, Future<void> Function(_Rig) test) async {
  final path = '$_root/$name.sqlite3';
  final db = await KoiRemoteFileReceiptStore.open(path);
  final printer = await _Printer.open();
  final sender = await _Sender.connect(printer.server.port);
  final rig = _Rig(db, sender, printer);
  try {
    await rig.start();
    await test(rig);
    await rig.server.close().timeout(_limit);
    _check(
      sender.cancelled == 0 &&
          sender.active == 0 &&
          sender.submissions.isEmpty &&
          sender.total == printer.total &&
          printer.outputs.isEmpty,
      'Unexpected cancellations, queued work or unclaimed output',
    );
    _record('drain', {
      'test': name,
      'receiver': db.receiverId,
      'submissions': sender.total,
      'outputs': printer.total,
      'peak': sender.peak,
      'active': sender.active,
      'cancels': sender.cancelled,
    });
  } finally {
    await rig.server.close();
    await sender.close();
    await db.close();
    await printer.close();
  }
  // Unclaimed frames are expected after a failed status check. Validate
  // them only on normal return so cleanup cannot mask the original error.
  _check(
    printer.outputs.isEmpty && printer.outputBytes.isEmpty,
    'Unexpected or late output: ${printer.outputs}',
  );
  _record('released', {'test': name, 'tcpClients': printer.connections.length});
  final sql = sqlite3.open(path, mode: OpenMode.readOnly);
  try {
    final row = sql
        .select(
          'SELECT count(*) AS total, '
          'count(*) FILTER (WHERE pending=1) AS pending FROM receipts',
        )
        .single;
    _check(
      row['pending'] == 0 && row['total'] == sender.total,
      'Unexpected pending receipts: $row',
    );
    _record('database', {
      'test': name,
      'rows': row['total'],
      'pending': row['pending'],
    });
  } finally {
    sql.close();
  }
}
