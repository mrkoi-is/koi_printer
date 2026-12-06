import 'dart:async';

import 'package:flutter/material.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:provider/provider.dart';

class KoiRemoteReceiverScreen extends StatefulWidget {
  const KoiRemoteReceiverScreen({super.key});
  @override
  State<KoiRemoteReceiverScreen> createState() =>
      _KoiRemoteReceiverScreenState();
}

class _KoiRemoteReceiverScreenState extends State<KoiRemoteReceiverScreen> {
  KoiRemotePrintServer? _server;
  bool _label = false;
  KoiCommandProtocol _protocol = KoiCommandProtocol.tspl;
  String _message = '选择已在设置中连接的打印机，然后启动接收。';
  Future<void> _start() async {
    final manager = context.read<KoiPrinterManager>();
    final target = _label ? manager.labelAdapter : manager.ticketAdapter;
    if (target?.isReady != true) {
      setState(() => _message = '请先在设置中连接目标打印机');
      return;
    }
    final label = _label;
    final protocol = _protocol;
    final server = KoiRemotePrintServer(
      KoiRemotePrintController(
        submit: (request) {
          final isLabel = request.documents.first is KoiLabelDocument;
          if (isLabel != label) {
            return Future.value(const KoiPrintFailure(error: '模板类型与接收目标不一致'));
          }
          final targetProtocol = label ? protocol : KoiCommandProtocol.escPos;
          if (request.options.protocol != null &&
              request.options.protocol != targetProtocol) {
            return Future.value(const KoiPrintFailure(error: '请求协议与接收目标不一致'));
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
      ),
    );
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
            onChanged: _server == null
                ? (v) => setState(() => _label = v)
                : null,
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
              ],
              onChanged: _server == null
                  ? (v) => setState(() => _protocol = v!)
                  : null,
            ),
          SelectableText(_message),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _server == null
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
            child: Text(_server == null ? '启动接收' : '停止接收'),
          ),
        ],
      ),
    ),
  );
}
