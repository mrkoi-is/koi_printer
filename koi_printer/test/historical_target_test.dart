import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

import 'mock_printer_adapter.dart';

const epson = KoiPrinterProfile(
  id: 'verified',
  name: 'TM-T70',
  vendor: 'Epson',
  protocols: [KoiCommandProtocol.escPos],
  connections: [KoiConnectionType.ble],
  escPosCapabilities: KoiEscPosCapabilities(apg1013: KoiEpsonApg1013.t70),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('J2000 is monochrome while J2100 accepts all three color codes', () {
    for (final prefix in ['GS ( L', 'GS 8 L']) {
      for (final color in ['49', '50', '51']) {
        final program = KoiNativeProgram(
          protocol: KoiCommandProtocol.escPos,
          instructions: [
            ('$prefix <fn=113>', ['1', '1', color, '1', '1', '80']),
          ],
        );
        for (final model in [KoiEpsonApg1013.j2000, KoiEpsonApg1013.j2100]) {
          final issues = program.checkTarget(
            epson.copyWith(
              escPosCapabilities: KoiEscPosCapabilities(apg1013: model),
            ),
          );
          expect(
            issues.any((e) => e.isError),
            model == KoiEpsonApg1013.j2000 && color != '49',
          );
        }
      }
    }
  });
  test('TSPL media and command version boundaries', () {
    final profile = epson.copyWith(
      protocols: [KoiCommandProtocol.tspl],
      escPosCapabilities: null,
    );
    for (final (id, args, old, current) in [
      ('GPM', ['5', '1'], 'A2.15.110', 'A2.15.111'),
      ('GETSENSOR()', ['N', '"BATTERY VOLT"', ''], 'A2.04 EZC', 'A2.05 EZC'),
      ('GETSENSOR()', ['N', '"GAP"', ''], 'V6.74 EZ', 'V6.75 EZ'),
      ('DISPLAY CLS', <String>[], 'A1.89 EZ', 'A1.90 EZ'),
      ('SET MENULOCK', ['ON'], 'A2.16 EZD', 'A2.17 EZD'),
      for (final shape in ['', '0'])
        (
          'DMATRIX',
          [
            '22',
            '23',
            '400',
            '400',
            '126',
            '2',
            '270',
            shape,
            '132',
            '132',
            'AB',
          ],
          shape.isEmpty ? 'V6.88 EZ' : 'V8.00 EZ',
          shape.isEmpty ? 'V6.89 EZ' : 'V8.01 EZ',
        ),
      ('SIZE <width>', ['mm', '72'], 'V8.12', 'V8.13'),
      ('SIZE <width>', ['mm', '72'], 'A2.09 EZ', 'A2.10 EZ'),
      (
        'LIMITFEED <paper>',
        ['inch', '3', '2.5', '0.125'],
        'V6.98.6 EZ',
        'V6.98.7 EZ',
      ),
      ('LIMITFEED', ['dot', '576'], 'V6.33 EZ', 'V6.34 EZ'),
      ('GAP', ['mm', '25.5', '0'], 'V6.20 EZ', 'V6.21 EZ'),
      ('BLINE', ['inch', '2', '0'], 'V6.20 EZ', 'V6.21 EZ'),
      ('OFFSET', ['dot', '-15'], 'V6.26 EZ', 'V6.27 EZ'),
      ('AUTODETECT', <String>[], 'V6.85 EZ', 'V6.86 EZ'),
      ('AUTODETECT <size>', ['416', '16'], 'V6.85 EZ', 'V6.86 EZ'),
      ('ELLIPSE', ['10', '120', '100', '400', '5'], 'V6.90 EZ', 'V6.91 EZ'),
      ('BOX RADIUS', ['0', '0', '40', '40', '1', '0'], 'V5.27 EZ', 'V5.28 EZ'),
      ('DELAY', ['1200'], 'V6.33 EZ', 'V6.34 EZ'),
      ('EOJ', <String>[], 'V6.38 EZ', 'V6.39 EZ'),
      (
        'MPDF417',
        ['9', '18', '0', '2', '8', '3', 'AB'],
        'V6.60 EZ',
        'V6.61 EZ',
      ),
      (
        'TLC39',
        ['9', '18', '0', '40', '2', '4', '2', '4', '012345', 'AB123'],
        'V6.88 EZ',
        'V6.89 EZ',
      ),
      (
        'BARCODE LOGMARS',
        ['400', '160', '60', '3', '180', '2', '4', '1', 'A B-7'],
        'V6.87 EZ',
        'V6.88 EZ',
      ),
      (
        'BARCODE PLANET',
        ['400', '160', '60', '3', '0', '2', '2', '3', '1234567890123'],
        'V6.88 EZ',
        'V6.89 EZ',
      ),
      (
        'BARCODE DPI',
        ['400', '160', '60', '3', '90', '2', '6', '0', '01020304050'],
        'V6.90 EZ',
        'V6.91 EZ',
      ),
    ]) {
      final program = KoiNativeProgram(
        protocol: KoiCommandProtocol.tspl,
        instructions: [(id, args)],
      );
      Iterable<KoiDiagnostic> check(String v) => program
          .checkTarget(
            profile,
            firmware: KoiFirmwareBinding(
              deviceId: 'D',
              profileId: profile.id,
              version: v,
              source: KoiFirmwareSource.manual,
              confirmedAt: DateTime.utc(2026),
            ),
          )
          .where((d) => d.code != 'unverifiedRaw');
      expect(check(old).single.code, 'unsupportedFirmware', reason: id);
      expect(check(current), isEmpty, reason: id);
      expect(check('unknown').single.isError, isFalse);
      if (id == 'GPM') {
        expect(check('A2.15').single.code, 'unknownFirmware');
        expect(check('A2.16'), isEmpty);
      }
      if (current.endsWith('EZD') || current.endsWith('EZC')) {
        expect(check('A2.99 EZ').single.code, 'unknownFirmware');
        expect(check('A2.99').single.code, 'unknownFirmware');
      }
      if (id == 'LIMITFEED <paper>') {
        expect(check('V6.98 EZ').single.code, 'unknownFirmware');
        expect(check('V6.98.10 EZ'), isEmpty);
      }
    }
  });
  test('label marks only gate above one inch on the active sensor', () async {
    final profile = epson.copyWith(
      protocols: [KoiCommandProtocol.tspl],
      escPosCapabilities: null,
    );
    for (final type in KoiLabelPaperType.values) {
      for (final size in [25, 26]) {
        final doc = KoiLabelDocument(
          elements: [
            KoiLabelSetupElement(
              widthMm: 50,
              heightMm: 70,
              paperType: type,
              gapMm: size,
              blackMarkMm: size,
            ),
            const KoiLabelPrintElement(),
          ],
        );
        final prepared = await KoiPreviewRenderer.prepare(
          document: doc,
          profile: profile,
          firmware: KoiFirmwareBinding(
            deviceId: 'D',
            profileId: profile.id,
            version: 'V6.20 EZ',
            source: KoiFirmwareSource.manual,
            confirmedAt: DateTime.utc(2026),
          ),
        );
        final blocked = type != KoiLabelPaperType.continuous && size == 26;
        expect(
          prepared.diagnostics.any((d) => d.code == 'unsupportedFirmware'),
          blocked,
        );
        expect(
          prepared.pages.isEmpty,
          blocked,
          reason: prepared.diagnostics.toString(),
        );
      }
    }
  });
  test(
    'APG is explicit and survives profile round trips without alias matching',
    () {
      for (final model in KoiEpsonApg1013.values) {
        final input = epson.copyWith(
          escPosCapabilities: KoiEscPosCapabilities(
            apg1013: model,
            maxRasterRows: 100,
          ),
        );
        final copy = KoiPrinterProfile.fromJson(input.toJson());
        expect(copy.escPosCapabilities!.apg1013, model);
        expect(
          copy.escPosCapabilities!.rasterRowLimit,
          model.rasterRows == 0 ? 0 : 100,
        );
      }
      final plain = epson.copyWith(escPosCapabilities: null);
      expect(
        KoiPrinterProfile.fromJson(plain.toJson()).escPosCapabilities,
        isNull,
      );
      expect(
        () => KoiPrinterProfile.fromJson({
          ...plain.toJson(),
          'escPosCapabilities': {'apg1013': 'TM-T70II'},
        }),
        throwsFormatException,
      );
    },
  );
  test(
    'a historical violation on a later ticket stops the entire job',
    () async {
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final queue = KoiPrintJobQueue(adapter: adapter);
      addTearDown(adapter.dispose);
      addTearDown(queue.close);
      final frame = [29, 118, 48, 48, 1, 0, 0, 9, ...List.filled(2304, 0)];
      final source = KoiTicketDocument(
        elements: [
          KoiRawBytesElement([27, 64, ...frame]),
        ],
      );
      for (final mode in KoiCompatibilityMode.values) {
        final options = KoiPrintOptions(compatibility: mode);
        final preview = await KoiPreviewRenderer.prepare(
          document: source,
          profile: epson,
          options: options,
        );
        expect(preview.pages, isEmpty);
        expect(preview.diagnostics.first.code, 'unsupportedParameter');
        final result = await queue.submit(
          KoiPrintRequest(
            documents: [
              const KoiTicketDocument(elements: [KoiTextElement(text: 'OK')]),
              source,
            ],
            options: options,
          ),
          profile: epson,
        );
        expect(result, isA<KoiPrintFailure>());
        expect(result.diagnostics.first.code, 'unsupportedParameter');
        expect(adapter.sentChunks, isEmpty);
      }
      final legacy = await KoiPreviewRenderer.prepare(
        document: source,
        profile: epson.copyWith(escPosCapabilities: null),
      );
      expect(legacy.pages, hasLength(1));
      expect(legacy.diagnostics.single.code, 'unverifiedRaw');
    },
  );
  test(
    'raw element splits preserve packet boundaries and diagnostics',
    () async {
      const invalid = [29, 40, 77, 2, 0, 1, 255];
      const image = [29, 118, 48, 0, 7, 0, 1, 0, ...invalid];
      final profile = epson.copyWith(
        escPosCapabilities: const KoiEscPosCapabilities(
          apg1013: KoiEpsonApg1013.j2000,
        ),
      );
      final adapter = MockPrinterAdapter(
        initialState: KoiConnectionState.ready,
      );
      final queue = KoiPrintJobQueue(adapter: adapter);
      addTearDown(adapter.dispose);
      addTearDown(queue.close);
      for (final wire in [image, invalid]) {
        for (var split = 0; split <= wire.length; split++) {
          final doc = KoiTicketDocument(
            elements: [
              KoiRawBytesElement(wire.sublist(0, split)),
              const KoiRawBytesElement([]),
              KoiRawBytesElement(wire.sublist(split)),
            ],
          );
          final preview = await KoiPreviewRenderer.prepare(
            document: doc,
            profile: profile,
          );
          final errors = preview.diagnostics.where((d) => d.isError);
          if (wire == image) {
            expect(errors, isEmpty);
            expect(preview.pages, hasLength(1));
          } else {
            expect(errors.single.code, 'unsupportedParameter');
            expect(
              errors.single.path,
              split == 0
                  ? 'documents[0].elements[2]'
                  : 'documents[0].elements[0]',
            );
            final job = await queue.submit(
              KoiPrintRequest(documents: [doc]),
              profile: profile,
            );
            expect(job, isA<KoiPrintFailure>());
            expect(adapter.sentChunks, isEmpty);
          }
        }
      }
    },
  );

  test('raw binary payloads never become instructions', () {
    const caps = KoiEscPosCapabilities(apg1013: KoiEpsonApg1013.j2000);
    const wrong = [29, 40, 77, 2, 0, 1, 255];
    const image = [29, 118, 48, 0, 7, 0, 1, 0, ...wrong];
    Iterable<KoiDiagnostic> errors(List<int> bytes) => koiCompatibilityIssues(
      KoiTicketDocument(elements: [KoiRawBytesElement(bytes)]),
      KoiCommandProtocol.escPos,
      mode: KoiCompatibilityMode.compatible,
      profileId: 'p',
      escPos: caps,
    ).where((d) => d.isError);
    for (final density in [0, 1, 32, 33]) {
      final strip = [
        27,
        64,
        27,
        116,
        0,
        27,
        97,
        1,
        27,
        51,
        24,
        27,
        42,
        density,
        if (density < 32) 9 else 3,
        0,
        ...wrong,
        0,
        0,
      ];
      expect(errors(strip), isEmpty);
      for (var i = 0; i < strip.length; i++) {
        expect(errors(strip.take(i).toList()), isEmpty);
      }
      expect(errors([...strip, ...wrong]).single.code, 'unsupportedParameter');
    }
    expect(errors(image), isEmpty);
    expect(errors([...image, ...wrong]), hasLength(1));
    expect(errors([65, ...wrong]), isEmpty);
    for (var length = 0; length < image.length; length++) {
      expect(errors(image.take(length).toList()), isEmpty);
    }
    expect(errors([29, 40, 69, 7, 0, 5, 3, 2, 0, 4, 2, 0]), hasLength(1));
    expect(
      errors([
        28,
        113,
        2,
        1,
        0,
        1,
        0,
        ...List.filled(8, 0),
        1,
        0,
        65,
        2,
        ...List.filled(577 * 8, 0),
      ]),
      hasLength(1),
    );
  });
  test('generic CPCL setter preserves its bytes and reports the conflict', () {
    for (final verb in ['SETVAR', 'setvar']) {
      final program = KoiNativeProgram(
        protocol: KoiCommandProtocol.cpcl,
        instructions: [
          (verb, ['device.unpause', 'now']),
        ],
      );
      expect(
        ascii.decode(program.bytes),
        '! U1 $verb "device.unpause" "now"\r\n',
      );
      for (final mode in KoiCompatibilityMode.values) {
        expect(
          program.sgdConflicts(mode).single.isError,
          mode == KoiCompatibilityMode.strict,
        );
      }
    }
  });
  for (final p in [KoiCommandProtocol.zpl, KoiCommandProtocol.cpcl]) {
    for (final f in KoiSgdFraming.values) {
      test('$p $f pause and resume never exchange verbs', () {
        for (final arg in ['', 'now']) {
          final program = KoiNativeProgram(
            protocol: p,
            framing: f,
            instructions: [
              ('do device.unpause', [arg]),
            ],
          );
          final expected = 'do "device.unpause" "$arg"';
          expect(ascii.decode(program.bytes), switch (f) {
            KoiSgdFraming.crLf => '! U1 $expected\r\n',
            KoiSgdFraming.space => '! U1 $expected ',
            KoiSgdFraming.batch => '! U $expected END \r\n',
          });
          expect(
            () => KoiNativeProgram(
              protocol: p,
              framing: f,
              instructions: [
                ('setvar device.unpause', [arg]),
              ],
            ),
            throwsA(
              isA<FormatException>().having(
                (e) => e.message,
                'suggestion',
                contains('do device.unpause'),
              ),
            ),
          );
        }
      });
    }
  }
}
