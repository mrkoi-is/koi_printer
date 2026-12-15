/// Transport-free native program exchange for the SDK and editor.
library;

import 'dart:typed_data';

import 'package:koi_printer_command/koi_printer_command.dart';

/// One validated instruction, its editable inputs and its resulting state.
typedef KoiNativeStep = ({
  KoiNativeCommand command,
  List<String> values,
  KoiNativeRequest request,
});

/// A versioned, immutable, device-free sequence of native instructions.
///
/// Only IDs, parameters and initial syntax are persisted. Importing always
/// validates and re-encodes the sequence and never connects to a printer.
final class KoiNativeProgram {
  /// Compiles instructions from one catalog, retaining their exact arguments.
  factory KoiNativeProgram({
    required KoiCommandProtocol protocol,
    required Iterable<(String, List<String>)> instructions,
    KoiSgdFraming? framing,
    KoiZplSyntax zpl = const KoiZplSyntax.standard(),
    KoiCpclSyntax cpcl = const KoiCpclSyntax.standard(),
  }) {
    if ((framing != null || protocol != KoiCommandProtocol.zpl) &&
        (zpl.formatPrefix != 0x5e ||
            zpl.controlPrefix != 0x7e ||
            zpl.delimiter != 0x2c ||
            zpl.measurementUnit != KoiZplMeasurementUnit.dots)) {
      throw const FormatException('当前指令集不接受 ZPL 起始语法');
    }
    if ((framing != null || protocol != KoiCommandProtocol.cpcl) &&
        (cpcl.startKey != 0x21 || cpcl.lineMode != KoiCpclLineMode.crLf)) {
      throw const FormatException('当前指令集不接受 CPCL 起始语法');
    }
    final forms = _catalogs.putIfAbsent((protocol, framing != null), () {
      final commands = framing == null
          ? KoiNativeCommandCatalog.forProtocol(protocol)
          : KoiNativeCommandCatalog.forZebraSgd(protocol);
      return {for (final cmd in commands) cmd.id: cmd};
    });
    final entries = <KoiNativeStep>[];
    var z = zpl;
    var c = cpcl;
    for (final (id, arguments) in instructions) {
      final form = forms[id];
      if (framing != null && id.toLowerCase() == 'setvar device.unpause') {
        throw FormatException(
          '$id 的手册示例使用了暂停键。请确认恢复意图后另选 do device.unpause',
        );
      }
      if (form == null) throw FormatException('当前指令集没有 $id');
      if (entries.isNotEmpty &&
          (form.requiresSeparateTransmission ||
              entries.last.command.requiresSeparateTransmission)) {
        throw FormatException('第 ${entries.length + 1} 条指令不能与单独发送的指令组合');
      }
      final values = List<String>.unmodifiable(arguments);
      try {
        final request = form.encodeRequest(values, zplSyntax: z, cpclSyntax: c);
        z = request.zplSyntax;
        c = request.cpclSyntax;
        entries.add((command: form, values: values, request: request));
      } on FormatException catch (error) {
        throw FormatException('$id · ${error.message}');
      }
    }
    if (entries.isEmpty) throw const FormatException('指令序列不能为空');
    final Uint8List wire;
    if (framing == null) {
      final buffer = BytesBuilder(copy: false);
      for (final entry in entries) {
        buffer.add(entry.request.bytes);
      }
      wire = buffer.takeBytes().asUnmodifiableView();
    } else {
      wire = framing.encode(entries.map((e) => (e.command, e.values))).bytes;
    }
    return KoiNativeProgram._(
      protocol,
      framing,
      zpl,
      cpcl,
      List<KoiNativeStep>.unmodifiable(entries),
      wire,
    );
  }

  const KoiNativeProgram._(
    this.protocol,
    this.framing,
    this.zpl,
    this.cpcl,
    this.steps,
    this.bytes,
  );

  /// Recreates an editable program. Never treats a stored wire image as input.
  factory KoiNativeProgram.fromJson(Object? value) {
    if (value is! Map<String, dynamic> ||
        value.keys.any(
          (key) => !const {
            'version',
            'protocol',
            'sgd',
            'syntax',
            'commands',
          }.contains(key),
        ) ||
        value['version'] is! int ||
        value['version'] != 1 ||
        value['commands'] is! List ||
        !value.containsKey('sgd')) {
      throw const FormatException('无效的原生指令序列或版本');
    }
    final protocol = _enum(KoiCommandProtocol.values, value['protocol']);
    final framing = value['sgd'] == null
        ? null
        : _enum(KoiSgdFraming.values, value['sgd']);
    var zpl = const KoiZplSyntax.standard();
    var cpcl = const KoiCpclSyntax.standard();
    if (framing == null && protocol == KoiCommandProtocol.zpl) {
      if (value['syntax'] case [
        final int format,
        final int control,
        final int delimiter,
        final String unit,
      ]) {
        zpl = KoiZplSyntax(
          formatPrefix: format,
          controlPrefix: control,
          delimiter: delimiter,
          measurementUnit: _enum(KoiZplMeasurementUnit.values, unit),
        );
      } else {
        throw const FormatException('缺少起始 ZPL 语法');
      }
    } else if (framing == null && protocol == KoiCommandProtocol.cpcl) {
      if (value['syntax'] case [final int key, final String line]) {
        cpcl = KoiCpclSyntax(
          startKey: key,
          lineMode: _enum(KoiCpclLineMode.values, line),
        );
      } else {
        throw const FormatException('缺少起始 CPCL 语法');
      }
    } else if (value.containsKey('syntax')) {
      throw const FormatException('当前指令集不接受起始语法');
    }
    final commands = <(String, List<String>)>[];
    for (final row in value['commands'] as List<dynamic>) {
      if (row case [final String id, final List<dynamic> args]
          when args.every((a) => a is String)) {
        commands.add((id, args.cast<String>()));
      } else {
        throw const FormatException('指令和参数必须为字符串');
      }
    }
    return KoiNativeProgram(
      protocol: protocol,
      framing: framing,
      zpl: zpl,
      cpcl: cpcl,
      instructions: commands,
    );
  }

