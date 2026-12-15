import 'dart:async';

import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_example/src/print_target.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';

class KoiRemoteReceiverScreen extends StatefulWidget {
  const KoiRemoteReceiverScreen({
    super.key,
    this.createServer = KoiRemotePrintServer.new,
    this.openReceiptStore,
    this.receiptRetention = const Duration(days: 30),
  });

  final KoiRemotePrintServer Function(KoiRemotePrintController) createServer;

  /// Injected stores are borrowed. Their owner manages their lifetime.
  final Future<KoiRemoteReceiptStore> Function()? openReceiptStore;
  final Duration receiptRetention;

  @override
  State<KoiRemoteReceiverScreen> createState() =>
      _KoiRemoteReceiverScreenState();
}

class _KoiRemoteReceiverScreenState extends State<KoiRemoteReceiverScreen> {
  KoiRemotePrintServer? _server;
  KoiRemoteFileReceiptStore? _ownedStore;
  bool _stopping = false;
  bool _starting = false;
  bool get _canConfigure => !_starting && !_stopping && _server == null;
  bool _label = false;
  KoiCommandProtocol _protocol = KoiCommandProtocol.tspl;
  String _message = '选择已在设置中连接的打印机，然后启动接收。';
  Future<void> _start() async {
    if (!_canConfigure) return;
    final manager = context.read<KoiPrinterManager>();
    setState(() => _starting = true);
    try {
      final open = widget.openReceiptStore;
      final receiptStore = open == null
          ? (_ownedStore = await openReceiverReceiptStore())
          : await open();
      if (!mounted) {
        await _release();
        return;
      }
      final controller = createReceiverController(
        manager,
        label: _label,
        protocol: _protocol,
        receiptStore: receiptStore,
        retention: widget.receiptRetention,
      );
      final startingServer = widget.createServer(
        controller ??
            KoiRemotePrintController(
              receiptStore: receiptStore,
              retention: widget.receiptRetention,
              submit: (_) async => const KoiPrintFailure(error: '目标打印机不可用'),
              cancel: (_) async {},
            ),
      );
      _server = startingServer;
      final addresses = await startingServer.start();
      if (!mounted) return;
      setState(() {
        _message = [
          if (controller == null) '目标打印机不可用，可查询原作业。连接后请重新启动接收。',
          ...addresses,
        ].join('\n');
      });
    } on Object catch (error) {
      await _release();
      if (mounted) setState(() => _message = error.toString());
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _release() async {
    final server = _server;
    final store = _ownedStore;
    _server = null;
    _ownedStore = null;
    try {
      await server?.close();
    } finally {
      await store?.close();
    }
  }

  Future<void> _stop() async {
    if (_stopping) return;
    if (mounted) setState(() => _stopping = true);
    var message = '已停止接收';
    try {
      await _release();
    } on Object catch (error, stack) {
      message = '停止接收失败，$error';
      if (!mounted) {
        FlutterError.reportError(
          FlutterErrorDetails(exception: error, stack: stack),
        );
      }
    }
    if (mounted) {
      setState(() {
        _stopping = false;
        _message = message;
      });
    }
  }

  @override
  void dispose() {
    unawaited(
      _release().catchError((Object error, StackTrace stack) {
        FlutterError.reportError(
          FlutterErrorDetails(exception: error, stack: stack),
        );
      }),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('接收局域网打样')),
    body: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          SwitchListTile(
            title: const Text('使用标签打印机'),
            value: _label,
            onChanged: !_canConfigure
                ? null
                : (value) => setState(() {
                    _label = value;
                    final profile = context
                        .read<KoiPrinterManager>()
                        .labelProfile;
                    if (_label &&
                        profile != null &&
                        !profile.protocols.contains(_protocol)) {
                      _protocol =
                          profile.protocols
                              .where(
                                (protocol) =>
                                    protocol != KoiCommandProtocol.escPos,
                              )
                              .firstOrNull ??
                          KoiCommandProtocol.tspl;
                    }
                  }),
          ),
          if (_label)
            DropdownButton<KoiCommandProtocol>(
              value: _protocol,
              items: const [
                DropdownMenuItem(
                  value: KoiCommandProtocol.tspl,
                  child: Text('TSPL'),
                ),
                DropdownMenuItem(
                  value: KoiCommandProtocol.cpcl,
                  child: Text('CPCL'),
                ),
                DropdownMenuItem(
                  value: KoiCommandProtocol.zpl,
                  child: Text('ZPL'),
                ),
              ],
              onChanged: _canConfigure
                  ? (v) => setState(() => _protocol = v!)
                  : null,
            ),
          SelectableText(_message),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _starting || _stopping
                ? null
                : _server == null
                ? _start
                : _stop,
            child: Text(
              _stopping
                  ? '正在停止…'
                  : _starting
                  ? '正在启动…'
                  : _server == null
                  ? '启动接收'
                  : '停止接收',
            ),
          ),
        ],
      ),
    ),
  );
}

