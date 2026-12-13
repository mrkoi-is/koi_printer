import 'dart:convert';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:koi_printer_command/src/renderer/koi_codepage.dart';
import 'package:test/test.dart';

class _CustomEncoding extends Encoding {
  @override
  String get name => 'printer-custom';

  @override
  Converter<List<int>, String> get decoder => latin1.decoder;

  @override
  Converter<String, List<int>> get encoder => latin1.encoder;
}

KoiLabelDocument _labelFor(String? page) => KoiLabelDocument(
  elements: [KoiLabelSetupElement(widthMm: 50, heightMm: 30, codepage: page)],
);

void main() {
  test('GBK and Thai42 codecs validate the complete byte range', () {
    expect(koiEncodeCodePage('界', KoiCodePage.gbk), [0xbd, 0xe7]);
    expect(koiDecodeCodePage([0x41, 0xa1, 0xeb], KoiCodePage.thai42), 'Aกั้');
    for (final invalid in [-1, 256, 0x9a, 0xff]) {
      expect(
        () => koiDecodeCodePage([invalid], KoiCodePage.thai42),
        throwsFormatException,
      );
    }
    expect(koiTsplCodePage(_CustomEncoding()), isNull);
  });

  test('ESC/POS Thai42 uses Epson page 20 glyphs and combined marks', () {
    const text = 'A กิ ๕ ↑→ กั้ กิ์ กื๋';
    const expected = [
      0x41,
      0x20,
      0xa1,
      0xd9,
      0x20,
      0x95,
      0x20,
      0x8d,
      0x8e,
      0x20,
      0xa1,
      0xeb,
      0x20,
      0xa1,
      0xf2,
      0x20,
      0xa1,
      0xfe,
    ];
    expect(koiEncodeCodePage(text, KoiCodePage.thai42), expected);
    expect(koiEncodeCodePage('เแโใไ ะํา', KoiCodePage.thai42), [
      0xd0,
      0xd1,
      0xd2,
      0xd3,
      0xd4,
      0x20,
      0xcc,
      0xde,
      0xce,
    ]);
    final compiled = const KoiEscPosRenderer().render(
      const KoiTicketDocument(
        codePage: KoiCodePage.thai42,
        elements: [KoiTextElement(text: text)],
      ),
    );
    expect(compiled.diagnostics, isEmpty);
    expect(compiled.chunks.single.take(5), [0x1b, 0x40, 0x1b, 0x74, 20]);
    expect(
      latin1.decode(compiled.chunks.single),
      contains(latin1.decode(expected)),
    );
    expect(
      () => koiEncodeCodePage('😀', KoiCodePage.thai42),
      throwsFormatException,
    );
  });

  test(
    'Thai42 columns fit combined marks without clipping the second rune',
    () {
      const page = KoiCodePage.thai42;
      const row = KoiTextRowElement(columns: [KoiTextColumn(text: 'กั้ก')]);
      expect(KoiLayoutPlanner.columns(row, 24, codePage: page), ['กั้']);
      expect(KoiLayoutPlanner.textCellCount('กั้', page), 2);
      expect(KoiLayoutPlanner.textCellCount('กั้ก', page), 3);
      expect(KoiLayoutPlanner.textCellCount('A界', KoiCodePage.gbk), 3);
    },
  );

  const codePageLabel = KoiLabelDocument(
    elements: [
      KoiLabelSetupElement(widthMm: 50, heightMm: 30, codepage: '8859-1'),
      KoiPositionedTextElement(x: 5, y: 5, text: 'é'),
      KoiLabelPrintElement(),
    ],
  );

  test('TSPL ISO-8859-1 emits the documented selector and encoded text', () {
    final result = const KoiTsplRenderer().render(codePageLabel);
    expect(result.diagnostics, isEmpty);
    final wire = result.chunks.map(latin1.decode);
    expect(wire, contains('CODEPAGE 8859-1\r\n'));
    expect(
      wire,
      contains('TEXT 5,5,"TSS24.BF2",0,1,1,"é"\r\n'),
    );
    for (final page in ['8859-1', 'ISO8859-1', 'iso-8859-1']) {
      expect(koiLabelEncoding(_labelFor(page)), same(latin1));
    }
  });

  test('unsupported label code pages return diagnostics and no bytes', () {
    final unsupported = _labelFor('UTF-16').copyWith(
      elements: [
        ..._labelFor('UTF-16').elements,
        ...codePageLabel.elements.skip(1),
      ],
    );
    for (final renderer in [const KoiCpclRenderer(), const KoiTsplRenderer()]) {
      final result = renderer.render(unsupported, dotsPerLine: 300);
      expect(result.chunks, isEmpty);
      expect(result.diagnostics.single.code, 'invalidCodePage');
      expect(result.diagnostics.single.property, 'codepage');
      expect(result.layout.widthDots, 300);
    }
  });

  test(
    'verified label code pages emit and decode their own character bytes',
    () {
      for (final (setting, nativeName, page, text, value) in const [
        ('PC437', '437', KoiCodePage.pc437, '╒', 0xd5),
        ('cp850', '850', KoiCodePage.pc850, 'ı', 0xd5),
        (' PC860 ', '860', KoiCodePage.pc860, 'Á', 0x86),
        ('PC863', '863', KoiCodePage.pc863, '¸', 0xa5),
        ('PC865', '865', KoiCodePage.pc865, 'ø', 0x9b),
        ('WPC1252', '1252', KoiCodePage.wpc1252, '€', 0x80),
        ('PC866', '866', KoiCodePage.pc866, 'Ё', 0xf0),
        ('PC852', '852', KoiCodePage.pc852, 'ą', 0xa5),
      ]) {
        final encoding = koiLabelEncoding(_labelFor(setting));
        expect(encoding.name, page.name);
        expect(koiTsplCodePage(encoding), nativeName);
        expect(encoding.encode(text), [value]);
        expect(encoding.decode([value]), text);
        expect(koiEncodeCodePage(text, page), [value]);
        expect(() => encoding.encode('😀'), throwsFormatException);
      }
    },
  );

  test('label code pages retain fallback and reject invalid input bytes', () {
    expect(koiLabelEncoding(_labelFor(null), fallback: ascii), same(ascii));
    expect(
      koiLabelEncoding(const KoiTicketDocument(elements: []), fallback: latin1),
      same(latin1),
    );
    expect(koiTsplCodePage(koiLabelEncoding(_labelFor('UTF8'))), 'UTF-8');
    expect(koiTsplCodePage(koiLabelEncoding(_labelFor('CP936'))), '936');
    expect(() => koiLabelEncoding(_labelFor('UTF-16')), throwsUnsupportedError);
    final windows = koiLabelEncoding(_labelFor('1252'));
    for (final invalid in [-1, 0x81, 256]) {
      expect(() => windows.decode([invalid]), throwsFormatException);
    }
  });
}
