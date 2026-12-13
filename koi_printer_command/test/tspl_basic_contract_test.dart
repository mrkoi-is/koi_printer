import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

KoiNativeCommand _tspl(String id) =>
    KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.tspl)
        .singleWhere((command) => command.id == id);

String _line(String id, List<String> values) =>
    ascii.decode(_tspl(id).encode(values));

void main() {
  test(
    'BASIC preserves escaped quotes and rejects early closes and LCD markers',
    () {
      const expression = r'"A\["]B"';
      expect(
        _line('<assignment>', [r'WORD$', expression]),
        'WORD\$=$expression\r\n',
      );
      expect(() => _line('<assignment>', ['N', '2)+1']), throwsFormatException);
      for (final marker in ['~&', '~#']) {
        expect(() => _line('~#', ['A${marker}B', '@1']), throwsFormatException);
      }
    },
  );

  test(
    'downloads and invokes a BASIC program composed from catalogue forms',
    () {
      final program = [
        _line('DOWNLOAD', ['DEMO.BAS']),
        _line('<assignment>', ['TOTAL', '0']),
        _line('FOR', ['I', '5', '1', '-0.5']),
        _line('IF', ['I=4', 'GOSUB ADD', 'OUT "step",I']),
        _line('NEXT', []),
        _line('END', []),
        _line(':LABEL', ['ADD']),
        _line('<assignment>', ['TOTAL', 'TOTAL+I']),
        _line('RETURN', []),
        _line('EOP', []),
        _line('RUN', ['DEMO.BAS']),
      ];
      expect(
        program.join(),
        [
          'DOWNLOAD "DEMO.BAS"',
          'TOTAL=0',
          'FOR I=5 TO 1 STEP -0.5',
          'IF I=4 THEN GOSUB ADD ELSE OUT "step",I',
          'NEXT',
          'END',
          ':ADD',
          'TOTAL=TOTAL+I',
          'RETURN',
          'EOP',
          'RUN "DEMO.BAS"',
          '',
        ].join('\r\n'),
      );
      expect(
        _line('LOOP UNTIL', ['EOF(1)<>0']),
        'LOOP UNTIL EOF(1)<>0\r\n',
      );
      expect(
        () => _line('FOR', ['I', '1', '10', '0']),
        throwsFormatException,
      );
      expect(
        () => _line('IF', ['I=4', '', 'PRINT 1']),
        throwsFormatException,
      );
      expect(
        () => _line('IF', ['I=4', 'OUT "${'A' * 250}"', '']),
        throwsFormatException,
      );
    },
  );

  test('BASIC functions preserve nested expressions and optional operands', () {
    expect(
      _line(r'RECORDSET$ ( )', [
        r'NAME$',
        '"TEST.CSV"',
        '1',
        '"Name"',
        'ASC(",")',
      ]),
      r'NAME$=RECORDSET$("TEST.CSV",1,"Name",ASC(","))'
      '\r\n',
    );
    expect(
      _line('INSTR( )', ['POS', '', r'DATA$', '"A,B"']),
      r'POS=INSTR(DATA$,"A,B")'
      '\r\n',
    );
    expect(
      _line('INSTR( )', ['POS', '2', r'DATA$', '"A,B"']),
      r'POS=INSTR(2,DATA$,"A,B")'
      '\r\n',
    );
    expect(
      _line(r'GETSETTING$()', [
        r'MODEL$',
        '"SYSTEM"',
        '"INFORMATION"',
        '"MODEL"',
        '""',
      ]),
      r'MODEL$=GETSETTING$("SYSTEM","INFORMATION","MODEL","")'
      '\r\n',
    );
    expect(() => _line(r'CHR$( )', [r'VALUE$', '256']), throwsFormatException);
    expect(() => _line(r'CHR$( )', ['VALUE', '13']), throwsFormatException);
    expect(
      () => _line('INSTR( )', ['POS', '', '', '"A"']),
      throwsFormatException,
    );
    expect(
      () => _line('INSTR( )', ['POS', '', r'DATA$,EXTRA$', '"A"']),
      throwsFormatException,
    );
    expect(
      () => _line('ABS( )', ['NUMBER', 'I+(2']),
      throwsFormatException,
    );
  });

  test(
    'file statements distinguish values and destinations on each handle',
    () {
      expect(_line('OPEN', ['F', 'DATA.DAT', '1']), 'OPEN F,"DATA.DAT",1\r\n');
      expect(
        _line('OPEN <expression>', ['', r'FILE$', '0']),
        r'OPEN FILE$,0'
        '\r\n',
      );
      expect(
        _line('PUT', ['1', '"a,b", ASC(","), 49']),
        'PUT 1,"a,b",ASC(","),49\r\n',
      );
      expect(
        _line('GET', ['0', r'ITEM$, N']),
        r'GET 0,ITEM$,N'
        '\r\n',
      );
      expect(() => _line('GET', ['2', 'ITEM']), throwsFormatException);
      expect(() => _line('GET', ['1', 'A+1']), throwsFormatException);
      expect(
        _line('COPY', ['U', 'DATA.DAT', 'F', 'BACKUP.DAT']),
        'COPY U,"DATA.DAT",F,"BACKUP.DAT"\r\n',
      );
      expect(
        () => _line('COPY', ['U', 'A.DAT', 'E', 'B.DAT']),
        throwsFormatException,
      );
    },
  );

  test('panel and port forms compose literal prompts and read-only values', () {
    expect(
      _line('MENU <items>', ['"TSPL"', 'Speed\nDensity', r'CHOICE$']),
      r'MENU "TSPL","Speed"+CHR$(13)+CHR$(10)+"Density",CHOICE$'
      '\r\n',
    );
    expect(
      _line('INPUT', ['EAN 13: ', '12', ';', r'E13$']),
      r'INPUT "EAN 13: ";12;E13$'
      '\r\n',
    );
    expect(
      _line('PREINPUT <character>', ['2']),
      r'PREINPUT CHR$(2)'
      '\r\n',
    );
    expect(_line('~#', ['Testing', '@1']), 'OUT "~#Testing~&@1"\r\n');
    expect(_line('OUT', ['USB', '"USB: "', ';', 'N']), 'OUT USB "USB: ";N\r\n');
    expect(_line('GPI2', ['ACTIVE']), 'ACTIVE=GPI2\r\n');
    expect(_line('LABEL <read>', ['TOTAL']), 'TOTAL=LABEL\r\n');
    expect(
      _line(r'_MODEL$', [r'MODEL$']),
      r'MODEL$=_MODEL$'
      '\r\n',
    );
  });
}