  static final _catalogs =
      <(KoiCommandProtocol, bool), Map<String, KoiNativeCommand>>{};
  static T _enum<T extends Enum>(List<T> values, Object? field) =>
      values.firstWhere(
        (v) => v.name == field,
        orElse: () => throw const FormatException('无法识别指令协议、封装或语法'),
      );

  /// Native language or Zebra transport entry.
  final KoiCommandProtocol protocol;

  /// Non-null only for an SGD sequence.
  final KoiSgdFraming? framing;

  /// Starting ZPL configuration.
  final KoiZplSyntax zpl;

  /// Starting CPCL configuration.
  final KoiCpclSyntax cpcl;

  /// Ordered requests including reply contracts and post-command syntax.
  final List<KoiNativeStep> steps;

  /// Exact output, including any SGD session boundaries.
  final Uint8List bytes;

  /// Editable version 1 representation. Values can include device settings.
  Map<String, Object?> toJson() => {
    'version': 1,
    'protocol': protocol.name,
    'sgd': framing?.name,
    if (framing == null && protocol == KoiCommandProtocol.zpl)
      'syntax': [
        zpl.formatPrefix,
        zpl.controlPrefix,
        zpl.delimiter,
        zpl.measurementUnit.name,
      ],
    if (framing == null && protocol == KoiCommandProtocol.cpcl)
      'syntax': [cpcl.startKey, cpcl.lineMode.name],
    'commands': [
      for (final e in steps) [e.command.id, e.values],
    ],
  };
}

/// Groups only independently terminated SGD operations into separate writes.
extension KoiNativeExchanges on KoiNativeProgram {
  /// Resolve a single verification request after complete literal fields.
  /// Stored formats, duplicated numbers, counters and multiple labels do
  /// not independently establish the byte count.
  int? verificationLength(int index) {
    if (protocol != KoiCommandProtocol.zpl ||
        framing != null ||
        index < 4 ||
        index >= steps.length - 1 ||
        (index - 1) % 3 != 0 ||
        steps.first.command.id != '^XA' ||
        steps[index].command.id != '^HV <binary>' ||
        steps.last.command.id != '^XZ' ||
        !(steps.length == index + 2 ||
            (steps.length == index + 3 &&
                steps[index + 1].command.id == '^FS'))) {
      return null;
    }
    final reply = steps[index].request.reply;
    if (reply is! KoiZplVerificationReply || reply.perLabel) return null;
    final fields = <int, int>{};
    for (var i = 1; i < index; i += 3) {
      if (steps[i].command.id != '^FN' ||
          steps[i].values.length != 1 ||
          steps[i + 1].command.id != '^FD <hex>' ||
          steps[i + 2].command.id != '^FS') {
        return null;
      }
      final number = int.tryParse(steps[i].values.single);
      if (number == null || fields.containsKey(number)) return null;
      final hex = steps[i + 1].values.single.replaceAll(RegExp(r'\s'), '');
      if (hex.isEmpty || hex.length.isOdd) return null;
      fields[number] = hex.length ~/ 2;
    }
    final length = fields[int.tryParse(steps[index].values.first)];
    return length != null && length <= reply.count ? length : null;
  }

  /// True when a single write has several possible response owners.
  bool get ambiguousReplies =>
      (framing == null || framing == KoiSgdFraming.batch) &&
      steps.where((s) => s.request.reply != null).length > 1;

  /// Preserve the entire wire sequence for in-label queries and SGD batches.
  Iterable<({List<int> bytes, List<int> owners})> get exchanges sync* {
    final format = framing;
    if (format == null || format == KoiSgdFraming.batch) {
      yield (
        bytes: bytes,
        owners: [
          for (final (i, step) in steps.indexed)
            if (step.request.reply != null) i,
        ],
      );
      return;
    }
    for (final (i, step) in steps.indexed) {
      yield (
        bytes: format.encode([(step.command, step.values)]).bytes,
        owners: [if (step.request.reply != null) i],
      );
    }
  }
}
