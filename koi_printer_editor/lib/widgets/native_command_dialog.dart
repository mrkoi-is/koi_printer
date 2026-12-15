import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:material_ui/material_ui.dart';

typedef _NativeCommandEntry = ({
  KoiNativeCommand command,
  List<String> values,
  Uint8List bytes,
  KoiZplSyntax syntax,
  KoiCpclSyntax cpclSyntax,
});

class NativeCommandDialog extends StatefulWidget {
  const NativeCommandDialog({
    super.key,
    required this.initialProtocol,
    this.profile,
    this.onProof,
    this.firmware,
  });

  final void Function(KoiNativeProgram, bool, KoiFirmwareBinding?)? onProof;
  final KoiPrinterProfile? profile;
  final KoiFirmwareBinding? firmware;

  final KoiCommandProtocol initialProtocol;

  @override
  State<NativeCommandDialog> createState() => _NativeCommandDialogState();
}

class _NativeCommandDialogState extends State<NativeCommandDialog> {
  static const _maxPreviewBytes = 1024;

  late KoiCommandProtocol _protocol;
  bool _useSgd = false;
  bool _strict = false;
  KoiFirmwareBinding? _manual;
  KoiFirmwareBinding? get _firmware => widget.firmware ?? _manual;

  Future<void> _bind() async {
    final profile = widget.profile;
    if (profile == null || widget.firmware != null) return;
    var model = _manual?.model ?? '';
    var device = _manual?.deviceId ?? '';
    var version = _manual?.version ?? '';
    final binding = await showDialog<KoiFirmwareBinding>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('预检目标 · ${profile.name}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('仅用于当前窗口预检，接收端将按实际设备重新核实。'),
              TextFormField(
                initialValue: device,
                decoration: const InputDecoration(labelText: '设备标识'),
                onChanged: (value) => device = value.trim(),
              ),
              TextFormField(
                initialValue: model,
                decoration: const InputDecoration(labelText: '制造商机型'),
                onChanged: (value) => model = value.trim(),
              ),
              TextFormField(
                initialValue: version,
                decoration: const InputDecoration(labelText: '固件版本'),
                onChanged: (value) => version = value.trim(),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              if (device.isEmpty || model.isEmpty || version.isEmpty) return;
              Navigator.pop(
                ctx,
                KoiFirmwareBinding(
                  deviceId: device,
                  model: model,
                  profileId: profile.id,
                  version: version,
                  source: KoiFirmwareSource.manual,
                  confirmedAt: DateTime.now().toUtc(),
                ),
              );
            },
            child: const Text('已人工核实'),
          ),
        ],
      ),
    );
    if (mounted && binding != null) setState(() => _manual = binding);
  }

  late List<KoiNativeCommand> _available;
  KoiNativeCommand? _selected;
  final _search = TextEditingController();
  final _programs = <(KoiCommandProtocol, bool), List<_NativeCommandEntry>>{};
  final _sgdFramingByProtocol = <KoiCommandProtocol, KoiSgdFraming>{};
  KoiSgdFraming get _sgdFraming =>
      _sgdFramingByProtocol[_protocol] ?? KoiSgdFraming.crLf;
  final _zplSyntaxFields = ['5E', '7E', '2C'];
  KoiZplMeasurementUnit _initialZplMeasurementUnit = KoiZplMeasurementUnit.dots;
  var _initialZplSyntax = const KoiZplSyntax.standard();
  var _initialCpclKey = '21';
  KoiCpclLineMode _initialCpclLineMode = KoiCpclLineMode.crLf;
  var _initialCpclSyntax = const KoiCpclSyntax.standard();
  var _values = <String>[];
  String? _error;
  int _fieldGeneration = 0;
  int _importGeneration = 0;

  List<_NativeCommandEntry> get _program =>
      _programs.putIfAbsent((_protocol, _useSgd), () => []);

  bool get _usesZplSyntax => _protocol == KoiCommandProtocol.zpl && !_useSgd;
  bool get _usesCpclSyntax => _protocol == KoiCommandProtocol.cpcl && !_useSgd;

  bool get _offersSgd =>
      _protocol == KoiCommandProtocol.zpl ||
      _protocol == KoiCommandProtocol.cpcl;

  @override
  void initState() {
    super.initState();
    _setProtocol(widget.initialProtocol);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _setProtocol(KoiCommandProtocol protocol) {
    _protocol = protocol;
    _setSgdMode(false);
  }

  void _setSgdMode(bool enabled) {
    _useSgd = enabled;
    _search.clear();
    _available = enabled
        ? KoiNativeCommandCatalog.forZebraSgd(_protocol)
        : KoiNativeCommandCatalog.forProtocol(_protocol);
    _select(_available.first);
  }

  List<KoiNativeCommand> get _matchingCommands {
    final query = _search.text.trim().toLowerCase();
    if (query.isEmpty) return _available;
    return _available
        .where(
          (command) =>
              command.id.toLowerCase().contains(query) ||
              command.label.toLowerCase().contains(query),
        )
        .toList(growable: false);
  }

  void _select(KoiNativeCommand? command) {
    _selected = command;
    _values = [
      for (final argument in command?.arguments ?? const <KoiNativeArgument>[])
        argument.example,
    ];
    _fieldGeneration++;
    _error = null;
  }

  void _reuse(_NativeCommandEntry entry) {
    _search.text = entry.command.id;
    _select(entry.command);
    _values = entry.command.editableValues(entry.values).toList();
  }

  void _addCommand() {
    final selected = _selected;
    if (selected == null) return;
    try {
      final values = List<String>.unmodifiable(_values);
      final previous = _program.lastOrNull;
      if (previous != null) {
        final separate = selected.requiresSeparateTransmission
            ? selected
            : previous.command;
        if (separate.requiresSeparateTransmission) {
          throw FormatException('${separate.id} 必须单独发送，请另建序列');
        }
      }
      final entry = _encodeEntry(
        selected,
        values,
        previous?.syntax ?? _initialZplSyntax,
        previous?.cpclSyntax ?? _initialCpclSyntax,
      );
      setState(() {
        _program.add(entry);
        _error = null;
      });
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  _NativeCommandEntry _encodeEntry(
    KoiNativeCommand command,
    List<String> values,
    KoiZplSyntax syntax,
    KoiCpclSyntax cpclSyntax,
  ) {
    final request = command.encodeRequest(
      values,
      zplSyntax: syntax,
      cpclSyntax: cpclSyntax,
    );
    return (
      command: command,
      values: values,
      bytes: request.bytes,
      syntax: request.zplSyntax,
      cpclSyntax: request.cpclSyntax,
    );
  }

  List<_NativeCommandEntry> _reencode(
    Iterable<_NativeCommandEntry> entries,
    KoiZplSyntax initialZplSyntax,
    KoiCpclSyntax initialCpclSyntax,
  ) {
    final reencoded = <_NativeCommandEntry>[];
    var syntax = initialZplSyntax;
    var cpclSyntax = initialCpclSyntax;
    for (final entry in entries) {
      try {
        final frame = _encodeEntry(
          entry.command,
          entry.values,
          syntax,
          cpclSyntax,
        );
        syntax = frame.syntax;
        cpclSyntax = frame.cpclSyntax;
        reencoded.add(frame);
      } on FormatException catch (error) {
        throw FormatException('${entry.command.id} · ${error.message}');
      }
    }
    return reencoded;
  }

  void _removeCommand(int index) {
    try {
      final program = _program;
      final previous = index == 0 ? null : program[index - 1];
      final suffix = _usesZplSyntax || _usesCpclSyntax
          ? _reencode(
              program.skip(index + 1),
              previous?.syntax ?? _initialZplSyntax,
              previous?.cpclSyntax ?? _initialCpclSyntax,
            )
          : program.skip(index + 1).toList();
      setState(() {
        program.replaceRange(index, program.length, suffix);
        _error = null;
      });
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  void _applyInitialZplSyntax() {
    try {
      final bytes = <int>[];
      for (final field in _zplSyntaxFields) {
        final text = field.trim();
        if (!RegExp(r'^[0-9a-fA-F]{2}$').hasMatch(text)) {
          throw const FormatException('起始语法每项须为两位十六进制');
        }
        bytes.add(int.parse(text, radix: 16));
      }
      final syntax = KoiZplSyntax(
        formatPrefix: bytes[0],
        controlPrefix: bytes[1],
        delimiter: bytes[2],
        measurementUnit: _initialZplMeasurementUnit,
      );
      final program = _reencode(_program, syntax, _initialCpclSyntax);
      setState(() {
        _initialZplSyntax = syntax;
        _program.replaceRange(0, _program.length, program);
        _error = null;
      });
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  void _applyInitialCpclSyntax() {
    try {
      final text = _initialCpclKey.trim();
      if (!RegExp(r'^[0-9a-fA-F]{2}$').hasMatch(text)) {
        throw const FormatException('CPCL 起始字节须为两位十六进制');
      }
      final syntax = KoiCpclSyntax(
        startKey: int.parse(text, radix: 16),
        lineMode: _initialCpclLineMode,
      );
      final program = _reencode(_program, _initialZplSyntax, syntax);
      setState(() {
        _initialCpclSyntax = syntax;
        _program.replaceRange(0, _program.length, program);
        _error = null;
      });
    } on FormatException catch (error) {
      setState(() => _error = error.message);
    }
  }

  KoiNativeProgram _snapshot() => KoiNativeProgram(
    protocol: _protocol,
    framing: _useSgd ? _sgdFraming : null,
    instructions: _program.map((e) => (e.command.id, e.values)),
    zpl: _usesZplSyntax ? _initialZplSyntax : const KoiZplSyntax.standard(),
    cpcl: _usesCpclSyntax ? _initialCpclSyntax : const KoiCpclSyntax.standard(),
  );

  Future<void> _copySequence() async {
    final text = jsonEncode(_snapshot());
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已复制可重新导入的指令序列 JSON')),
    );
  }

  Future<void> _pasteSequence() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    try {
      final saved = KoiNativeProgram.fromJson(jsonDecode(data?.text ?? ''));
      final sgd = saved.framing != null;
      if (_programs[(saved.protocol, sgd)]?.isNotEmpty ?? false) {
        throw const FormatException('目标序列已有指令，请先清空或重新打开窗口');
      }
      // Validate the entire input before changing the current document.
      setState(() {
        _importGeneration++;
        _protocol = saved.protocol;
        _setSgdMode(sgd);
        if (saved.framing case final framing?) {
          _sgdFramingByProtocol[_protocol] = framing;
        } else if (_usesZplSyntax) {
          _initialZplSyntax = saved.zpl;
          _initialZplMeasurementUnit = saved.zpl.measurementUnit;
          _zplSyntaxFields.setAll(0, [
            for (final byte in [
              saved.zpl.formatPrefix,
              saved.zpl.controlPrefix,
              saved.zpl.delimiter,
            ])
              _hex([byte]),
          ]);
        } else if (_usesCpclSyntax) {
          _initialCpclSyntax = saved.cpcl;
          _initialCpclLineMode = saved.cpcl.lineMode;
          _initialCpclKey = _hex([saved.cpcl.startKey]);
        }
        _program.addAll(
          saved.steps.map(
            (e) => (
              command: e.command,
              values: e.values,
              bytes: e.request.bytes,
              syntax: e.request.zplSyntax,
              cpclSyntax: e.request.cpclSyntax,
            ),
          ),
        );
        _reuse(_program.first);
      });
    } on FormatException catch (e) {
      setState(() => _error = '导入失败 · ${e.message}');
    }
  }

  String _hex(Iterable<int> bytes) => bytes
      .map((byte) => byte.toRadixString(16).padLeft(2, '0').toUpperCase())
      .join(' ');

  String _unitLabel(KoiZplMeasurementUnit unit) => switch (unit) {
    KoiZplMeasurementUnit.dots => '点',
    KoiZplMeasurementUnit.inches => '英寸',
    KoiZplMeasurementUnit.millimeters => '毫米',
  };

  String _previewHex() {
    final lines = <String>[];
    var remaining = _maxPreviewBytes;
    for (final entry in _program) {
      if (remaining <= 0) break;
      lines.add(_hex(entry.bytes.take(remaining)));
      remaining -= entry.bytes.length;
    }
    return lines.join('\n');
  }

  String _protocolLabel(KoiCommandProtocol protocol) => switch (protocol) {
    KoiCommandProtocol.escPos => 'ESC/POS',
    KoiCommandProtocol.tspl => 'TSPL',
    KoiCommandProtocol.cpcl => 'CPCL',
    KoiCommandProtocol.zpl => 'ZPL II',
  };

  @override
  Widget build(BuildContext context) {
    final sgdBytes =
        _useSgd && _program.isNotEmpty && _sgdFraming != KoiSgdFraming.crLf
        ? _sgdFraming
              .encode(_program.map((entry) => (entry.command, entry.values)))
              .bytes
        : null;
    final profile = widget.profile;
    final issues = _program.isEmpty
        ? const <KoiDiagnostic>[]
        : profile != null
        ? _snapshot().checkTarget(profile, firmware: _firmware)
        : _protocol == KoiCommandProtocol.cpcl && !_useSgd
        ? _snapshot().sgdConflicts(KoiCompatibilityMode.compatible).toList()
        : const <KoiDiagnostic>[];
    final blocked = issues.any((d) => d.isError);
    final unknown =
        _program.isNotEmpty &&
        (profile == null ||
            _snapshot().ambiguousReplies ||
            _snapshot()
                .checkTarget(
                  profile,
                  firmware: _firmware,
                  mode: KoiCompatibilityMode.strict,
                )
                .any((d) => d.isError));
    final trace = _program.isEmpty
        ? null
        : KoiPreviewRenderer.nativeTrace(
            _snapshot(),
            firmware: profile != null && _firmware?.profileId == profile.id
                ? _firmware
                : null,
          );
    final totalBytes =
        sgdBytes?.length ??
        _program.fold<int>(
          0,
          (size, entry) => size + entry.bytes.length,
        );
    final selected = _selected;
    final unit =
        (_program.lastOrNull?.syntax ?? _initialZplSyntax).measurementUnit;
    return AlertDialog(
      title: Row(
        children: [
          const Expanded(child: Text('原生指令')),
          if (widget.onProof != null) ...[
            IconButton(
              tooltip:
                  '预检目标 · ${profile?.name ?? "未选择机型"} · ${_firmware?.version ?? "固件待核实"}',
              onPressed: profile == null || widget.firmware != null
                  ? null
                  : _bind,
              icon: const Icon(Icons.settings),
            ),
            TextButton(
              onPressed: () => setState(() => _strict = !_strict),
              child: Text(_strict ? '严格模式' : '兼容模式'),
            ),
          ],
          IconButton(
            tooltip: '从剪贴板导入序列 JSON',
            onPressed: _pasteSequence,
            icon: const Icon(Icons.content_paste),
          ),
          IconButton(
            tooltip: '复制序列 JSON（包含参数）',
            onPressed: _program.isEmpty ? null : _copySequence,
            icon: const Icon(Icons.data_object),
          ),
        ],
      ),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButton<KoiCommandProtocol>(
                isExpanded: true,
                value: _protocol,
                items: [
                  for (final protocol in KoiCommandProtocol.values)
                    DropdownMenuItem(
                      value: protocol,
                      child: Text(_protocolLabel(protocol)),
                    ),
                ],
                onChanged: (protocol) {
                  if (protocol != null) setState(() => _setProtocol(protocol));
                },
              ),
              if (_offersSgd)
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilterChip(
                    label: const Text('Zebra SGD'),
                    selected: _useSgd,
                    onSelected: (enabled) =>
                        setState(() => _setSgdMode(enabled)),
                  ),
                ),
              if (_useSgd)
                DropdownButton<KoiSgdFraming>(
                  isExpanded: true,
                  value: _sgdFraming,
                  items: const [
                    DropdownMenuItem(
                      value: KoiSgdFraming.crLf,
                      child: Text('逐条发送 · CR/LF 结束'),
                    ),
                    DropdownMenuItem(
                      value: KoiSgdFraming.space,
                      child: Text('逐条发送 · 空格结束'),
                    ),
                    DropdownMenuItem(
                      value: KoiSgdFraming.batch,
                      child: Text('批量发送 · ! U … END'),
                    ),
                  ],
                  onChanged: (framing) {
                    if (framing == null) return;
                    setState(() => _sgdFramingByProtocol[_protocol] = framing);
                  },
                ),
              if (_usesZplSyntax)
                ExpansionTile(
                  key: ValueKey((_protocol, _importGeneration)),
                  title: const Text('起始 ZPL 语法'),
                  subtitle: Text(
                    '${_hex([
                      _initialZplSyntax.formatPrefix,
                      _initialZplSyntax.controlPrefix,
                      _initialZplSyntax.delimiter,
                    ])} · ${_unitLabel(_initialZplSyntax.measurementUnit)}',
                  ),
                  tilePadding: EdgeInsets.zero,
                  children: [
                    Row(
                      children: [
                        for (final (index, label) in const [
                          '格式前缀',
                          '控制前缀',
                          '参数分隔符',
                        ].indexed)
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: TextFormField(
                                initialValue: _zplSyntaxFields[index],
                                decoration: InputDecoration(labelText: label),
                                onChanged: (value) =>
                                    _zplSyntaxFields[index] = value,
                              ),
                            ),
                          ),
                      ],
                    ),
                    DropdownButtonFormField<KoiZplMeasurementUnit>(
                      initialValue: _initialZplMeasurementUnit,
                      decoration: const InputDecoration(labelText: '起始测量单位'),
                      items: [
                        for (final candidate in KoiZplMeasurementUnit.values)
                          DropdownMenuItem(
                            value: candidate,
                            child: Text(_unitLabel(candidate)),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) _initialZplMeasurementUnit = value;
                      },
                    ),
                    TextButton(
                      onPressed: _applyInitialZplSyntax,
                      child: const Text('应用起始设置'),
                    ),
                  ],
                ),
              if (_usesCpclSyntax)
                ExpansionTile(
                  key: ValueKey((_protocol, _importGeneration)),
                  title: const Text('起始 CPCL 语法'),
                  subtitle: Text(
                    '${_hex([_initialCpclSyntax.startKey])} · '
                    '${_initialCpclSyntax.lineMode.commandValue}',
                  ),
                  tilePadding: EdgeInsets.zero,
                  children: [
                    TextFormField(
                      initialValue: _initialCpclKey,
                      decoration: const InputDecoration(labelText: '会话起始字节'),
                      onChanged: (value) => _initialCpclKey = value,
                    ),
                    DropdownButtonFormField<KoiCpclLineMode>(
                      isExpanded: true,
                      initialValue: _initialCpclLineMode,
                      decoration: const InputDecoration(labelText: '行结束模式'),
                      items: [
                        for (final mode in KoiCpclLineMode.values)
                          DropdownMenuItem(
                            value: mode,
                            child: Text(mode.commandValue),
                          ),
                      ],
                      onChanged: (mode) {
                        if (mode != null) {
                          setState(() => _initialCpclLineMode = mode);
                        }
                      },
                    ),
                    TextButton(
                      onPressed: _applyInitialCpclSyntax,
                      child: const Text('应用起始字节'),
                    ),
                  ],
                ),
              TextField(
                controller: _search,
                decoration: const InputDecoration(labelText: '查找指令'),
                onChanged: (value) => setState(() {
                  final matches = _matchingCommands;
                  final query = value.trim();
                  final exact =
                      matches
                          .where((command) => command.id == query)
                          .firstOrNull ??
                      matches
                          .where(
                            (command) =>
                                command.id.toLowerCase() == query.toLowerCase(),
                          )
                          .firstOrNull;
                  final selection =
                      exact ??
                      (matches.contains(_selected)
                          ? _selected
                          : matches.firstOrNull);
                  if (selection != _selected) _select(selection);
                }),
              ),
              if (selected == null) const Text('没有匹配的指令'),
              DropdownButton<KoiNativeCommand>(
                isExpanded: true,
                value: selected,
                items: [
                  for (final command in _matchingCommands)
                    DropdownMenuItem(
                      value: command,
                      child: Text('${command.id} · ${command.label}'),
                    ),
                ],
                onChanged: (command) {
                  if (command != null) setState(() => _select(command));
                },
              ),
              if (_useSgd && selected?.id == 'do device.unpause')
                const Text('恢复打印使用 do device.unpause。不要改成 device.pause。'),
              if (selected?.deviceOperation == true) const Text('设备管理指令'),
              if (selected?.expectsReplyFor(_values) == true)
                const Text('设备会返回响应'),
              for (final (index, argument)
                  in (selected?.arguments ?? const <KoiNativeArgument>[])
                      .indexed)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: argument.choices.isEmpty
                      ? TextFormField(
                          key: ValueKey((_fieldGeneration, index)),
                          initialValue: _values[index],
                          decoration: InputDecoration(
                            labelText: argument.label,
                            hintText: argument.canOmitNumber
                                ? '留空使用设备默认值'
                                : null,
                            suffixText: argument.usesZplMeasurementUnit
                                ? _unitLabel(unit)
                                : null,
                          ),
                          maxLines: argument.isMultiline ? 4 : 1,
                          keyboardType: argument.isMultiline
                              ? TextInputType.multiline
                              : argument.minimum == null
                              ? TextInputType.text
                              : TextInputType.numberWithOptions(
                                  signed: argument.minimum! < 0,
                                  decimal:
                                      argument.fractionDigits > 0 ||
                                      (argument.usesZplMeasurementUnit &&
                                          unit != KoiZplMeasurementUnit.dots),
                                ),
                          onChanged: (value) => _values[index] = value,
                        )
                      : DropdownButtonFormField<String>(
                          key: ValueKey((_fieldGeneration, index)),
                          initialValue: _values[index],
                          decoration: InputDecoration(
                            labelText: argument.label,
                          ),
                          items: [
                            for (final choice in argument.choices)
                              DropdownMenuItem(
                                value: choice,
                                child: Text(
                                  choice.isEmpty
                                      ? (_useSgd ? '空字符串 ""' : '省略')
                                      : choice,
                                ),
                              ),
                          ],
                          onChanged: (value) {
                            if (value != null) {
                              final hadReply = selected!.expectsReplyFor(
                                _values,
                              );
                              _values[index] = value;
                              if (selected.expectsReplyFor(_values) !=
                                  hadReply) {
                                setState(() {});
                              }
                            }
                          },
                        ),
                ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton(
                  onPressed: selected == null ? null : _addCommand,
                  child: const Text('添加到序列'),
                ),
              ),
              if (_error case final error?)
                Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              if (_program.isNotEmpty) ...[
                const Divider(),
                for (final (index, entry) in _program.indexed)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(entry.command.id),
                    subtitle: trace == null ? null : Text(trace[index]),
                    onTap: () => setState(() => _reuse(entry)),
                    trailing: IconButton(
                      tooltip: '移除此条指令',
                      icon: const Icon(Icons.close),
                      onPressed: () => _removeCommand(index),
                    ),
                  ),
                if (profile != null && !blocked)
                  const Text('原生序列仅核对已知限制，设备效果仍需确认'),
                for (final issue in issues.where(
                  (d) => d.code != 'unverifiedRaw',
                ))
                  Text(
                    '${issue.path} · ${issue.message}',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                SelectableText(
                  sgdBytes == null
                      ? _previewHex()
                      : _hex(sgdBytes.take(_maxPreviewBytes)),
                  style: const TextStyle(fontFamily: 'monospace'),
                ),
                if (totalBytes > _maxPreviewBytes)
                  Text('预览前 $_maxPreviewBytes 字节，共 $totalBytes 字节'),
              ],
            ],
          ),
        ),
      ),
      actions: [
        if (widget.onProof != null)
          TextButton(
            onPressed: totalBytes == 0 || blocked || (_strict && unknown)
                ? null
                : () => widget.onProof!(_snapshot(), _strict, _firmware),
            child: const Text('原生打样'),
          ),
        TextButton(
          onPressed: Navigator.of(context).pop,
          child: const Text('关闭'),
        ),
        FilledButton(
          onPressed: totalBytes == 0 || blocked
              ? null
              : () async {
                  if (_strict && unknown) {
                    final approved = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('支持情况未核实'),
                        content: const Text('本次仅导出原始字节，严格模式仍禁止发送。'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(ctx, false),
                            child: const Text('取消'),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(ctx, true),
                            child: const Text('确认导出'),
                          ),
                        ],
                      ),
                    );
                    if (approved != true || !context.mounted) return;
                  }
                  final wire = sgdBytes == null
                      ? _program.map((entry) => _hex(entry.bytes)).join('\n')
                      : _hex(sgdBytes);
                  await Clipboard.setData(ClipboardData(text: wire));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('已复制十六进制指令')),
                    );
                  }
                },
          child: const Text('复制指令字节'),
        ),
      ],
    );
  }
}
