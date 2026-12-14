import 'dart:convert';
import 'dart:io';

import 'package:koi_printer_command/koi_printer_command.dart';

const _indexPath = '../docs/remediation/0.3.0/public-command-index.json';

const _epsonFamilies = {
  'ESC ( A',
  'FS ( A',
  'FS ( C',
  'FS ( E',
  'FS ( L',
  'GS ( C',
  'GS ( E',
  'GS ( H',
  'GS ( K',
  'GS ( L / GS 8 L',
  'GS ( M',
  'GS ( N',
  'GS ( P',
  'GS ( Q',
  'GS ( V',
  'GS ( k',
  'GS D',
};

final _tsplGroups = <String, List<String>>{
  '@LABEL': [
    '@LABEL',
    '@LABEL <quoted>',
    'LABEL <read>',
    'LABEL <read string>',
  ],
  'BT PAIRMODE': ['BT PAIRMODE', 'BT PAIRMODE <unquoted>'],
  'BT MODE': ['BT MODE', 'BT MODE <wlan>', 'WLAN MODULE SAVECFG'],
  'DIRECTION AND MIRROR IMAGE': ['DIRECTION', 'DIRECTION <mirror>'],
  'BACKFEED & BACKUP': ['BACKFEED', 'BACKUP'],
  'DISPLAY': [
    'DISPLAY IMAGE',
    'DISPLAY OFF',
    'DISPLAY CLS',
    for (final form in [
      'colors',
      'bar',
      'frame',
      'rounded',
      'bmp',
      'text',
      'rotate',
      'scale',
      'scale-xy',
      'align',
    ])
      'DISPLAY <$form>',
  ],
  'EXPORT': [
    for (final kind in ['FIRMWARE', 'CONFIG']) ...[
      'EXPORT $kind',
      'EXPORT $kind <device>',
    ],
  ],
  'CODABLOCK F MODE': ['CODABLOCK'],
  'FOR…NEXT LOOP': ['FOR', 'NEXT'],
  'WHILE…WEND': ['WHILE', 'WEND'],
  'DO…LOOP': ['DO', 'DO WHILE', 'DO UNTIL', 'LOOP', 'LOOP WHILE', 'LOOP UNTIL'],
  'IF…THEN…ELSE…ENDIF LOOP': ['IF', 'ELSEIF', 'ELSE', 'ENDIF'],
  'GOSUB…RETURN': ['GOSUB', 'RETURN'],
  'SET KEYN': [
    for (var key = 0; key <= 6; key++) ...[
      'SET KEY$key',
      'SET KEY$key PRINT',
      'SET KEY$key INPUT',
    ],
  ],
  'SET LEDN': ['SET LED1', 'SET LED2', 'SET LED3'],
  'SET TEAR & SET STRIPER': ['SET TEAR', 'SET STRIPER'],
  'SET BLINE PRINTSIDE & SET BLINE BACKSIDE': ['SET BLINE'],
  'LED1, LED2, LED3': ['LED1', 'LED2', 'LED3'],
  'KEY1, KEY2, KEY3': ['KEY1', 'KEY2', 'KEY3'],
};

const _cpclGroups = {
  '! USE-FORMAT': ['! USE-FORMAT', '! USE-FORMAT <fields>'],
  '! UF': ['! UF', '! UF <fields>'],
  'DISPLAY': ['DISPLAY', 'DISPLAY TEXT', 'DISPLAY T'],
  'DUMP': ['DUMP', 'DUMP <session>'],
  'DUMP-IMAGE': ['DUMP-IMAGE', 'DUMP-IMAGE <first row>'],
  'FILE': [
    'FILE <crc16>',
    'FILE <rename>',
    'FILE <crc16 rename>',
    'FILE <rename crc16>',
  ],
  '<ESC>}': ['<ESC>}R1', '<ESC>}W1'],
};

