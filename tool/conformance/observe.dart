// Encoder and parser adapter. The process never receives the expected results.
import 'dart:convert';
import 'dart:io';

import 'package:koi_printer/koi_native_program.dart';
import 'package:koi_printer_command/koi_printer_command.dart';

final _commands = {
  for (final protocol in KoiCommandProtocol.values)
    protocol.name: _index(protocol),
};

final _sgd = {
  for (final protocol in [KoiCommandProtocol.cpcl, KoiCommandProtocol.zpl])
    protocol.name: _index(protocol, sgd: true),
};

Map<String, KoiNativeCommand> _index(
  KoiCommandProtocol protocol, {
  bool sgd = false,
}) {
  final commands = <String, KoiNativeCommand>{};
  final catalog = sgd
      ? KoiNativeCommandCatalog.forZebraSgd(protocol)
      : KoiNativeCommandCatalog.forProtocol(protocol);
  for (final command in catalog) {
    if (commands.containsKey(command.id)) {
      throw StateError('Duplicate $protocol / ${command.id}');
    }
    commands[command.id] = command;
  }
  return commands;
}

Object _observe(Map<String, dynamic> input) {
  final protocol = input['protocol'] as String;
  final command = input['command'] as String;
  if (input['frame'] case final List<dynamic> frame) {
    final bytes = frame.cast<int>();
    if (protocol == 'tspl' && command == '<ESC>!S') {
      final status = KoiTsplExtendedStatus.tryDecode(bytes);
      return status == null
          ? {'error': 'frame'}
          : {
              'activity': status.activity.name,
              'flags': [
                status.warningFlags,
                status.mechanismErrorFlags,
                status.mediaErrorFlags,
              ],
            };
    }
    if (protocol == 'zpl' && command == '~HB') {
      final status = KoiZplStatusQuery.parseBatteryStatus(bytes);
      return status == null
          ? {'error': 'frame'}
          : {
              'volts': [status.headVolts, status.batteryVolts],
              'temperature': status.temperatureCelsius,
            };
    }
    throw StateError('Unknown parser $protocol / $command');
  }
  final sgd = input['sgd'] as String?;
  final form = (sgd == null ? _commands : _sgd)[protocol]?[command];
  if (form == null) return {'error': 'missing command'};
  final state = input['state'] as Map<String, dynamic>?;
  final cpcl = protocol == 'cpcl' && state != null
      ? KoiCpclSyntax(
          startKey: state['startKey'] as int,
          lineMode: KoiCpclLineMode.values.byName(state['lineMode'] as String),
        )
      : const KoiCpclSyntax.standard();
  final zpl = protocol == 'zpl' && state != null
      ? KoiZplSyntax(
          formatPrefix: state['formatPrefix'] as int,
          controlPrefix: state['controlPrefix'] as int,
          delimiter: state['delimiter'] as int,
          measurementUnit: KoiZplMeasurementUnit.values.byName(
            state['measurementUnit'] as String,
          ),
        )
      : const KoiZplSyntax.standard();
  try {
    final args = (input['args'] as List).cast<String>();
    final KoiNativeRequest request;
    final List<int> wire;
    if (input['program'] == true) {
      final original = KoiNativeProgram(
        protocol: KoiCommandProtocol.values.byName(protocol),
        framing: sgd == null ? null : KoiSgdFraming.values.byName(sgd),
        instructions: [(command, args)],
        cpcl: cpcl,
        zpl: zpl,
      );
      final serialized = jsonEncode(original);
      final saved = KoiNativeProgram.fromJson(jsonDecode(serialized));
      if (jsonEncode(saved) != serialized ||
          saved.steps.single.command.id != command ||
          jsonEncode(saved.steps.single.values) != jsonEncode(args)) {
        throw StateError('Program did not round-trip');
      }
      // Reconstruct editable controls independently from the stored input.
      // Packed arguments and omitted suffixes must not acquire example values.
      final fields = form.editableValues(args);
      final edited = form.encodeRequest(
        fields,
        cpclSyntax: cpcl,
        zplSyntax: zpl,
      );
      if (fields.length != form.arguments.length ||
          jsonEncode(edited.bytes) !=
              jsonEncode(saved.steps.single.request.bytes)) {
        throw StateError('Changed bytes after expanding fields for $command');
      }
      request = saved.steps.single.request;
      wire = saved.bytes;
    } else {
      request = form.encodeRequest(args, cpclSyntax: cpcl, zplSyntax: zpl);
      wire = sgd == null
          ? request.bytes
          : KoiSgdFraming.values.byName(sgd).encode([(form, args)]).bytes;
    }
    return {
      'bytes': wire,
      'reply': switch (request.reply) {
        null => null,
        final KoiNativeReplyFormat format => format.name,
        final KoiEscPosGraphicsCapacityKind capacity =>
          'capacity/${capacity.name}',
        final KoiEscPosSymbolFamily family => 'symbol/${family.name}',
        final KoiEscPosHandshake handshake => 'handshake/${handshake.name}',
        final KoiEscPosSelectedReply r => 'selected/${r.field.name}/${r.value}',
        final KoiEscPosProcessReply r => 'process/${r.id}',
        final KoiSgdReply r => 'sgd/${r.name}',
        final KoiZplCalibrationReply r => 'calibration/${r.start}/${r.end}',
        final KoiZplVerificationReply r =>
          'verification/${r.header}/${r.trailer}/${r.count}/${r.perLabel}',
      },
      if (state != null && protocol == 'cpcl')
        'after': {
          'lineMode': request.cpclSyntax.lineMode.name,
          'startKey': request.cpclSyntax.startKey,
        },
      if (state != null && protocol == 'zpl')
        'after': {
          'formatPrefix': request.zplSyntax.formatPrefix,
          'controlPrefix': request.zplSyntax.controlPrefix,
          'delimiter': request.zplSyntax.delimiter,
          'measurementUnit': request.zplSyntax.measurementUnit.name,
        },
    };
  } on FormatException {
    return {'error': 'argument'};
  }
}

Future<void> main() async {
  final inputs = jsonDecode(await stdin.transform(utf8.decoder).join()) as List;
  final output = [
    for (final input in inputs.cast<Map<String, dynamic>>())
      {'id': input['id'], 'actual': _observe(input)},
  ];
  stdout.writeln(jsonEncode(output));
}
