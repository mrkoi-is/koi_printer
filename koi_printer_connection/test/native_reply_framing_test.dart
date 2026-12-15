import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_connection/koi_printer_connection.dart';
import 'package:koi_printer_connection/src/transport/koi_io.dart';

void main() {
  late StreamController<List<int>> input;
  late KoiByteStreamRouter router;

  setUp(() {
    input = StreamController<List<int>>();
    router = KoiByteStreamRouter()..attach(input.stream);
  });

  tearDown(() async {
    await router.dispose();
    await input.close();
  });

  Future<List<int>> request(
    List<int> query,
    Iterable<List<int>> chunks, {
    Duration timeout = const Duration(milliseconds: 100),
    KoiReplyFraming? framing,
  }) => router.request(
    query,
    (_) async => chunks.forEach(input.add),
    timeout: timeout,
    framing: framing,
  );

  test('empty transport chunks do not complete an unframed request', () async {
    expect(
      await request(
        [0x7f],
        [
          [],
          [0, 255],
        ],
      ),
      [0, 255],
    );
  });
  for (final byte in [-1, 256]) {
    test('non-octet $byte invalidates active and queued exchanges', () async {
      var writes = 0;
      Future<List<int>> query() => router.request(
        [1],
        (_) async {
          writes++;
          input.add([byte]);
        },
        timeout: const Duration(seconds: 1),
        framing: KoiReplyFraming.fixedLength(1),
      );
      await Future.wait([
        expectLater(query(), throwsFormatException),
        expectLater(query(), throwsA(isA<KoiConnectionException>())),
      ]);
      expect(writes, 1);
    });
  }

  const hostStatus =
      '\x02003,0,0,0400,000,0,0,0,000,0,0,0\x03\r\n'
      '\x02001,0,0,0,0,2,0,0,00000001,1,000\x03\r\n'
      '\x020000,0\x03\r\n';

  test('every default device query has a framing rule or Epson handshake', () {
    for (final protocol in KoiCommandProtocol.values) {
      for (final command in [
        ...KoiNativeCommandCatalog.forProtocol(protocol),
        ...KoiNativeCommandCatalog.forZebraSgd(protocol),
      ]) {
        final values = command.arguments
            .map((argument) => argument.example)
            .toList();
        final request = command.encodeRequest(values);
        final framing = koiReplyFramingForNativeRequest(request);
        final reason = '${protocol.name} / ${command.id}';
        if (!command.expectsReplyFor(values)) {
          expect(framing, isNull, reason: reason);
          continue;
        }
        if (protocol == KoiCommandProtocol.escPos && command.id == 'NAK') {
          expect(request.bytes, [0x15]);
          expect(framing, isNull);
          continue;
        }
        final handshake = KoiEscPosHandshake.forRequest(request.bytes);
        if (handshake != null) {
          expect(request.reply, handshake, reason: reason);
          expect(framing, isNull, reason: reason);
          continue;
        }
        final legacy = koiReplyFramingForRequest(request.bytes);
        expect(legacy, isNotNull, reason: reason);
        expect(framing, isNotNull, reason: reason);
        if (command.id != 'ESC v') {
          expect(framing!.maxBytes, legacy!.maxBytes, reason: reason);
          expect(
            framing.waitForDeadline,
            legacy.waitForDeadline,
            reason: reason,
          );
        }
      }
    }
  });

  test('typed ESC v disambiguates paper and version with identical bytes', () {
    KoiNativeRequest encode(KoiCommandProtocol p, String id) =>
        KoiNativeCommandCatalog.forProtocol(p)
            .singleWhere((c) => c.id == id)
            .encodeRequest([]);
    final paper = encode(KoiCommandProtocol.escPos, 'ESC v');
    final version = encode(KoiCommandProtocol.cpcl, '<ESC>v');
    expect(paper.bytes, version.bytes);
    final sensor = koiReplyFramingForNativeRequest(paper)!;
    final info = koiReplyFramingForNativeRequest(version)!;
    final text = ascii.encode('Zebra QLn320\x00');
    expect(sensor.inspect([3]), _complete);
    expect(sensor.inspect(text), _invalid);
    expect(info.inspect(text), _complete);
    expect(info.inspect([3]), isNot(_complete));
  });

  test(
    'custom ZPL verification selects its frame before job assembly',
    () async {
      final command = KoiNativeCommandCatalog.forProtocol(
        KoiCommandProtocol.zpl,
      ).singleWhere((c) => c.id == '^HV <binary>');
      final query = command.encodeRequest(
        ['0', '8', '00 41', 'ff', 'F'],
        zplSyntax: KoiZplSyntax(formatPrefix: 47, delimiter: 59),
      );
      final framing = koiReplyFramingForNativeRequest(query)!;
      expect(framing.maxBytes, 11);
      expect(koiReplyFramingForRequest(query.bytes), isNull);
      final job = [...'/XA'.codeUnits, ...query.bytes, ...'/FS/XZ'.codeUnits];
      expect(
        await request(job, [
          [0],
          [65, 66],
          [255],
        ], framing: framing),
        [0, 65, 66, 255],
      );
    },
  );

  for (final incomplete in [false, true]) {
    test(
      'typed CPCL rejects ${incomplete ? 'timeout' : 'trailing bytes'}',
      () async {
        final query =
            KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.cpcl)
                .singleWhere((c) => c.id == 'GET-DATE')
                .encodeRequest([], cpclSyntax: KoiCpclSyntax(startKey: 224));
        await expectLater(
          request(
            query.bytes,
            [
              ascii.encode('12-12-2026'),
              if (!incomplete) [0, 1],
            ],
            framing: koiReplyFramingForNativeRequest(query),
            timeout: const Duration(milliseconds: 40),
          ),
          incomplete ? throwsA(isA<TimeoutException>()) : throwsFormatException,
        );
      },
    );
  }

  test('TSPL keeps serial listings and RFID replies across reads', () async {
    final commands = KoiNativeCommandCatalog.forProtocol(
      KoiCommandProtocol.tspl,
    );
    for (final (id, payload) in const [
      ('FILES', 'FLASH: 4096\r\nTEST.BAS\r\n'),
      ('RFID READ <UHF>', 'Read Data: 0123456789AB\r\n'),
      ('RFID READ <HF>', 'Read Data: 13\x00\xff\r\n'),
    ]) {
      final command = commands.singleWhere((form) => form.id == id);
      final query = command.encode(
        command.arguments.map((a) => a.example).toList(),
      );
      final framing = koiReplyFramingForRequest(query)!;
      final program = id == 'FILES'
          ? query
          : [
              ...ascii.encode('CLS\r\n'),
              ...query,
              ...ascii.encode('PRINT 1\r\n'),
            ];
      final bytes = latin1.encode(payload);
      expect(
        await request(
          program,
          [bytes.sublist(0, 5), bytes.sublist(5)],
          framing: id == 'FILES' ? null : framing,
        ),
        bytes,
      );
    }
    expect(
      koiReplyFramingForRequest(
        ascii.encode('RFID WRITE,0,H,0,8,EPC,"DEADBEEF"\r\n'),
      ),
      isNull,
    );
  });

  test(
    'Zebra host verification retains separate reports from one format',
    () async {
      final query = ascii.encode('^FH_^HV0,8,EPC[,]_0D_0A,L');
      final framing = koiReplyFramingForRequest(query)!;
      const head = '^XA^FN0^FD12345678^FS';
      const tail = '^FS^PQ2^XZ';
      final job = [...ascii.encode(head), ...query, ...ascii.encode(tail)];
      final chunks = ['EP', 'C[12345678]\r', '\nEPC[', '55554444]\r\n'];
      expect(framing.inspect(ascii.encode('EP')), KoiReplyProgress.incomplete);
      expect(
        framing.inspect(ascii.encode('OLD[12345678]\r\n')),
        KoiReplyProgress.invalid,
      );
      expect(
        await request(job, chunks.map(ascii.encode), framing: framing),
        ascii.encode(chunks.join()),
      );
    },
  );

  test(
    'Zebra verification honors custom syntax and full marker length',
    () async {
      final syntax = KoiZplSyntax(formatPrefix: 0x2f, delimiter: 0x3b);
      final query = ascii.encode('/XA\r\n/FH_/HV0;8;_00_41;_FF;F/FS\r\n/XZ');
      final response = [0, 0x41, 0x54, 0xff];
      final framing = koiReplyFramingForRequest(query, zplSyntax: syntax)!;
      expect(framing.maxBytes, 11);
      expect(
        framing.inspect(response.sublist(0, 3)),
        KoiReplyProgress.incomplete,
      );
      expect(
        await request(query, [
          response.sublist(0, 1),
          response.sublist(1),
        ], framing: framing),
        response,
      );
      final extended = ascii.encode('^FH_^HV0,1,${'_41' * 3072},_0A,F');
      expect(koiReplyFramingForRequest(extended)?.maxBytes, 3074);
      for (final invalid in ['^HV0,257', '^HV0,1,A,B,Z', '^FH_^HV0,8,_G0,,F']) {
        expect(koiReplyFramingForRequest(ascii.encode(invalid)), isNull);
      }
    },
  );

  test('CPCL date query frames a full reply after a custom CCL key', () async {
    final commands = KoiNativeCommandCatalog.forProtocol(
      KoiCommandProtocol.cpcl,
    );
    final command = commands.singleWhere((item) => item.id == 'GET-DATE');
    final syntax = KoiCpclSyntax(startKey: 0xe1, lineMode: KoiCpclLineMode.lf);
    final bytes = command.encodeWithCpclSyntax([], syntax).bytes;
    expect(bytes, [0xe1, ...ascii.encode(' U1 GET-DATE\n')]);
    final framing = koiReplyFramingForRequest(bytes, cpclSyntax: syntax)!;
    expect(koiReplyFramingForRequest(bytes), isNull);
    expect(
      koiReplyFramingForRequest([...bytes, 0x41], cpclSyntax: syntax),
      isNull,
    );
    expect(
      framing.inspect(ascii.encode('05-13-2013')),
      KoiReplyProgress.incomplete,
    );
    expect(
      await request(bytes, [
        ascii.encode('05-13'),
        ascii.encode('-2013'),
        [0],
      ], framing: framing),
      ascii.encode('05-13-2013\x00'),
    );
  });

  test('ZPL host query uses the current control prefix for framing', () async {
    final commands = KoiNativeCommandCatalog.forProtocol(
      KoiCommandProtocol.zpl,
    );
    final command = commands.singleWhere((item) => item.id == '~HS');
    final syntax = KoiZplSyntax(controlPrefix: 0x2f);
    final bytes = command.encodeWithZplSyntax([], syntax).bytes;
    expect(bytes, ascii.encode('/HS'));
    final framing = koiReplyFramingForRequest(bytes, zplSyntax: syntax)!;
    final reply = ascii.encode(hostStatus);
    expect(
      framing.inspect(reply.take(1).toList()),
      KoiReplyProgress.incomplete,
    );
    expect(
      await request(bytes, [
        reply.sublist(0, 1),
        reply.sublist(1),
      ], framing: framing),
      reply,
    );
    expect(koiReplyFramingForRequest(bytes), isNull);
    expect(
      koiReplyFramingForRequest(ascii.encode('~HS'), zplSyntax: syntax),
      isNull,
    );
  });

  test(
    'ZPL calibration uses its actual delimiter and preserves reply markers',
    () async {
      final commands = KoiNativeCommandCatalog.forProtocol(
        KoiCommandProtocol.zpl,
      );
      final command = commands.singleWhere((item) => item.id == '^HR <range>');
      final syntax = KoiZplSyntax(formatPrefix: 0x2f, delimiter: 0x3b);
      final requestBody = command.encodeWithZplSyntax([
        'ready,tag',
        'done,tag',
        'B20',
        'A',
        'A',
        '0',
        '30',
        '',
        '',
      ], syntax).bytes;
      expect(requestBody, ascii.encode('/HRready,tag;done,tag;B20;A;A;0;30'));
      final query = [
        ...ascii.encode('/XA\r\n'),
        ...requestBody,
        ...ascii.encode('/FS\r\n/XZ'),
      ];
      final framing = koiReplyFramingForRequest(query, zplSyntax: syntax)!;
      final first = ascii.encode('ready,tag\r\nresult line\r\n');
      final last = ascii.encode('done,tag\r\n');
      expect(framing.inspect(first), KoiReplyProgress.incomplete);
      expect(await request(query, [first, last], framing: framing), [
        ...first,
        ...last,
      ]);
      expect(
        koiReplyFramingForRequest(
          ascii.encode('/HWR:*.GRF;c'),
          zplSyntax: syntax,
        ),
        isNotNull,
      );
      expect(
        koiReplyFramingForRequest(
          ascii.encode('/HWR:*.GRF,c'),
          zplSyntax: syntax,
        ),
        isNull,
      );
    },
  );

  test('CPCL MCR collects direct reads and defers QUERY reads', () async {
    final reply = ascii.encode(
      'QUERYT1:Fixture first line\r\nQUERYT2:Fixture second line\r\n',
    );
    for (final id in ['MCR', '! U1 MCR']) {
      final command = KoiNativeCommandCatalog.forProtocol(
        KoiCommandProtocol.cpcl,
      ).singleWhere((item) => item.id == id);
      final defaults = [
        for (final argument in command.arguments) argument.example,
      ];
      expect(command.expectsReply, isTrue);
      expect(command.expectsReplyFor([]), isFalse);
      expect(command.expectsReplyFor(defaults), isFalse);
      final direct = [...defaults]
        ..[2] = '1'
        ..[4] = ''
        ..[11] = 'QUERY';
      final query = command.encode(direct);
      expect(command.expectsReplyFor(direct), isTrue);
      expect(ascii.decode(query), '$id 80 T1 T2 SINGLE TN PREFIX QUERY\r\n');
      expect(
        await request(query, [
          reply.take(1).toList(),
          reply.sublist(1, 27),
          reply.sublist(27),
        ]),
        reply,
      );
      direct[4] = 'QUERY';
      expect(koiReplyFramingForRequest(command.encode(direct)), isNull);
    }
  });

  test(
    'TSPL OUT and OUTR collect raw reply bytes through the deadline',
    () async {
      final commands = KoiNativeCommandCatalog.forProtocol(
        KoiCommandProtocol.tspl,
      );
      for (final (id, values, wire, payload) in [
        (
          'OUT',
          ['NET', '"NET: "', ';', '"sample"'],
          'OUT NET "NET: ";"sample"\r\n',
          'NET: sample',
        ),
        (
          'OUT',
          ['', '"First"', ',', '"Second"'],
          'OUT "First","Second"\r\n',
          'First\r\nSecond',
        ),
        (
          'OUTR',
          ['"Serial"', ';', '" sample"'],
          'OUTR "Serial";" sample"\r\n',
          'Serial sample',
        ),
      ]) {
        final command = commands.singleWhere((item) => item.id == id);
        final query = command.encode(values);
        expect(ascii.decode(query), wire);
        final reply = ascii.encode(payload);
        expect(
          await request(query, [reply.take(1).toList(), reply.sublist(1)]),
          reply,
        );
      }
      final longQuery = ascii.encode('OUT "${'X' * 2046}";"${'Y' * 2046}"\r\n');
      expect(koiReplyFramingForRequest(longQuery), isNotNull);
      expect(
        koiReplyFramingForRequest(ascii.encode('OUT "A"\r\nPRINT 1\r\n')),
        isNull,
      );
    },
  );

  for (final (protocol, id, wire, reply) in [
    (
      KoiCommandProtocol.cpcl,
      '<ESC>I',
      [0x1b, 0x49],
      ascii.encode('Printer Information\r\nSerial Number: 123\r\n'),
    ),
    (
      KoiCommandProtocol.tspl,
      '~!I',
      ascii.encode('~!I'),
      ascii.encode('UTF-8, 001'),
    ),
    (
      KoiCommandProtocol.tspl,
      '~!T',
      ascii.encode('~!T'),
      ascii.encode('TSC TTP-244 Pro'),
    ),
    (
      KoiCommandProtocol.tspl,
      'LABELRATIO',
      ascii.encode('LABELRATIO\r\n'),
      ascii.encode(
        'Width:4.25*203=864\r\nHigh:8*203=1624\r\n864*1624=1403136\r\n',
      ),
    ),
    (
      KoiCommandProtocol.cpcl,
      'DISPLAY',
      ascii.encode('! U1 DISPLAY LCD-DBG INFO\r\n'),
      ascii.encode('\r\nt_pos=130\r\nZebra QLn320\r\n\r\n5A 65 62 72 61\r\n'),
    ),
    (
      KoiCommandProtocol.zpl,
      '~HD',
      ascii.encode('~HD'),
      ascii.encode('Head Temp = 29\r\nAmbient Temp = 00\r\n'),
    ),
    (
      KoiCommandProtocol.zpl,
      '~HM',
      ascii.encode('~HM'),
      ascii.encode('1024,0780,0780'),
    ),
    (
      KoiCommandProtocol.zpl,
      '~HU',
      ascii.encode('~HU'),
      ascii.encode('J,F,Y,Y,,0\r\nC,F,Y,Y,,0\r\n'),
    ),
  ]) {
    test('${protocol.name} $id collects all fragmented reply bytes', () async {
      final command = KoiNativeCommandCatalog.forProtocol(protocol).singleWhere(
        (command) => command.id == id,
      );
      expect(command.deviceOperation, isTrue);
      expect(command.expectsReply, isTrue);
      final query = command.encode([]);
      expect(query, wire);
      expect(await request(query, reply.map((byte) => [byte])), reply);
    });
  }

  test(
    'Zebra directory reply uses STX and ETX in or out of a format',
    () async {
      final directory = ascii.encode(
        '\x02\r\nDIR Z:\r\n* TEST    .FNT      16     \r\n'
        '\r\n-1024 bytes free\r\n\x03',
      );
      for (final wire in [
        '^HWZ:?.FNT,c',
        '^XA\r\n^HWZ:?.FNT,c\r\n^FS\r\n^XZ',
      ]) {
        final query = ascii.encode(wire);
        expect(
          await request(query, directory.map((byte) => [byte])),
          directory,
        );
        expect(
          koiReplyFramingForRequest(query)!.inspect([...directory, 0]),
          _invalid,
        );
      }
      expect(
        koiReplyFramingForRequest(ascii.encode('^XA^HW^FO0,0^XZ')),
        isNull,
      );
    },
  );

  test('CPCL GETVAR assembles the same reply within an open session', () async {
    final commands = KoiNativeCommandCatalog.forProtocol(
      KoiCommandProtocol.cpcl,
    );
    for (final id in ['GETVAR <session>', 'getvar <session>']) {
      final query = commands.singleWhere((command) => command.id == id).encode([
        'comm.baud',
      ]);
      final reply = ascii.encode('"19200"');
      expect(await request(query, reply.map((byte) => [byte])), reply);
    }
  });

  test('ZPL device description keeps the full XML response', () async {
    final query = KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.zpl)
        .singleWhere((command) => command.id == '^HZ');
    final reply = ascii.encode('<STATUS><PAUSE BOOL="Y,N">N</PAUSE></STATUS>');
    for (final code in ['A', 'F', 'L', 'R']) {
      expect(query.encode([code]), ascii.encode('^HZ$code'));
      expect(
        await request(query.encode([code]), reply.map((byte) => [byte])),
        reply,
      );
    }
    final object = ascii.encode(
      '<OBJECT MEMORY-LOCATION="E" TYPE="GRF">UNKNOWN</OBJECT>',
    );
    expect(
      await request(ascii.encode('^XA^HZO,E:.GRF^XZ'), object.map((b) => [b])),
      object,
    );
    expect(koiReplyFramingForRequest(ascii.encode('^XA^HZR^FO0,0^XZ')), isNull);
  });

  test(
    'ZPL and SGD RFID logs assemble both framed and legacy replies',
    () async {
      const log = 'Nov-13-2017 23:31:30,R,F0,A1,16,00000000,E20090596218';
      final response = ascii.encode('\x02<start>\r\n$log\r\n<end>\x03');
      for (final wire in [
        '^HL',
        '^XA\r\n^HL\r\n^XZ',
        '~HL',
        '! U1 getvar "rfid.log.entries"\r\n',
      ]) {
        final query = ascii.encode(wire);
        expect(await request(query, response.map((byte) => [byte])), response);
        final framing = koiReplyFramingForRequest(query)!;
        expect(framing.inspect(response.take(6).toList()), _incomplete);
        expect(framing.inspect([...response, 0]), _invalid);
      }
      final legacy = ascii.encode('R,0000,DATA\r\n');
      expect(
        await request(ascii.encode('~HL'), legacy.map((byte) => [byte])),
        legacy,
      );
    },
  );

  test('ZPL RFID calibration reads result markers from the command', () async {
    for (final (wire, start, end) in const [
      ('^XA^HR^XZ', 'start', 'end'),
      ('^XA^HRBEGIN,DONE,B20,F42,M^XZ', 'BEGIN', 'DONE'),
    ]) {
      final query = ascii.encode(wire);
      final table = ascii.encode('$start\r\nposition=195\r\n195,R,W\r\n');
      final response = [...table, ...ascii.encode('$end \r\n')];
      final framing = koiReplyFramingForRequest(query)!;
      expect(framing.inspect(table), _incomplete);
      expect(
        framing.inspect([...table, ...ascii.encode('WRONG')]),
        _incomplete,
      );
      expect(
        framing.inspect(ascii.encode('junk\r\nposition=195\r\n$end')),
        _invalid,
      );
      expect(await request(query, response.map((byte) => [byte])), response);
    }
  });

  test(
    'CPCL label dumps and ZPL resources keep their complete responses',
    () async {
      for (final (query, response) in [
        ('DUMP-IMAGE BITS 2 0\r\n', '11110000\r\n00001111\r\n'),
        ('DUMP-IMAGE BYTES 2\r\n', 'F0\r\n0F\r\n'),
        ('^XA^HH^XZ', '   +10      DARKNESS\r\n   2 IPS    PRINT SPEED\r\n'),
        ('^XA^HT^XZ', 'E:ANMDJ.TTF,E:SWISS721.TTF\r\n'),
        (
          '^XA\r\n^HFB:FILE1.ZPL\r\n^FS\r\n^XZ',
          '^XA^DFFILE1,\r\n^FO100,100^FDTEST^FS\r\n^XZ',
        ),
        ('^XA^HGR:TEST.GRF^XZ', '~DGR:TEST.GRF,2,1,FF00'),
        ('^XA^HYR:TEST.GRF^XZ', '~DYR:TEST.GRF,A,G,2,1,FF00'),
      ]) {
        final reply = ascii.encode(response);
        expect(
          await request(ascii.encode(query), reply.map((byte) => [byte])),
          reply,
          reason: query,
        );
      }
      expect(
        koiReplyFramingForRequest(ascii.encode('^XA^HH^FO0,0^XZ')),
        isNull,
      );
    },
  );

  for (final (id, args, wire, reply) in [
    (
      'DLE DC4 <fn=2>',
      <String>[],
      [0x10, 0x14, 2, 1, 8],
      [0x3b, 0x30, 0],
    ),
    (
      'DLE DC4 (fn=3)',
      <String>[],
      [0x10, 0x14, 3, 0, 0, 0, 1, 0],
      [0x37, 0x54, 0x40, 0],
    ),
    (
      'FS ( E <fn=61>',
      ['48'],
      [0x1c, 0x28, 0x45, 3, 0, 61, 2, 48],
      ascii.encode('7H202AB1050\x00'),
    ),
    (
      'FS ( L <fn=34>',
      ['64'],
      [0x1c, 0x28, 0x4c, 2, 0, 34, 64],
      ascii.encode('7K64\x1f1\x1f200\x1f-10\x1f0\x1f20\x1f\x1f500\x00'),
    ),
    (
      'FS ( L <fn=48>',
      <String>[],
      [0x1c, 0x28, 0x4c, 2, 0, 48, 48],
      [0x37, 0x38, 0x44, 0x40, 0],
    ),
    (
      'GS ( E <fn=50>',
      ['80'],
      [0x1d, 0x28, 0x45, 2, 0, 50, 80],
      ascii.encode(
        '7980\x1f64\x1f100\x1f100\x1f100\x1f100\x1f100\x1f0\x1f500\x1f\x00',
      ),
    ),
    (
      'GS ( E <fn=100>',
      ['1'],
      [0x1d, 0x28, 0x45, 2, 0, 100, 1],
      ascii.encode('791\x1f1100\x1f010\x1f1100\x1f010\x1f1100\x1f00\x00'),
    ),
  ]) {
    test('Epson $id matches the request and full device reply', () async {
      final command = KoiNativeCommandCatalog.forProtocol(
        KoiCommandProtocol.escPos,
      ).singleWhere((command) => command.id == id);
      expect(command.expectsReply, isTrue);
      final query = command.encode(args);
      expect(query, wire);
      expect(await request(query, reply.map((byte) => [byte])), reply);
      final framing = koiReplyFramingForRequest(query)!;
      final typed = koiReplyFramingForNativeRequest(
        command.encodeRequest(args),
      )!;
      expect(typed.inspect(reply), _complete);
      expect(typed.inspect([0x3a, ...reply.skip(1)]), _invalid);
      expect(framing.inspect(reply.sublist(0, reply.length - 1)), _incomplete);
      expect(framing.inspect([0x3a, ...reply.skip(1)]), _invalid);
    });
  }

  test(
    'Device setting replies preserve blank values and verify the selector',
    () {
      final receipt = koiReplyFramingForRequest([
        0x1d,
        0x28,
        0x45,
        2,
        0,
        50,
        64,
      ])!;
      final blankLayout = [0x37, 0x39, 0x36, 0x34, ...List.filled(9, 31), 0];
      expect(receipt.inspect(blankLayout), KoiReplyProgress.complete);
      expect(
        receipt.inspect([0x37, 0x39, 0x38, 0x30, ...blankLayout.skip(4)]),
        _invalid,
      );
      final label = koiReplyFramingForRequest([
        0x1c,
        0x28,
        0x4c,
        2,
        0,
        34,
        80,
      ])!;
      expect(
        label.inspect(ascii.encode('79080\x1f123\x00')),
        KoiReplyProgress.complete,
      );
      expect(
        label.inspect(ascii.encode('7K80\x1f1\x1f200\x1f-10\x00')),
        _invalid,
      );
      final logo = koiReplyFramingForRequest([
        0x1c,
        0x28,
        0x45,
        3,
        0,
        61,
        2,
        49,
      ])!;
      expect(logo.inspect([0x37, 0x48, 0]), KoiReplyProgress.complete);
      expect(logo.inspect(ascii.encode('7H202AB1050\x00')), _invalid);
      final buzzer = koiReplyFramingForRequest([
        0x1d,
        0x28,
        0x45,
        2,
        0,
        100,
        5,
      ])!;
      expect(
        buzzer.inspect(
          ascii.encode('7&5\x1f1100\x1f010\x1f1100\x1f010\x1f1100\x1f00\x00'),
        ),
        KoiReplyProgress.complete,
      );
      expect(buzzer.inspect(ascii.encode('7&5\x1f1100\x00')), _invalid);
      final ram = koiReplyFramingForRequest(ascii.encode('~HM'))!;
      expect(ram.inspect(ascii.encode('1024,0780')), _invalid);
      expect(
        ram.inspect(ascii.encode('1024,0780,0780\r\n')),
        KoiReplyProgress.complete,
      );
    },
  );

  test('Epson FS g 2 waits for the requested bytes and NUL', () async {
    final command = KoiNativeCommandCatalog.forProtocol(
      KoiCommandProtocol.escPos,
    ).singleWhere((command) => command.id == 'FS g 2');
    final query = command.encode(['768', '256']);
    expect(query, [0x1c, 0x67, 0x32, 0, 0, 3, 0, 0, 0, 1]);
    final reply = [0x5f, ...List.filled(256, 0xfe), 0];
    expect(await request(query, reply.map((byte) => [byte])), reply);
    final framing = koiReplyFramingForRequest(query)!;
    expect(framing.maxBytes, 258);
    expect(framing.inspect(reply.sublist(0, 257)), _incomplete);
    expect(framing.inspect([0x5f, 0x20, 0]), _invalid);
    expect(framing.inspect([...reply, 0]), _invalid);
    expect(
      koiReplyFramingForRequest([0x1c, 0x67, 0x32, 0, 1, 3, 0, 0, 0, 1]),
      isNull,
    );
  });

  test('TSPL RTC and code page inquiries reject malformed replies', () async {
    final rtc = koiReplyFramingForRequest(ascii.encode('~!C'))!;
    for (final value in [0, 1, 0x30, 0x31]) {
      expect(rtc.inspect([value]), KoiReplyProgress.complete);
    }
    expect(rtc.inspect([2]), _invalid);
    expect(rtc.inspect([1, 0]), _invalid);
    final codePage = koiReplyFramingForRequest(ascii.encode('~!I'))!;
    for (final value in ['437, 001', 'USA,001', '8859-10, 044\r\n']) {
      expect(codePage.inspect(ascii.encode(value)), KoiReplyProgress.complete);
    }
    for (final value in ['437', '437, 00', '437, 001\r\n437, 002']) {
      expect(codePage.inspect(ascii.encode(value)), _invalid);
    }
    expect(codePage.inspect([]), _incomplete);
    expect(
      await request(ascii.encode('~!C'), [
        [1],
      ]),
      [1],
    );
  });

  for (final (name, query, ready, competing) in const [
    ('CPCL', [0x1b, 0x68], [0], [4]),
    (
      'TSPL',
      [0x1b, 0x21, 0x53],
      [2, 0x40, 0x40, 0x40, 0x40, 3, 13, 10],
      [2, 0x45, 0x40, 0x40, 0x41, 3, 13, 10],
    ),
  ]) {
    test(
      '$name does not return an early ready status before a competing reply',
      () async {
        final sent = Completer<void>();
        var finished = false;
        final pending = router
            .request(query, (_) async {
              input.add(ready);
              sent.complete();
            }, timeout: const Duration(seconds: 1))
            .whenComplete(() => finished = true);
        final verification = expectLater(pending, throwsFormatException);
        await sent.future;
        await Future<void>.delayed(Duration.zero);
        expect(finished, isFalse);
        input.add(competing);
        await verification;
      },
    );
  }

  test(
    'Epson normal status selectors require one byte with fixed bits',
    () async {
      for (final (requestBytes, expected) in const [
        ([0x1d, 0x72, 1], 0x0c),
        ([0x1d, 0x72, 50], 0x01),
        ([0x1d, 0x72, 52], 0x02),
        ([0x1b, 0x75, 0], 0x01),
        ([0x1b, 0x75, 48], 0x00),
      ]) {
        expect(
          await request(requestBytes, [
            [expected],
          ]),
          [expected],
        );
        final framing = koiReplyFramingForRequest(requestBytes)!;
        expect(framing.inspect([0x10]), _invalid);
        expect(framing.inspect([0x80]), _invalid);
        expect(framing.inspect([expected, expected]), _invalid);
      }
    },
  );

  test('ZPL ~HQES distinguishes partial, invalid and competing frames', () {
    final rule = koiReplyFramingForRequest(ascii.encode('~HQES'))!;
    final ready = ascii.encode(
      '\x02PRINTER STATUS\r\nERRORS: 0 00000000 00000000\r\n'
      'WARNINGS: 0 00000000 00000000\x03',
    );
    for (var i = 0; i < ready.length; i++) {
      expect(rule.inspect(ready.sublist(0, i)), KoiReplyProgress.incomplete);
    }
    expect(rule.inspect(ready), _complete);
    expect(rule.inspect([...ready, ...ready]), _invalid);
    expect(rule.inspect([2, 65, 3]), _invalid);
  });

  test('ZPL ~HB waits for ETX, CR and LF', () async {
    final query = ascii.encode('~HB');
    final reply = ascii.encode('\x0208.25,07.80,-23\x03\r\n');
    expect(
      await request(query, [
        for (final byte in reply) [byte],
      ]),
      reply,
    );
    final framing = koiReplyFramingForRequest(query)!;
    expect(framing.inspect(reply.sublist(0, reply.length - 1)), _incomplete);
    expect(framing.inspect([...reply, 0]), _invalid);
    expect(framing.inspect(ascii.encode('\x0208.25,07.80,23\x03\n')), _invalid);
    expect(
      framing.inspect(ascii.encode('\x0208.25,07.80,X\x03\r\n')),
      _invalid,
    );
  });

  test('TSPL standalone inquiries handle CR and SUB as documented', () async {
    for (final (command, fixture) in const [
      ('~!@', '1234\r'),
      ('~!A', '4096\r'),
      ('~!F', 'A.BAS\rB.PCX\r\x1a'),
      ('~!F', '\x1a'),
    ]) {
      final reply = ascii.encode(fixture);
      expect(
        await request(ascii.encode(command), [
          for (final byte in reply) [byte],
        ]),
        reply,
      );
    }
    for (final (command, fixture) in const [
      ('~!A', '4k\r'),
      ('~!A', '\r'),
      ('~!F', 'A.PCX\x1a'),
      ('~!F', 'A\x00.PCX\r\x1a'),
      ('~!F', 'A.PCX\r\r\x1a'),
    ]) {
      final framing = koiReplyFramingForRequest(ascii.encode(command))!;
      expect(framing.inspect(ascii.encode(fixture)), _invalid);
    }
  });

  test('CPCL MCR-QUERY collects every CRLF-terminated track', () async {
    final query = ascii.encode('! U1 MCR-QUERY\r\n');
    final first = ascii.encode('Data:!1?Track 1 Data\r\n');
    final second = ascii.encode('Data:!2?Track 2 Data\r\n');
    expect(
      await request(query, [first, second.sublist(0, 1), second.sublist(1)]),
      [...first, ...second],
    );
    final framing = koiReplyFramingForRequest(query)!;
    expect(framing.inspect(second.sublist(0, second.length - 1)), _invalid);
  });

  test('Epson symbol size replies match the requested GS ( k family', () async {
    const identifiers = [0x2f, 0x36, 0x37, 0x4f, 0x50, 0x58, 0x59];
    for (final (index, identifier) in identifiers.indexed) {
      final query = [0x1d, 0x28, 0x6b, 3, 0, 48 + index, 82, 48];
      final reply = [
        0x37,
        identifier,
        ...ascii.encode('120\x1f35\x1f1\x1f0\x00'),
      ];
      expect(
        await request(query, [
          for (final byte in reply) [byte],
        ]),
        reply,
      );
      final framing = koiReplyFramingForRequest(query)!;
      expect(framing.inspect(reply.sublist(0, reply.length - 1)), _incomplete);
      final foreign = identifiers[(index + 1) % identifiers.length];
      expect(framing.inspect([0x37, foreign, ...reply.skip(2)]), _invalid);
    }
  });

  test(
    'ESC v handles both Epson sensor and Zebra CPCL version replies',
    () async {
      const query = [0x1b, 0x76];
      final version = ascii.encode('Zebra Technologies QLn320 V68.19.6Z\x00');
      for (final status in [0, 3, 12, 15]) {
        expect(
          await request(query, [
            [status],
          ]),
          [status],
        );
      }
      expect(
        await request(query, [
          for (final byte in version) [byte],
        ]),
        version,
      );
      await expectLater(
        request(query, [
          [12, ...version],
        ]),
        throwsFormatException,
      );
    },
  );

  test('ZPL host status waits for all three terminated records', () async {
    final sent = Completer<void>();
    var finished = false;
    final future = router
        .request(ascii.encode('~HS'), (_) async {
          input.add(
            ascii.encode(hostStatus.substring(0, hostStatus.length - 1)),
          );
          sent.complete();
        }, timeout: const Duration(seconds: 1))
        .whenComplete(
          () => finished = true,
        );
    final verification = expectLater(
      future,
      completion(ascii.encode(hostStatus)),
    );
    await sent.future;
    await Future<void>.delayed(Duration.zero);
    expect(finished, isFalse);
    input.add([10]);
    await verification;
  });

  test('ZPL rejects the wrong status flag', () async {
    final malformed = hostStatus.replaceFirst('003,0,0', '003,9,0');
    await expectLater(
      request(ascii.encode('~HS'), [ascii.encode(malformed)]),
      throwsFormatException,
    );
  });

  test(
    'SGD host status assembles all three records inside one quoted value',
    () async {
      final reply = ascii.encode(
        '"003,0,0,0400,000,0,0,0,000,0,0,0\r\n'
        '001,0,0,0,0,2,0,0,00000001,1,000\r\n0000,0"',
      );
      expect(
        await request(ascii.encode('! U1 getvar "device.host_status"\r\n'), [
          reply.sublist(0, 19),
          reply.sublist(19, reply.length - 1),
          reply.sublist(reply.length - 1),
        ]),
        reply,
      );
    },
  );

  test(
    'SGD host status rejects an old first record inside a competing frame',
    () async {
      await expectLater(
        request(ascii.encode('! U1 GETVAR "device.host_status"\r\n'), [
          ascii.encode('"003,0,0,0400,000,0,0,0,000,0,0,0"'),
          ascii.encode('"001,0,0,0,0,2,0,0,00000001,1,000\r\n0000,0"'),
        ]),
        throwsFormatException,
      );
    },
  );

  test(
    'SGD system status rejects competing status values in one response window',
    () async {
      final query = ascii.encode('! U1 getvar "zpl.system_status"\r\n');
      final paused = ascii.encode(
        '"1,1,00000000,00010000,0,00000000,00000000"',
      );
      final ready = ascii.encode(
        '"0","0","00000000","00000000","0","00000000","00000000"',
      );
      expect(
        await request(query, [paused.sublist(0, 10), paused.sublist(10)]),
        paused,
      );
      await expectLater(request(query, [ready, paused]), throwsFormatException);
    },
  );

  test(
    'ZPL a truncated three-record status times out without returning bytes',
    () async {
      await expectLater(
        request(ascii.encode('~HS'), [
          ascii.encode(hostStatus.substring(0, 46)),
        ]),
        throwsA(isA<TimeoutException>()),
      );
    },
  );

  test(
    'ZPL assembles host queries and collects unterminated identification',
    () async {
      final serial = ascii.encode(
        '\x02SERIAL NUMBER\r\nSERIAL NUMBER: 1234\x03',
      );
      expect(
        await request(ascii.encode('~HQSN'), [
          serial.sublist(0, 2),
          serial.sublist(2, serial.length - 1),
          serial.sublist(serial.length - 1),
        ]),
        serial,
      );
      expect(
        await request(ascii.encode('~HI'), [
          ascii.encode('ZT411,V1.0.0,'),
          ascii.encode('8,4096KB,CUTTER'),
        ]),
        ascii.encode('ZT411,V1.0.0,8,4096KB,CUTTER'),
      );
    },
  );

  test('SGD single values preserve embedded quotes and branch rows', () async {
    expect(
      await request(ascii.encode('! U1 GETVAR "device.location"\r\n'), [
        ascii.encode('"Desk "'),
        ascii.encode('A"Printer"'),
      ]),
      ascii.encode('"Desk "A"Printer"'),
    );
    final branch = ascii.encode(
      'comm.\r\ncomm.baud : 9600\r\ncomm.stop_bits : 1\r\n',
    );
    expect(
      await request(ascii.encode('! U1 getvar "comm"\r\n'), [
        branch.sublist(0, 3),
        branch.sublist(3, 12),
        branch.sublist(12),
      ]),
      branch,
    );
  });

  test(
    'SGD settings enumeration ends only after the complete final marker',
    () async {
      final reply = ascii.encode('comm.\r\ncomm.baud : 9600\r\n""');
      final query = ascii.encode('! U1 getvar "allcv"\r\n');
      expect(
        await request(query, [
          reply.sublist(0, reply.length - 1),
          [34],
        ]),
        reply,
      );
      await expectLater(
        request(query, [reply.sublist(0, reply.length - 1)]),
        throwsA(isA<TimeoutException>()),
      );
    },
  );

  test('SGD rejects a competing or foreign branch response', () async {
    await expectLater(
      request(ascii.encode('! U1 getvar "comm"\r\n'), [
        ascii.encode('usb.\r\nusb.name : Label\r\n'),
      ]),
      throwsFormatException,
    );
  });

  test(
    'Epson and TSPL assemble frames and reject a mismatched reply',
    () async {
      const tspl = [2, 0x40, 0x40, 0x40, 0x40, 3, 13, 10];
      expect(
        await request(
          [0x1b, 0x21, 0x53],
          [tspl.sublist(0, 2), tspl.sublist(2)],
        ),
        tspl,
      );
      expect(
        await request(
          [0x1d, 0x28, 0x4c, 2, 0, 48, 51],
          [
            [0x37, 0x31, 49],
            [0],
          ],
        ),
        [0x37, 0x31, 49, 0],
      );
      await expectLater(
        request(
          [0x1d, 0x28, 0x4c, 2, 0, 48, 51],
          [
            [0x37, 0x30, 49, 0],
          ],
        ),
        throwsFormatException,
      );
    },
  );

  test('CPCL handles a CRC or a complete File Not Found reply', () async {
    final crc = ascii.encode('1ACD\x00');
    expect(
      await request(ascii.encode('! U1 FILE TEST.FMT CRC16\r\n'), [
        crc.sublist(0, 2),
        crc.sublist(2),
      ]),
      crc,
    );
    final missing = ascii.encode('File Not Found\r\n');
    expect(
      await request(
        ascii.encode('! U1 FILE TEST.FMT RENAME NEW.FMT CRC16\r\n'),
        [
          missing.sublist(0, 5),
          missing.sublist(5, 14),
          missing.sublist(14),
        ],
      ),
      missing,
    );
  });

  test('CPCL waits for the complete count and version replies', () async {
    expect(
      await request(
        [27, 74, 82, 85],
        [
          [0],
          [24],
        ],
      ),
      [0, 24],
    );
    final fullVersion = ascii.encode('Zebra QLn320 V68.19.6Z C27C\x00');
    expect(
      await request(
        [27, 118],
        [fullVersion.sublist(0, 6), fullVersion.sublist(6)],
      ),
      fullVersion,
    );
    expect(
      await request(ascii.encode('! U1 VERSION\r\n'), [
        ascii.encode('6819'),
        [0],
      ]),
      ascii.encode('6819\x00'),
    );
  });

  test(
    'CPCL utility replies follow their individual documented framing',
    () async {
      for (final (command, reply) in const [
        ('! U1 VERSION\r\n', 'TEST-2026\x00'),
        ('! U1 VERSION\r\n', '01234567890123456789\x00'),
        ('VERSION\r\n', '\x00'),
        ('! U1 NAME\r\n', 'V68.19.6Z\x00'),
        ('! U1 CHECKSUM\r', '6819\x00'),
        ('! U1 CHAR-COUNT\n', '17\x00'),
        ('! U1 CC\x00', '17\x00'),
        ('! U1 GET-DATE\r\n', '05-13-2013\x00'),
        ('GET-TIME\r\n', '23:29:15\x00'),
        ('! U1 MAX-LABEL-HEIGHT\r\n', '65535\x00'),
        ('! U1 VCHECKSUM\r\n', 'yes'),
        ('VCHECKSUM\r\n', 'no'),
        ('! U1 AUTOCAL\r\n', '\r\nGap sense set to 54 \r\n\r\n\r\n\r\n'),
        (
          'AUTOCAL\r\n',
          '\r\nBar not detectable: 72 \r\n'
              'Current value unchanged.\r\n\r\n\r\n\r\n',
        ),
      ]) {
        expect(
          await request(ascii.encode(command), [
            for (final byte in ascii.encode(reply)) [byte],
          ]),
          ascii.encode(reply),
          reason: command,
        );
      }
      for (final (command, reply) in const [
        ('! U1 CHECKSUM\r\n', '681\x00'),
        ('! U1 CHAR-COUNT\r\n', '7x\x00'),
        ('! U1 GET-DATE\r\n', '02-29-2025\x00'),
        ('GET-TIME\r\n', '24:00:00\x00'),
        ('! U1 MAX-LABEL-HEIGHT\r\n', '65536\x00'),
        ('! U1 VCHECKSUM\r\n', 'yep'),
        ('! U1 AUTOCAL\r\n', '\r\nOK\r\n\r\n\r\n\r\n'),
      ]) {
        final framing = koiReplyFramingForRequest(ascii.encode(command));
        expect(
          framing?.inspect(ascii.encode(reply)),
          KoiReplyProgress.invalid,
          reason: command,
        );
      }
      await expectLater(
        request(ascii.encode('! U1 VERSION\r\n'), [
          ascii.encode('${'9' * 21}\x00'),
        ]),
        throwsFormatException,
      );
    },
  );

  test('CPCL GET-DATE requires the documented NUL terminator', () async {
    await expectLater(
      request(ascii.encode('! U1 GET-DATE\r\n'), [ascii.encode('05-13-2013')]),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('TSPL NFC READ preserves embedded NULs and line endings', () async {
    final query = ascii.encode('NFC READ\r\n');
    const chunks = [
      [65, 0],
      [13, 10],
      [0xe4, 0xb8, 0xad],
    ];
    expect(await request(query, chunks), chunks.expand((chunk) => chunk));
    await expectLater(request(query, []), throwsA(isA<TimeoutException>()));
  });

  test('Epson DLE DC4 fn 7 waits for the selected status frame', () async {
    for (final (selector, reply) in const [
      (1, [0x18, 0x08, 0, 0]),
      (2, [0x39, 0x55, 0x40, 0]),
      (4, [0x37, 0x23, 0]),
      (4, [0x37, 0x23, 0x41, 0x4b, 0]),
      (5, [0x37, 0x45, 0x31, 0x36, 0]),
    ]) {
      final query = [0x10, 0x14, 7, selector];
      expect(
        await request(query, [
          for (final byte in reply) [byte],
        ]),
        reply,
      );
    }
    for (final (selector, reply) in const [
      (1, [0x18, 0x10, 0, 0]),
      (2, [0x34, 0x55, 0x40, 0]),
      (4, [0x37, 0x23, 0x20, 0]),
      (5, [0x37, 0x45, 0x31, 0x37, 0]),
    ]) {
      final framing = koiReplyFramingForRequest([0x10, 0x14, 7, selector]);
      expect(framing?.inspect(reply), KoiReplyProgress.invalid);
    }
  });

  test(
    'TSPL NFC responses can arrive without a terminator or in chunks',
    () async {
      for (final (command, text) in const [
        ('NFC FEATURE', 'not present'),
        ('NFC FEATURE', 'present\r\n'),
        ('NFC STATUS', 'in progress\r\n'),
        ('NFC STATUS', 'Idle'),
      ]) {
        final reply = ascii.encode(text);
        expect(
          await request(ascii.encode('$command\r\n'), [
            reply.sublist(0, 1),
            reply.sublist(1),
          ]),
          reply,
        );
      }
      await expectLater(
        request(ascii.encode('NFC STATUS\r\n'), [ascii.encode('idleidle')]),
        throwsFormatException,
      );
    },
  );

  test(
    'Epson process ID and clear confirmations wait for matching frames',
    () async {
      const clear = [0x10, 0x14, 8, 1, 3, 20, 1, 6, 2, 8];
      const process = [0x1d, 0x28, 0x48, 6, 0, 48, 48, 74, 79, 66, 49];
      expect(
        await request(clear, [
          [0x37, 0x25],
          [0],
        ]),
        [0x37, 0x25, 0],
      );
      expect(
        await request(process, [
          [0x37, 0x22],
          [74, 79, 66, 49, 0],
        ]),
        [0x37, 0x22, 74, 79, 66, 49, 0],
      );
      final clearFraming = koiReplyFramingForRequest(clear);
      expect(clearFraming?.inspect([0x37, 0x23, 0]), KoiReplyProgress.invalid);
      await expectLater(
        request(process, [
          [0x37, 0x22, 74, 79, 66, 50, 0],
        ]),
        throwsFormatException,
      );
    },
  );

  test('CPCL and TSPL reject overlong immediate status responses', () async {
    expect(
      await request(
        [27, 104],
        [
          [0],
        ],
      ),
      [0],
    );
    expect(
      await request(
        [27, 105],
        [
          [0x80],
        ],
      ),
      [0x80],
    );
    expect(
      await request(
        [27, 33, 63],
        [
          [0x0d],
        ],
      ),
      [0x0d],
    );
    for (final query in const [
      [27, 104],
      [27, 105],
      [27, 33, 63],
    ]) {
      expect(koiReplyFramingForRequest(query)?.maxBytes, 1);
    }
    await expectLater(
      request(
        [27, 105],
        [
          [0x81],
        ],
      ),
      throwsFormatException,
    );
  });

  test('Epson Bluetooth queries assemble and validate value blocks', () async {
    const requestPrefix = [0x1d, 0x28, 0x45, 2, 0, 14];
    for (final (selector, value) in const [
      (48, '00037A0CB082'),
      (49, '4254'),
      (70, 'TXAEAV5RN4'),
      (73, '1'),
    ]) {
      final header = [0x37, 0x4a, selector];
      final tail = [...ascii.encode(value), 0];
      expect(
        await request([...requestPrefix, selector], [header, tail]),
        [...header, ...tail],
      );
    }
    for (final (selector, replySelector, payload) in const [
      (48, 49, '00037A0CB082'),
      (48, 48, '00037A0GB082'),
      (49, 49, '123'),
      (70, 70, '012345678'),
      (73, 73, '2'),
    ]) {
      final framing = koiReplyFramingForRequest([...requestPrefix, selector]);
      expect(
        framing?.inspect([
          0x37,
          0x4a,
          replySelector,
          ...ascii.encode(payload),
          0,
        ]),
        KoiReplyProgress.invalid,
      );
    }
  });

  test('Epson maintenance and identification queries wait for NUL', () async {
    expect(
      await request(
        [0x1d, 0x67, 0x32, 0, 198, 0],
        [
          [0x5f, 0x31],
          [0x32],
          [0],
        ],
      ),
      [0x5f, 0x31, 0x32, 0],
    );
    expect(
      await request(
        [0x1d, 0x49, 33],
        [
          [0x3d],
          [33, 0x40],
          [0],
        ],
      ),
      [0x3d, 33, 0x40, 0],
    );
    expect(
      await request(
        [0x1d, 0x49, 111],
        [
          [0x5f, 0x41],
          [0x42, 0],
        ],
      ),
      [0x5f, 0x41, 0x42, 0],
    );
    await expectLater(
      request(
        [0x1d, 0x49, 33],
        [
          [0x3d, 35],
          [0],
        ],
      ),
      throwsFormatException,
    );
  });

  test('Epson extended realtime queries accept only a status byte', () async {
    expect(
      await request(
        [16, 4, 7, 2],
        [
          [0x12],
        ],
      ),
      [0x12],
    );
    expect(
      await request(
        [16, 4, 18, 2],
        [
          [0x16],
        ],
      ),
      [0x16],
    );
    await expectLater(
      request(
        [16, 4, 18, 1],
        [
          [0x10],
        ],
      ),
      throwsFormatException,
    );
  });

  test(
    'an explicit framing rule caps raw replies before accepting them',
    () async {
      final rule = KoiReplyFraming.fixedLength(3);
      expect(
        await request(
          [0x21],
          [
            [1],
            [2, 3],
          ],
          framing: rule,
        ),
        [1, 2, 3],
      );
      await expectLater(
        request(
          [0x21],
          [
            [1, 2],
            [3, 4],
          ],
          framing: rule,
        ),
        throwsFormatException,
      );
    },
  );

  test('an explicit response window reads unframed binary replies', () async {
    expect(
      await request(ascii.encode('^XA^HV1^XZ'), [
        [0xff, 0],
        [0x41, 0x0d, 0x0a],
      ], framing: KoiReplyFraming.responseWindow(maxBytes: 5)),
      [0xff, 0, 0x41, 0x0d, 0x0a],
    );
  });
}

const KoiReplyProgress _incomplete = KoiReplyProgress.incomplete;
const KoiReplyProgress _invalid = KoiReplyProgress.invalid;
const KoiReplyProgress _complete = KoiReplyProgress.complete;