const _sgdParametersByHeading = <String, List<String>>{
  'alerts.tracked_sgds.zbi_notified': ['alerts.tracked_settings.zbi_notified'],
  'capture.channel1.count': ['capture.count'],
  'device.job_log.total_jobs_logged': ['device.job_log.total_jobs'],
  'device.mcu_io_expand_rev': ['device.mcu_io_expand.rev'],
  'device.serial_numbers.wired_ethernet_option_board_date': [
    'device.serial_numbers.ethernet_option_board_date',
  ],
  'mqtt.conn[1|2].retry_interval_random_max': [
    'mqtt.conn1.retry_intreval_random_max',
    'mqtt.conn2.retry_intreval_random_max',
  ],
  'sensor.front_bar.ppr_out_thold': ['sensor.front_bar.paper_out_threshold'],
  'sensor.front_gap.ppr_out_thold': ['sensor.front_gap.paper_out_threshold'],
  'usb.mirror.success_time': ['usb.mirror.success_time.fm'],
  'bluetooth.allow_non_display_numeric_comparison': [
    'device.allow_non_display_numeric_comparison',
  ],
  'interface.network.active.server_address': [
    'interface.network.server_address',
  ],
  'weblink.ip.conn1.retry_interval_random_max': [
    'weblink.ip.conn1.retry_interval_random_max',
    'weblink.ip.conn2.retry_interval_random_max',
  ],
  'wlan.encryption_key': [
    'wlan.encryption_key1',
    'wlan.encryption_key2',
    'wlan.encryption_key3',
    'wlan.encryption_key4',
  ],
  'wlan.translation_disable_clear': ['wlan.transition_disable_clear'],
};

final _epsonRealtimeAlias = RegExp(r'^DLE DC4 \(fn=(\d+)\)$');
final _epsonSharedGraphics = RegExp(r'^GS \( L / GS 8 L <fn=(\d+)>$');
final _indexedSgdParameter = RegExp(r'\[(\d+(?:\|\d+)+)\]');
const _sgdVerbs = {'getvar', 'setvar', 'do'};

typedef _Entry = ({String locator, String id, List<String> operations});

void main(List<String> args) {
  final current = <String, List<String>>{};
  final bindings = <String, List<Map<String, Object>>>{};
  final index = jsonDecode(
    File.fromUri(Platform.script.resolve(_indexPath)).readAsStringSync(),
  ) as Map<String, Object?>;
  final manual = jsonDecode(
    File.fromUri(
      Platform.script.resolve(
        '../docs/reviews/protocol-conformance/manuals.json',
      ),
    ).readAsStringSync(),
  ) as Map<String, Object?>;
  final sources = manual['protocols'] as Map<String, Object?>;
  final protocols = index['protocols'] as Map<String, Object?>;
  final extensions = index['extensions'] as Map<String, Object?>;
  final errors = <String>[];

  for (final protocol in KoiCommandProtocol.values) {
    final entries = _entries(protocols[protocol.name]);
    final source = sources[protocol.name]! as Map<String, Object?>;
    final extra = source['additionalBodyRows'] as List<Object?>;
    final forms = KoiNativeCommandCatalog.forProtocol(protocol);
    final ids = _checkForms(protocol.name, forms, errors);
    current[protocol.name] = ids.toList()..sort();
    final rows = <Map<String, Object>>[];
    bindings[protocol.name] = rows;
    for (final (:locator, :id, operations: _) in entries) {
      final names = _coreForms(protocol, locator, id, entries);
      rows.add({'locator': locator, 'id': id, 'forms': names});
      _require(ids, names, '${protocol.name} $locator $id', errors);
    }
    for (final row in extra.cast<List<Object?>>()) {
      rows.add({
        'locator': row[0].toString(),
        'id': row[1]!,
        'forms': [row[1]!],
      });
      _require(
        ids,
        [row[1]! as String],
        '${protocol.name} ${row[0]} ${row[1]}',
        errors,
      );
    }
    final device = forms.where((form) => form.deviceOperation).length;
    stdout.writeln(
      '${protocol.name}: ${entries.length} rows + ${extra.length} body entries, '
      '${forms.length} forms ($device device)',
    );
  }

  final entries = _entries(extensions['zebraSgd']);
  for (final protocol in [KoiCommandProtocol.cpcl, KoiCommandProtocol.zpl]) {
    final forms = KoiNativeCommandCatalog.forZebraSgd(protocol);
    final ids = _checkForms('${protocol.name} SGD', forms, errors);
    current['${protocol.name}.sgd'] = ids.toList()..sort();
    final required = <String>{};
    for (final (:locator, id: heading, :operations) in entries) {
      final location = '${protocol.name} SGD $locator $heading';
      if (operations.isEmpty || !operations.every(_sgdVerbs.contains)) {
        errors.add('$location: invalid operation list');
        continue;
      }
      final wanted = [
        for (final verb in operations)
          for (final parameter in _sgdParameters(heading, verb))
            '$verb $parameter',
      ];
      _require(ids, wanted, location, errors);
      required.addAll(wanted);
    }
    stdout.writeln(
      '${protocol.name} SGD: ${entries.length} rows, '
      '${required.length} documented operations, ${forms.length} forms',
    );
  }

  if (errors.isNotEmpty) {
    for (final error in errors) {
      stderr.writeln(error);
    }
    exitCode = 1;
    return;
  }
  if (args.isNotEmpty) {
    final file = File(args.single)..parent.createSync(recursive: true);
    file.writeAsStringSync(
      jsonEncode({'catalogs': current, 'bindings': bindings}),
    );
  }
}

