import 'dart:async';

import 'package:koi_printer_editor/services/remote_print_client.dart';
import 'package:koi_printer_editor/state/editor_state.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  String _status = '';
  String? _pendingId;
  static const _pendingKey = 'koi_pending_remote_job';
  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _address.text = prefs.getString('koi_last_remote_ip') ?? '';
        _pendingId = prefs.getString(_pendingKey);
        _loaded = true;
      });
    }
  }

  Future<void> _clearPending(SharedPreferences prefs, String id) async {
    if (prefs.getString(_pendingKey) == id &&
        !await prefs.remove(_pendingKey)) {
      throw StateError('未能清除已核对的作业记录');
    }
    _pendingId = prefs.getString(_pendingKey);
  }

  Future<void> _confirmChecked() async {
    final id = _pendingId;
    if (id == null || _busy) return;
    setState(() => _busy = true);
    try {
      await _clearPending(await SharedPreferences.getInstance(), id);
      if (mounted) setState(() => _status = '已核对原作业，未发送新作业');
    } on Object catch (error) {
      if (mounted) setState(() => _status = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _send() async {
    if (_busy || !_loaded) return;
    final query = _pendingId != null;
    final state = context.read<EditorState>();
    if (!query && state.manifest.bindingErrors.isNotEmpty) {
      setState(() => _status = state.manifest.bindingErrors.join('\n'));
      return;
    }
    final text = _address.text.trim();
    final uri = Uri.tryParse(
      text.startsWith('ws://') || text.startsWith('wss://')
          ? text
          : 'ws://$text',
    );
    if (uri == null ||
        uri.host.isEmpty ||
        !['ws', 'wss'].contains(uri.scheme)) {
      setState(() => _status = '请输入有效 WebSocket 地址');
      return;
    }
    final manifest = state.manifest;
    final protocol = state.targetProtocol;
    final id = _pendingId ?? 'proof_${DateTime.now().microsecondsSinceEpoch}';
    setState(() {
      _busy = true;
      _status = query ? '正在查询原作业' : '正在连接';
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('koi_last_remote_ip', text);
      if (!query && !await prefs.setString(_pendingKey, id)) {
        throw StateError('未能保存请求 ID，已停止发送');
      }
      _pendingId = id;
      final result = await _client.send(
        uri,
        manifest,
        protocol: protocol,
        queryOnly: query,
        requestId: id,
        onStatus: (status) {
          if (mounted) {
            setState(
              () => _status = status == 'accepted' ? '已接收，等待打印机传输结果' : status,
            );
          }
        },
      );
      final status = result['status'];
      final possibleOutput =
          result['mayHavePrinted'] == true ||
          (result['bytesSent'] as int? ?? 0) > 0;
      if (status == 'transferred' ||
          (!possibleOutput && (status == 'failed' || status == 'cancelled'))) {
        await _clearPending(prefs, id);
      }
      if (!mounted) return;
      setState(() {
        final warning = possibleOutput ? '，可能已部分打印' : '';
        _status = switch (status) {
          'transferred' => '已传输至打印机 (${result['bytesSent']} bytes)',
          'cancelled' => '已取消$warning',
          'failed' => '失败: ${result['error'] ?? status}$warning',
          _ => '接收端无法确认此作业，可能已打印',
        };
      });
    } on Object catch (error) {
      if (mounted) {
        setState(() {
          _status = '结果未确认: $error';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _address.dispose();
    unawaited(_client.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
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
          if (_pendingId != null && !_busy)
            SelectableText('请求 ID: $_pendingId\n请查询原作业或核对出纸情况，避免重复打印。'),
          if (_busy) const LinearProgressIndicator(),
        ],
      ),
    ),
    actions: [
      if (_pendingId != null && !_busy)
        TextButton(
          onPressed: _confirmChecked,
          child: const Text('已核对出纸，解除限制'),
        ),
      TextButton(
        onPressed: _busy
            ? () {
                _client.cancel();
                setState(() => _status = '正在请求取消，等待回执');
              }
            : () => Navigator.pop(context),
        child: Text(_busy ? '取消作业' : '关闭'),
      ),
      FilledButton(
        onPressed: _busy || !_loaded ? null : _send,
        child: Text(_pendingId != null ? '查询原作业' : '发送打样'),
      ),
    ],
  );
}