/// Opens the example receiver's private database, separate from legacy JSON.
Future<KoiRemoteFileReceiptStore> openReceiverReceiptStore({
  Uri? directory,
}) async {
  final root = directory ?? (await getApplicationSupportDirectory()).uri;
  return KoiRemoteFileReceiptStore.open(
    root.resolve('koi-remote-receipts.sqlite3').toFilePath(),
  );
}

/// Pin the receiver to the printer selected at startup. A reconnect creates a
/// new session even if the adapter object is reused.
KoiRemotePrintController? createReceiverController(
  KoiPrinterManager manager, {
  required bool label,
  required KoiCommandProtocol protocol,
  KoiRemoteReceiptStore? receiptStore,
  Duration retention = const Duration(days: 30),
}) {
  final target = boundPrinter(manager, label: label);
  if (target == null || !target.isReady) return null;
  final session = target.sessionId;
  final targetProtocol = label ? protocol : KoiCommandProtocol.escPos;
  final profile = label ? manager.labelProfile : manager.ticketProfile;
  String? selectedProfileId() =>
      (label
              ? manager.storage.getLabelPrinter()
              : manager.storage.getTicketPrinter())
          ?.profileId;
  final bindingProfileId = selectedProfileId();
  final targetName =
      profile?.id ?? bindingProfileId ?? target.config?.deviceName;
  if (label &&
      (targetProtocol == KoiCommandProtocol.escPos ||
          (targetProtocol == KoiCommandProtocol.zpl && profile == null) ||
          (profile != null && !profile.protocols.contains(targetProtocol)) ||
          (bindingProfileId != null && bindingProfileId != profile?.id))) {
    return null;
  }
  return KoiRemotePrintController(
    receiptStore: receiptStore,
    targetId:
        '${targetProtocol.name}:${targetName ?? (label ? 'label' : 'ticket')}',
    retention: retention,
    submit: (request) async {
      if (!identical(boundPrinter(manager, label: label), target) ||
          target.sessionId != session ||
          selectedProfileId() != bindingProfileId ||
          (label ? manager.labelProfile : manager.ticketProfile) != profile ||
          !target.isReady) {
        return const KoiPrintFailure(error: '打印机连接已变更，请重新启动接收');
      }
      if ((request.program == null
              ? request.documents.first is KoiLabelDocument
              : request.program!.protocol != KoiCommandProtocol.escPos) !=
          label) {
        return const KoiPrintFailure(error: '模板类型与接收目标不一致');
      }
      if (request.options.protocol != null &&
          request.options.protocol != targetProtocol) {
        return const KoiPrintFailure(error: '请求协议与接收目标不一致');
      }
      if (request.expectedProfileId != null &&
          request.expectedProfileId != profile?.id) {
        return const KoiPrintFailure(error: '请求机型与接收目标不一致');
      }
      return manager.submit(
        KoiPrintRequest(
          jobId: request.jobId,
          program: request.program,
          documents: request.documents,
          data: request.data,
          onTransferProgress: request.onTransferProgress,
          expectedProfileId: request.expectedProfileId,
          options: request.options.copyWith(protocol: targetProtocol),
        ),
      );
    },
    cancel: manager.cancel,
  );
}