List<_Entry> _entries(Object? section) {
  final rows = (section as Map<String, Object?>)['rows'] as List<Object?>;
  if (rows.isEmpty) throw const FormatException('Empty command index section');
  return [
    for (final row in rows.cast<List<Object?>>())
      (
        locator: row[0].toString(),
        id: row[1] as String,
        operations: row.length == 3
            ? (row[2] as List<Object?>).cast<String>()
            : const [],
      ),
  ];
}

Set<String> _checkForms(
  String protocol,
  List<KoiNativeCommand> forms,
  List<String> errors,
) {
  final ids = <String>{};
  for (final form in forms) {
    if (!ids.add(form.id)) errors.add('$protocol: duplicate ${form.id}');
    try {
      final values = form.arguments
          .map((argument) => argument.example)
          .toList();
      if (form.encode(values).isEmpty) {
        errors.add('$protocol: no bytes for ${form.id}');
      }
    } on Object catch (error) {
      errors.add('$protocol: cannot encode ${form.id}: $error');
    }
  }
  return ids;
}

void _require(
  Set<String> actual,
  List<String> required,
  String location,
  List<String> errors,
) {
  if (required.isEmpty) errors.add('$location: empty command family');
  for (final id in required) {
    if (!actual.contains(id)) errors.add('$location: missing $id');
  }
}

List<String> _coreForms(
  KoiCommandProtocol protocol,
  String page,
  String id,
  List<_Entry> entries,
) {
  switch (protocol) {
    case KoiCommandProtocol.escPos:
      if (id == 'DLE EOT') {
        return [
          id,
          for (final n in [7, 8, 18]) 'DLE EOT <n=$n>',
        ];
      }
      if (id == 'GS ( E <fn=11>') {
        return [
          id,
          for (final item in [2, 3, 4]) '$id <item=$item>',
        ];
      }
      if (id == 'GS ( E <fn=13>') {
        return [
          id,
          for (final item in [65, 70, 73]) '$id <item=$item>',
          '$id <legacy bytes>',
          '$id <item=70 legacy>',
        ];
      }
      if (_epsonRealtimeAlias.firstMatch(id) case final alias?) {
        final fn = alias[1];
        if (fn != '3') return ['DLE DC4 <fn=$fn>'];
      }
      if (_epsonSharedGraphics.firstMatch(id) case final alias?) {
        return ['GS ( L <fn=${alias[1]}>', 'GS 8 L <fn=${alias[1]}>'];
      }
      if (_epsonFamilies.contains(id)) {
        return [
          for (final (locator: _, id: child, operations: _) in entries)
            if (child.startsWith('$id <fn=')) ...[
              if (_epsonSharedGraphics.firstMatch(child) case final alias?) ...[
                'GS ( L <fn=${alias[1]}>',
                'GS 8 L <fn=${alias[1]}>',
              ] else
                child,
            ],
        ];
      }
      return [id];
    case KoiCommandProtocol.tspl:
      if (id == 'RFID READ/WRITE') {
        final band = switch (page) {
          '383' => 'UHF',
          '396' => 'HF',
          _ => throw FormatException('Unknown TSPL RFID chapter at $page'),
        };
        return [
          'RFID READ <$band>',
          'RFID WRITE <$band>',
          'RFID WRITE <$band variable>',
        ];
      }
      return _tsplGroups[id] ?? [id];
    case KoiCommandProtocol.cpcl:
      return _cpclGroups[id] ?? [id];
    case KoiCommandProtocol.zpl:
      return [id, if (id == '^BA') '^FD <Code 93>'];
  }
}

List<String> _sgdParameters(String heading, String verb) {
  if (heading == 'wlan.wep.key_format' && verb == 'getvar') {
    return ['wep.key_format'];
  }
  if (heading == 'zpl.relative_darkness' && verb == 'getvar') {
    return ['relative_darkness'];
  }
  if (_sgdParametersByHeading[heading] case final parameters?) {
    return parameters;
  }
  if (_indexedSgdParameter.firstMatch(heading) case final index?) {
    return [
      for (final number in index[1]!.split('|'))
        heading.replaceRange(index.start, index.end, number),
    ];
  }
  return [heading];
}
