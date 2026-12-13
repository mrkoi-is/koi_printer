// Alternate simulator-only entry point. The host starts a fresh virtual device,
// controls process death and independently captures the complete ZPL stream.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_example/src/print_target.dart';
import 'package:koi_printer_example/src/screens/koi_remote_receiver_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

late final Socket _events;

void _report(String event, [Map<String, Object?> details = const {}]) {
  _events.writeln(jsonEncode({'event': event, 'pid': pid, ...details}));
}

// Delay the return from each selected *committed* SQLite operation. The host
// kills the process while the SDK is still awaiting this call. Duplicate
// reservations must return normally on the next boot.
class _CrashPoint implements KoiRemoteReceiptStore {
  _CrashPoint(this.db);

  final KoiRemoteFileReceiptStore db;

  @override
  String get receiverId => db.receiverId;

  @override
  FutureOr<KoiRemoteReceipt?> find(String id, DateTime now) => db.find(id, now);

  @override
  Future<({KoiRemoteReceipt receipt, bool created})> reserve(
    KoiRemoteReceipt candidate,
  ) async {
    final result = await db.reserve(candidate);
    if (result.created) await _afterCommit(result.receipt);
    return result;
  }

  @override
  Future<void> save(KoiRemoteReceipt receipt) async {
    await db.save(receipt);
    await _afterCommit(receipt);
  }

  Future<void> _afterCommit(KoiRemoteReceipt receipt) async {
    final selected = receipt.requestId.endsWith(
      '-${receipt.response['phase']}',
    );
    _report('commit', {'receipt': receipt.response, 'paused': selected});
    if (selected) {
      await _events.flush();
      await Completer<void>().future;
    }
  }
}

class _ObservedManager extends KoiPrinterManager {
  _ObservedManager({required super.storage, required super.profileDb});

  @override
  Future<KoiPrintResult> submit(KoiPrintRequest request) {
    final result = super.submit(request);
    _report('submit', {'id': request.jobId});
    return result;
  }

  @override
  Future<void> cancel(String jobId) {
    _report('cancel', {'id': jobId});
    return super.cancel(jobId);
  }
}

class _ObservedReceiver extends KoiRemotePrintServer {
  _ObservedReceiver(super.controller) : super.loopback();

  @override
  Future<List<String>> start({int port = 0}) async {
    final addresses = await super.start(port: port);
    final root = await getApplicationSupportDirectory();
    final file = File.fromUri(root.uri.resolve('koi-remote-receipts.sqlite3'));
    _report('ready', {
      'receiverId': controller.receiverId,
      'targetId': controller.targetId,
      'port': Uri.parse(addresses.first).port,
      'sqlitePath': file.path,
      'sqliteBytes': await file.length(),
      'os': Platform.operatingSystemVersion,
    });
    return addresses;
  }
}

// Invoke the example receiver's live controls, without introducing a separate
// test framework or reproducing its controller selection in this entry point.
T _widget<T extends Widget>() {
  final matches = <T>[];
  void visit(Element element) {
    final widget = element.widget;
    if (widget is T) matches.add(widget);
    element.visitChildren(visit);
  }

  visit(WidgetsBinding.instance.rootElement!);
  return matches.single;
}

Future<void> main() async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  const host = '127.0.0.1';
  _events = await Socket.connect(host, 39736);
  try {
    final input = _events
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter());
    final config = KoiNetworkConnectionConfig(
      deviceName: 'Simulator TCP ZPL',
      host: host,
      port: int.parse(await input.first),
    );
    final storage = KoiPrinterStorage(await SharedPreferences.getInstance());
    if (!await storage.saveLabelPrinter(
      KoiDeviceInfo(
        name: config.deviceName,
        config: config,
        profileId: exampleZplProfileId,
      ),
    )) {
      throw StateError('Could not persist the simulator printer');
    }
    final profiles = KoiPrinterProfileDb();
    await profiles.loadFromAsset();
    final manager = _ObservedManager(storage: storage, profileDb: profiles);
    await manager.connectAll();
    runApp(
      ChangeNotifierProvider<KoiPrinterManager>.value(
        value: manager,
        child: MaterialApp(
          home: KoiRemoteReceiverScreen(
            openReceiptStore: () async =>
                _CrashPoint(await openReceiverReceiptStore()),
            createServer: _ObservedReceiver.new,
          ),
        ),
      ),
    );
    await binding.endOfFrame;
    _widget<SwitchListTile>().onChanged!(true);
    await binding.endOfFrame;
    _widget<DropdownButton<KoiCommandProtocol>>().onChanged!(
      KoiCommandProtocol.zpl,
    );
    await binding.endOfFrame;
    _widget<FilledButton>().onPressed!();
    await Future<void>.delayed(const Duration(seconds: 10));
    final status = _widget<SelectableText>().data;
    _report('screen', {'text': status});
  } on Object catch (error, stack) {
    _report('error', {'error': error.toString(), 'stack': stack.toString()});
  }
}
