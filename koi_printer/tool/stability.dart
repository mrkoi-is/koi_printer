// From koi_printer: dart run tool/stability.dart <mode> <new-directory>
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:koi_printer/src/service/koi_print_request.dart';
import 'package:koi_printer/src/service/koi_remote_file_receipt_store.dart';
import 'package:koi_printer/src/service/koi_remote_protocol.dart';
import 'package:koi_printer/src/service/koi_remote_receipt_store.dart';
import 'package:koi_printer/src/service/koi_remote_server.dart';
import 'package:koi_printer/src/template/koi_template_manifest.dart';
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:sqlite3/sqlite3.dart';

part 'stability/loopback.dart';
part 'stability/recovery.dart';
part 'stability/workloads.dart';

typedef _Json = Map<String, dynamic>;
const _limit = Duration(seconds: 20);
void _check(bool ok, String message) {
  if (!ok) throw StateError(message);
}

late final String _root;
late final IOSink _events;
void _record(String event, _Json values) {
  final data = jsonEncode({
    'utc': DateTime.now().toUtc().toIso8601String(),
    'pid': pid,
    'event': event,
    ...values,
  });
  _events.writeln(data);
  if (event != 'job' && event != 'dispatch') stdout.writeln(data);
}

Future<void> main(List<String> args) async {
  if (args.length == 4 && args.first == 'worker') {
    return _worker(args[1], args[2], int.parse(args[3]));
  }
  const modes = ['recovery', 'pilot', 'stress', 'short', 'soak'];
  if (args.length != 2 || !modes.contains(args.first)) {
    throw ArgumentError(
      'Expected recovery|pilot|stress|short|soak and a fresh directory',
    );
  }
  final mode = args.first;
  _root = Directory(args.last).absolute.path;
  _check(!Directory(_root).existsSync(), 'Use a fresh directory');
  Directory(_root).createSync(recursive: true);
  _events = File('$_root/events.jsonl').openWrite();
  final clock = Stopwatch()..start();
  try {
    _record('start', {
      'mode': mode,
      'dart': Platform.version,
      'os': Platform.operatingSystemVersion,
    });
    var complete = true;
    switch (mode) {
      case 'recovery':
        await _recovery();
      case 'pilot':
        await _quantitative(pilot: true);
        complete = await _continuous(const Duration(seconds: 30));
      case 'stress':
        await _quantitative(pilot: false);
      case 'short':
        complete = await _continuous(
          const Duration(minutes: 30),
          injectFailure: true,
        );
      case 'soak':
        complete = await _continuous(const Duration(hours: 8));
    }
    if (!complete) exitCode = 2;
    _record(complete ? 'pass' : 'incomplete', {
      'mode': mode,
      'elapsedMs': clock.elapsedMilliseconds,
    });
  } on Object catch (error, stack) {
    _record('fail', {'error': error.toString(), 'stack': stack.toString()});
    rethrow;
  } finally {
    await _events.close();
  }
}
