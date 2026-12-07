import 'dart:async';

import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_example/src/print_target.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class KoiRemoteReceiverScreen extends StatefulWidget {
  const KoiRemoteReceiverScreen({
    super.key,
    this.createServer = KoiRemotePrintServer.new,
  });

  final KoiRemotePrintServer Function(KoiRemotePrintController) createServer;

  @override
  State<KoiRemoteReceiverScreen> createState() =>
      _KoiRemoteReceiverScreenState();
}

class _KoiRemoteReceiverScreenState extends State<KoiRemoteReceiverScreen> {
  KoiRemotePrintServer? _server;
  bool _starting = false;
  bool get _canConfigure => !_starting && _server == null;
  bool _label = false;
  KoiCommandProtocol _protocol = KoiCommandProtocol.tspl;
  String _message = '选择已在设置中连接的打印机，然后启动接收。';
  Future<void> _start() async {
    if (!_canConfigure) return;
    final manager = context.read<KoiPrinterManager>();
    final controller = createReceiverController(
      manager,
      label: _label,
      protocol: _protocol,
    );
    if (controller == null) {
      final target = boundPrinter(manager, label: _label);
      setState(() {
        _message = target?.isReady == true && _label
            ? '当前标签打印机配置不支持 ${_protocol.name.toUpperCase()}'
            : '请先在设置中连接目标打印机';
      });
      return;
    }
    final server = widget.createServer(controller);
    setState(() => _starting = true);
    try {
      final addresses = await server.start();
      if (!mounted) {
        await server.close();
        return;
      }
      setState(() {
        _server = server;
        _message = addresses.join('\n');
      });
    } on Object catch (error) {
      await server.close();
      if (mounted) setState(() => _message = error.toString());
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  @override
  void dispose() {
    unawaited(_server?.close());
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
            onPressed: _starting
                ? null
                : _server == null
                ? _start
                : () async {
                    await _server!.close();
                    if (mounted) {
                      setState(() {
                        _server = null;
                        _message = '已停止接收';
                      });
                    }
                  },
            child: Text(
              _starting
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

/// Pin the receiver to the printer selected at startup. A reconnect creates a
/// new session even if the adapter object is reused.
KoiRemotePrintController? createReceiverController(
  KoiPrinterManager manager, {
  required bool label,
  required KoiCommandProtocol protocol,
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
  if (label &&
      (targetProtocol == KoiCommandProtocol.escPos ||
          (targetProtocol == KoiCommandProtocol.zpl && profile == null) ||
          (profile != null && !profile.protocols.contains(targetProtocol)) ||
          (bindingProfileId != null && bindingProfileId != profile?.id))) {
    return null;
  }
  return KoiRemotePrintController(
    submit: (request) async {
      if (!identical(boundPrinter(manager, label: label), target) ||
          target.sessionId != session ||
          selectedProfileId() != bindingProfileId ||
          (label ? manager.labelProfile : manager.ticketProfile) != profile ||
          !target.isReady) {
        return const KoiPrintFailure(error: '打印机连接已变更，请重新启动接收');
      }
      if ((request.documents.first is KoiLabelDocument) != label) {
        return const KoiPrintFailure(error: '模板类型与接收目标不一致');
      }
      if (request.options.protocol != null &&
          request.options.protocol != targetProtocol) {
        return const KoiPrintFailure(error: '请求协议与接收目标不一致');
      }
      return manager.submit(
        KoiPrintRequest(
          jobId: request.jobId,
          documents: request.documents,
          data: request.data,
          options: request.options.copyWith(protocol: targetProtocol),
        ),
      );
    },
    cancel: manager.cancel,
  );
}
