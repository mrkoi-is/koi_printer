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
  const NativeCommandDialog({super.key, required this.initialProtocol});

  final KoiCommandProtocol initialProtocol;

  @override
  State<NativeCommandDialog> createState() => _NativeCommandDialogState();
}

class _NativeCommandDialogState extends State<NativeCommandDialog> {
  static const _maxPreviewBytes = 1024;

  late KoiCommandProtocol _protocol;
  bool _useSgd = false;
  late List<KoiNativeCommand> _available;
  KoiNativeCommand? _selected;
  final _search = TextEditingController();
  final _programs = <(KoiCommandProtocol, bool), List<_NativeCommandEntry>>{};
  final _zplSyntaxFields = ['5E', '7E', '2C'];
  KoiZplMeasurementUnit _initialZplMeasurementUnit = KoiZplMeasurementUnit.dots;
  var _initialZplSyntax = const KoiZplSyntax.standard();
  var _initialCpclKey = '21';
  KoiCpclLineMode _initialCpclLineMode = KoiCpclLineMode.crLf;
  var _initialCpclSyntax = const KoiCpclSyntax.standard();
  var _values = <String>[];
  String? _error;
  int _fieldGeneration = 0;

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

  void _addCommand() {
    final selected = _selected;
    if (selected == null) return;
    try {
      final values = List<String>.unmodifiable(_values);
      final previous = _program.lastOrNull;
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
    final totalBytes = _program.fold(
      0,
      (size, entry) => size + entry.bytes.length,
    );
    final selected = _selected;
    final unit =
        (_program.lastOrNull?.syntax ?? _initialZplSyntax).measurementUnit;
    return AlertDialog(
      title: const Text('原生指令'),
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
              if (_usesZplSyntax)
                ExpansionTile(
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
                                child: Text(choice.isEmpty ? '省略' : choice),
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
                    trailing: IconButton(
                      tooltip: '移除此条指令',
                      icon: const Icon(Icons.close),
                      onPressed: () => _removeCommand(index),
                    ),
                  ),
                SelectableText(
                  _previewHex(),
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
        TextButton(
          onPressed: Navigator.of(context).pop,
          child: const Text('关闭'),
        ),
        FilledButton(
          onPressed: totalBytes == 0
              ? null
              : () async {
                  final wire = _program
                      .map((entry) => _hex(entry.bytes))
                      .join('\n');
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
