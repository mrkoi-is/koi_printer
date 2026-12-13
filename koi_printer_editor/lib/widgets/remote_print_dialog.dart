import 'dart:async';

import 'package:koi_printer_editor/services/remote_print_client.dart';
import 'package:koi_printer_editor/services/remote_print_history.dart';
import 'package:koi_printer_editor/state/editor_state.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class RemotePrintDialog extends StatefulWidget {
  const RemotePrintDialog({super.key, this.client});
  final KoiRemotePrintClient? client;
  @override
  State<RemotePrintDialog> createState() => _RemotePrintDialogState();
}

class _RemotePrintDialogState extends State<RemotePrintDialog> {
  final _address = TextEditingController();
  late final KoiRemotePrintClient _client =
      widget.client ?? KoiRemotePrintClient();
  bool _busy = false;
  bool _loaded = false;
  bool _querying = false;
  bool _cancelRequested = false;
  String _status = '';
  PendingRemoteJob? _pending;
  bool _closed = false;
  bool get _active => mounted && !_closed;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final history = await RemotePrintHistory.read();
      if (!_active) return;
      setState(() {
        if (!_loaded || _pending?.id != history.pending?.id) {
          _address.text = history.address;
        }
        _pending = history.pending;
        _loaded = true;
      });
    } on Object catch (error) {
      if (_active) {
        setState(() {
          _loaded = false;
          _status = '无法读取待核对作业: $error';
        });
      }
    }
  }

  static Uri? _webSocketAddress(String text) {
    final uri = Uri.tryParse(
      text.startsWith('ws://') || text.startsWith('wss://')
          ? text
          : 'ws://$text',
    );
    return uri != null &&
            uri.host.isNotEmpty &&
            ['ws', 'wss'].contains(uri.scheme)
        ? uri
        : null;
  }

  Future<void> _confirmChecked() async {
    final id = _pending?.id;
    if (id == null || _busy) return;
    setState(() => _busy = true);
    try {
      await RemotePrintHistory.clear(id);
      if (_active) setState(() => _status = '已核对原作业，未发送新作业');
    } on Object catch (error) {
      if (_active) setState(() => _status = error.toString());
    } finally {
      if (_active) await _load();
      if (_active) setState(() => _busy = false);
    }
  }

  Future<void> _send() async {
    if (_busy || !_loaded || !_active) return;
    final prior = _pending;
    final query = prior != null;
    final state = context.read<EditorState>();
    final manifest = state.manifest;
    final protocol = state.targetProtocol;
    final expectedProfileId = query ? null : state.previewProfile?.id;
    final rasterize = !query && state.rasterizeLabelChinese ? true : null;
    if (!query && manifest.bindingErrors.isNotEmpty) {
      setState(() => _status = manifest.bindingErrors.join('\n'));
      return;
    }
    final text = _address.text.trim();
    final uri = _webSocketAddress(text);
    if (uri == null) {
      setState(() => _status = '请输入有效 WebSocket 地址');
      return;
    }
    final original = query ? _webSocketAddress(prior.address) : null;
    if (original != null &&
        prior?.receiverId == null &&
        uri.host != original.host) {
      setState(() => _status = '尚未记录接收端身份，请使用原主机地址查询原作业');
      return;
    }
    final job =
        prior ??
        (
          id: KoiRemotePrintClient.newRequestId(),
          address: uri.toString(),
          receiverId: null,
        );
    setState(() {
      _busy = true;
      _querying = query;
      _cancelRequested = false;
      _status = query ? '正在查询原作业' : '正在连接';
    });
    Future<void>? scopeWrite;
    Object? scopeError;
    try {
      await RemotePrintHistory.prepare(
        address: text,
        job: job,
        query: query,
        stopped: () => !_active || _cancelRequested,
      );
      if (!_active || _cancelRequested) {
        if (!query) await RemotePrintHistory.clear(job.id);
        if (_active) {
          setState(() => _status = query ? '已停止查单，原作业状态仍待核对' : '已取消');
        }
        return;
      }
      final result = await _client.send(
        uri,
        manifest,
        protocol: protocol,
        expectedProfileId: expectedProfileId,
        rasterizeLabelChinese: rasterize,
        queryOnly: query,
        requestId: job.id,
        receiverId: job.receiverId,
        onReceipt: (receipt) {
          final receiver = receipt['receiverId'];
          if (_active &&
              receiver is String &&
              receipt['expiresAt'] is String &&
              job.receiverId == null &&
              scopeWrite == null) {
            scopeWrite =
                RemotePrintHistory.bindReceiver((
                  id: job.id,
                  address: uri.toString(),
                  receiverId: receiver,
                )).catchError((Object error) {
                  scopeError = error;
                });
          }
        },
        onStatus: (status) {
          if (_active) {
            setState(
              () => _status = status == 'accepted' ? '已接收，等待打印机传输结果' : status,
            );
          }
        },
      );
      await scopeWrite;
      if (!_active) return;
      if (scopeError != null) {
        throw StateError('未能保存接收端身份: $scopeError');
      }
      final status = result['status'];
      final possibleOutput =
          result['mayHavePrinted'] == true ||
          (result['bytesSent'] as int? ?? 0) > 0;
      final provenZeroWrite =
          result['mayHavePrinted'] == false && result['bytesSent'] == 0;
      if (status == 'transferred' ||
          (provenZeroWrite && (status == 'failed' || status == 'cancelled'))) {
        await RemotePrintHistory.clear(job.id);
      }
      if (!_active) return;
      setState(() {
        final warning = possibleOutput ? '，可能已部分打印' : '';
        _status = switch (status) {
          'transferred' when result['confirmationLevel'] == 'device' =>
            '设备已确认 (${result['bytesSent']} bytes)',
          'transferred' => '已发送 · 已传输至打印机 (${result['bytesSent']} bytes)',
          'cancelled' => '已取消$warning',
          'failed' => '失败: ${result['error'] ?? status}$warning',
          _ when result['lookupCancelled'] == true => '已停止查单，原作业状态仍待核对',
          _ => '接收端无法确认此作业，可能已打印',
        };
      });
    } on Object catch (error) {
      if (_active) {
        setState(() {
          _status = '结果未确认: $error';
        });
      }
    } finally {
      if (_active) await _load();
      if (_active) {
        setState(() {
          _busy = false;
          _querying = false;
        });
      }
    }
  }

  void _detach() {
    if (_closed) return;
    _closed = true;
    final unsent = _client.connectingPrintId;
    unawaited(_client.close());
    if (unsent != null) {
      // Queue cleanup ahead of a new dialog's first read. If removal fails,
      // retaining the ID is safer than assuming the job was never sent.
      unawaited(RemotePrintHistory.clear(unsent).catchError((Object _) {}));
    }
  }

  @override
  void dispose() {
    _detach();
    _address.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) _detach();
    },
    child: AlertDialog(
      title: const Text('局域网打样'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('在手机示例中打开“接收打样”，选择打印机并复制接收地址。'),
            TextField(
              controller: _address,
              enabled: _loaded && !_busy,
              decoration: const InputDecoration(labelText: 'WebSocket 地址'),
            ),
            const SizedBox(height: 12),
            Text(_status),
            if (_pending != null && !_busy)
              SelectableText('请求 ID: ${_pending!.id}\n请查询原作业或核对出纸情况，避免重复打印。'),
            if (_busy) const LinearProgressIndicator(),
          ],
        ),
      ),
      actions: [
        if (_pending != null && !_busy)
          TextButton(
            onPressed: _confirmChecked,
            child: const Text('已核对出纸，解除限制'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
        if (_busy)
          TextButton(
            onPressed: _cancelRequested
                ? null
                : () {
                    _cancelRequested = true;
                    _client.cancel();
                    setState(
                      () => _status = _querying ? '正在停止查单' : '正在请求取消，等待回执',
                    );
                  },
            child: Text(_querying ? '停止查单' : '取消作业'),
          ),
        FilledButton(
          onPressed: _busy || !_loaded ? null : _send,
          child: Text(_pending != null ? '查询原作业' : '发送打样'),
        ),
      ],
    ),
  );
}
