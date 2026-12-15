import 'dart:async';

import 'package:koi_printer/koi_printer.dart';
import 'package:koi_printer_editor/services/remote_print_client.dart';
import 'package:koi_printer_editor/services/remote_print_history.dart';
import 'package:koi_printer_editor/state/editor_state.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class RemotePrintDialog extends StatefulWidget {
  const RemotePrintDialog({
    super.key,
    this.client,
    this.program,
    this.strict = false,
    this.firmware,
  });
  final KoiNativeProgram? program;
  final bool strict;
  final KoiFirmwareBinding? firmware;
  final KoiRemotePrintClient? client;
  @override
  State<RemotePrintDialog> createState() => _RemotePrintDialogState();
}

class _RemotePrintDialogState extends State<RemotePrintDialog> {
  final _address = TextEditingController();
  late final KoiRemotePrintClient _client =
      widget.client ?? KoiRemotePrintClient();
  bool _reviewing = false;
  bool _strict = false;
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
    _strict = widget.strict;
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
      final current = _pending!;
      if (current.receiverId != null) {
        final copies = await RemotePrintHistory.offline();
        final receipt = copies
            .where(
              (r) =>
                  r['requestId'] == id && r['receiverId'] == current.receiverId,
            )
            .firstOrNull;
        if (receipt != null && receipt['phase'] == 'unknown') {
          await _client.control(
            Uri.parse(current.address),
            id,
            'reviewed',
            receiverId: current.receiverId,
            receipt: receipt,
          );
        }
      }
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
    var manifest = state.manifest;
    final program = query ? null : widget.program;
    final protocol = program?.protocol ?? state.targetProtocol;
    final expectedProfileId = query ? null : state.previewProfile?.id;
    final rasterize = !query && state.rasterizeLabelChinese ? true : null;
    if (!query && program == null && manifest.bindingErrors.isNotEmpty) {
      setState(() => _status = manifest.bindingErrors.join('\n'));
      return;
    }
    final text = _address.text.trim();
    final uri = _webSocketAddress(text);
    if (uri == null) {
      setState(() => _status = '请输入有效 WebSocket 地址');
      return;
    }
    _cancelRequested = false;
    var confirmed = false;
    final profile = state.previewProfile;
    if (!query &&
        program == null &&
        (_strict ||
            profile?.supportsQrCode == false ||
            profile?.escPosCapabilities != null)) {
      setState(() => _busy = true);
      try {
        final source = manifest.document;
        final alternative = source is KoiTicketDocument && profile != null
            ? koiQrImageAlternative(source, profile)
            : null;
        if (_strict && profile == null) {
          setState(() => _status = '严格校验需要先选择目标机型');
          return;
        }
        final prepared = await KoiPreviewRenderer.prepare(
          document: alternative ?? source,
          profile: profile,
          data: manifest.mockData,
          options: KoiPrintOptions(
            compatibility: _strict
                ? KoiCompatibilityMode.strict
                : KoiCompatibilityMode.compatible,
            protocol: protocol,
            rasterizeLabelChinese: rasterize,
          ),
        );
        if (!mounted || !_active || _cancelRequested) return;
        // Firmware can only be resolved by the receiver. It must revalidate.
        final errors = prepared.diagnostics.where(
          (d) => d.isError && d.code != 'unknownFirmware',
        );
        if (errors.isNotEmpty) {
          setState(() => _status = errors.first.message);
          return;
        }
        final differences = prepared.diagnostics.where(
          (d) => d.code == 'previewFontDifference',
        );
        if (alternative != null || differences.isNotEmpty) {
          setState(() => _reviewing = true);
          final choice = await showDialog<String>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(alternative == null ? '确认字体预览差异' : '确认二维码转换'),
              content: SingleChildScrollView(
                child: Text(
                  alternative == null
                      ? differences.map((d) => d.message).toSet().join('\n')
                      : '目标机型不支持原生二维码。将以 UTF-8 位图发送，图形大小和传输量可能变化。原模板保持不变。',
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('取消'),
                ),
                if (alternative != null)
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, 'save'),
                    child: const Text('另存兼容模板'),
                  ),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, 'send'),
                  child: Text(alternative == null ? '发送原始指令' : '仅本次转换并发送'),
                ),
              ],
            ),
          );
          if (!_active || choice == null || _cancelRequested) return;
          if (alternative != null) {
            manifest = manifest.copyWith(document: alternative);
            if (choice == 'save') {
              await state.repository.save(
                manifest.copyWith(
                  id: KoiRemotePrintClient.newRequestId(),
                  name: '${manifest.name}（${profile!.name} 兼容版）',
                ),
              );
              if (_active) setState(() => _status = '已另存兼容模板，未发送作业');
              return;
            }
          } else {
            confirmed = true;
          }
        }
      } on Object catch (error) {
        if (_active) setState(() => _status = error.toString());
        return;
      } finally {
        if (_active) {
          setState(() {
            _busy = false;
            _reviewing = false;
          });
        }
      }
    }
    final original = query ? _webSocketAddress(prior.address) : null;
    if (original != null &&
        prior?.receiverId == null &&
        uri.host != original.host) {
      setState(() => _status = '尚未记录接收端身份，请使用原主机地址查询原作业');
      return;
    }
    final id = prior?.id ?? KoiRemotePrintClient.newRequestId();
    String? receiver;
    if (program != null) {
      setState(() => _busy = true);
      try {
        final capabilities = await _client.control(uri, id, 'capabilities');
        if (!_active) return;
        receiver = capabilities['receiverId'] as String;
        final strict = _strict || capabilities['strict'] == true;
        if (strict && (profile == null || program.ambiguousReplies)) {
          throw StateError('严格模式要求核实目标机型和回包归属');
        }
        final issues = profile == null
            ? const <KoiDiagnostic>[]
            : program.checkTarget(
                profile,
                firmware: widget.firmware,
                mode: strict
                    ? KoiCompatibilityMode.strict
                    : KoiCompatibilityMode.compatible,
              );
        if (issues.any((d) => d.isError)) throw StateError(issues.join('\n'));
        if (!mounted) return;
        confirmed =
            await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('确认原生作业'),
                content: Text(
                  '模拟预览无法完整还原设备行为，按原始指令发送 ${program.bytes.length} 字节。'
                  '\n${issues.join("\n")}${program.ambiguousReplies ? "\n整批保留回包，无法逐条归属" : ""}',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('取消'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('发送原始指令'),
                  ),
                ],
              ),
            ) ??
            false;
        if (!confirmed || !_active || _cancelRequested) return;
      } on Object catch (error) {
        if (_active) setState(() => _status = error.toString());
        return;
      } finally {
        if (_active) setState(() => _busy = false);
      }
    }
    final job =
        prior ??
        (
          id: id,
          address: uri.toString(),
          receiverId: receiver,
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
        program: program,
        protocol: protocol,
        strictCompatibility: !query && _strict,
        previewDifferencesConfirmed: confirmed,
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
      if (result['protocolVersion'] == 2 &&
          result['generation'] != null &&
          result['lookupCancelled'] != true) {
        try {
          await RemotePrintHistory.cache(result);
          if (result['replies'] != null && result['synced'] != true) {
            await _client.control(
              uri,
              job.id,
              'synced',
              receiverId: result['receiverId'] as String,
              receipt: result,
            );
          }
        } on Object catch (error) {
          if (_active) setState(() => _status = '已保留查单信息，待补同步 $error');
          return;
        }
      }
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

  String _stepDescription(Map<String, dynamic> command) =>
      switch (command['execution']) {
        'diagnostic' => '回包校验失败',
        'received' => '已收到完整回包',
        'unverified' => '已收到回包，完整性未知',
        'batch' => '整批回包，归属未知',
        'transferred' => '已传输，无直接响应',
        'missing' => '已传输，未收到回包',
        'notSent' => '未发送',
        'unknown' => '传输结果未知',
        _ => command['expectsReply'] == true ? '请求回包' : '无直接响应',
      };

  Future<void> _history() async {
    try {
      var damaged = 0;
      void warn() {
        damaged++;
      }

      final copies = await RemotePrintHistory.offline(onDamaged: warn);
      final deferred = await RemotePrintHistory.deferred(onDamaged: warn);
      if (!mounted || !_active) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('打样历史与回包诊断'),
          content: SizedBox(
            width: 540,
            height: 360,
            child: ListView(
              children: [
                if (damaged > 0)
                  Text('有 $damaged 条本地记录损坏，已保留。请按原作业 ID 查单，避免重复打样。'),
                if (copies.isEmpty && deferred.isEmpty && damaged == 0)
                  const Text('暂无本地记录'),
                for (final job in deferred)
                  TextButton(
                    onPressed: _pending != null
                        ? null
                        : () async {
                            await RemotePrintHistory.restore(job);
                            if (ctx.mounted) Navigator.pop(ctx);
                          },
                    child: Text('恢复查单 ${job.id}'),
                  ),
                for (final item in copies)
                  ExpansionTile(
                    title: Text('${item["requestId"]} · ${item["phase"]}'),
                    subtitle: Text(
                      '${item["receiverId"]} · ${item["bytesSent"]} bytes',
                    ),
                    children: [
                      for (final (i, command)
                          in ((item['commands'] as List?) ?? [])
                              .cast<Map<String, dynamic>>()
                              .indexed)
                        Text(
                          '${i + 1}. ${command["id"]} · ${_stepDescription(command)}',
                        ),
                      for (final r in koiDecodeReplies(item))
                        SelectableText(
                          '${r.truncated ? "仅保留前缀 · " : ""}${r.batch ? "整批未归属" : "第 ${r.step! + 1} 条"} · '
                          '${r.rejected ? "已拒绝，仅供诊断" : r.integrity.name} · ${r.rawBytes.length} bytes\n'
                          '${r.rawBytes.map((b) => b.toRadixString(16).padLeft(2, "0")).join(" ")}',
                        ),
                    ],
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('关闭'),
            ),
          ],
        ),
      );
      if (_active) await _load();
    } on Object catch (error) {
      if (_active) setState(() => _status = error.toString());
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) _detach();
    },
    child: AlertDialog(
      title: Row(
        children: [
          const Expanded(child: Text('局域网打样')),
          IconButton(
            onPressed: _busy ? null : _history,
            tooltip: '历史与回包',
            icon: const Icon(Icons.history),
          ),
        ],
      ),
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
            if (_pending == null)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                value: _strict,
                onChanged: _busy
                    ? null
                    : (value) => setState(() => _strict = value ?? false),
                title: const Text('严格校验机型与固件'),
                subtitle: const Text('接收端无法验证时，停止本次打样'),
              ),
            Text(_status),
            if (_pending != null && !_busy)
              SelectableText('请求 ID: ${_pending!.id}\n请查询原作业或核对出纸情况，避免重复打印。'),
            if (_busy && !_reviewing) const LinearProgressIndicator(),
          ],
        ),
      ),
      actions: [
        if (_pending != null && !_busy)
          TextButton(
            onPressed: () async {
              try {
                await RemotePrintHistory.defer(_pending!);
                if (_active) await _load();
              } on Object catch (error) {
                if (_active) setState(() => _status = error.toString());
              }
            },
            child: const Text('保留查单，另开作业'),
          ),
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
