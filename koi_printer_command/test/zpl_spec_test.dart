import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';
import 'package:zxing2/qrcode.dart' as zxing;

const _zpl = KoiZplRenderer();
const _setup = KoiLabelSetupElement(widthMm: 80, heightMm: 50);

KoiLabelDocument _label(List<KoiLabelElement> fields) =>
    KoiLabelDocument(elements: [_setup, ...fields]);

String _print(KoiLabelDocument label) {
  final result = _zpl.render(label);
  expect(result.isValid, isTrue, reason: result.diagnostics.join('\n'));
  return ascii.decode(result.chunks.expand((chunk) => chunk).toList());
}

void main() {
  test(
    'ZPL block emits exact right-aligned rotated origins across blank lines',
    () {
      const block = KoiLabelBlockTextElement(
        x: 180,
        y: 180,
        width: 60,
        height: 90,
        text: 'A\n\nBC',
        align: 2,
      );
      for (final (angle, first, second, direction) in [
        (90, '180,228', '132,216', 'R'),
        (180, '132,180', '144,132', 'I'),
        (270, '180,132', '228,144', 'B'),
      ]) {
        final wire = _print(_label([block.copyWith(rotation: angle)]));
        expect(wire, contains('^FO$first^A0$direction,24,12^FH_^FDA^FS'));
        expect(wire, contains('^FO$second^A0$direction,24,12^FH_^FDBC^FS'));
      }
      for (final (field, message) in [
        (block.copyWith(width: 11), 'glyph exceeds'),
        (block.copyWith(rotation: 90, x: 40), 'origin is outside'),
      ]) {
        final result = _zpl.render(_label([field]));
        expect(result.chunks, isEmpty);
        expect(result.diagnostics.single.message, contains(message));
      }
    },
  );

  test('ZPL high-correction QR bitmap keeps the full rotated quiet zone', () {
    const qr = KoiPositionedQrCodeElement(
      x: 180,
      y: 180,
      data: 'A',
      cellSize: 2,
      eccLevel: 'H',
    );
    for (final (rotation, x, y) in [(180, 130, 130), (270, 172, 130)]) {
      final field = qr.copyWith(rotation: rotation);
      final bitmap = KoiZplRenderer.qrBitmap(field);
      expect((bitmap.x, bitmap.y), (x, y));
      final decoded = img.decodePng(bitmap.imageBytes)!;
      expect((decoded.width, decoded.height), (58, 58));
      expect(_print(_label([field])), contains('^FO$x,$y^GFA,'));
    }
  });

  test('host text accepts only the supported font aliases', () {
    const field = KoiPositionedTextElement(x: 30, y: 30, text: '界');
    for (final font in [
      'SarasaMono',
      'packages/koi_printer/SarasaMono',
      'OTHER.TTF',
    ]) {
      final diagnostics = _zpl.validate(
        _label([field.copyWith(font: font)]),
        hostText: true,
      );
      expect(diagnostics.any((e) => e.property == 'font'), font == 'OTHER.TTF');
    }
  });

  test(
    'the shared pattern API rejects unsupported types and zero dimensions',
    () {
      expect(
        koiBinaryBarcodeRuns(KoiBarcodeType.code128, 'AB', narrow: 1, wide: 2),
        isEmpty,
      );
      expect(
        koiBinaryBarcodeRuns(KoiBarcodeType.code39, 'AB', narrow: 0, wide: 2),
        isEmpty,
      );
      expect(
        koiBinaryBarcodeRuns(KoiBarcodeType.code39, 'AB', narrow: 1, wide: 0),
        isEmpty,
      );
    },
  );

  test('ZPL canonicalizes aliases and rejects invalid linear data', () {
    const field = KoiPositionedBarcodeElement(
      x: 220,
      y: 170,
      type: 'CODE128',
      data: 'A12',
      readable: 0,
    );
    for (final (type, data, wire) in [
      ('CODE128', 'A12', '^BC'),
      ('JAN8', '9638507', '^B8'),
      ('I2OF5', '1234', '^B2'),
      ('25', '1234', '^B2'),
    ]) {
      expect(
        _print(_label([field.copyWith(type: type, data: data)])),
        contains(wire),
      );
    }
    for (final (change, message) in [
      (field.copyWith(data: 'A\x01'), 'printable ASCII'),
      (field.copyWith(type: 'UNKNOWN'), 'Unsupported ZPL'),
      (field.copyWith(type: 'ITF', data: '123'), 'even number of digits'),
      (
        field.copyWith(type: '39', data: 'abc'),
        'outside the supported barcode alphabet',
      ),
      (field.copyWith(type: 'CODABAR', data: '1234'), 'start and stop'),
      (field.copyWith(type: 'EAN8', data: '12'), 'Retail barcode requires'),
      (
        field.copyWith(type: 'UPCA', height: 10000, data: '03600029145'),
        'height must be',
      ),
      (field.copyWith(type: 'UPCE', data: 'A12345'), 'requires digits'),
      (field.copyWith(type: 'UPCE', data: '1123456'), 'system 0'),
      (field.copyWith(type: 'UPCE', data: '120453'), 'canonical'),
      (field.copyWith(type: 'UPCE', data: '04252615'), 'check digit'),
      (
        field.copyWith(type: '39', data: 'ABC', narrow: 3, wide: 7),
        'barcode ratio',
      ),
      (field.copyWith(data: '>' * 1536), 'field capacity'),
    ]) {
      expect(
        () => KoiZplRenderer.linearBarcodeLayout(change),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains(message),
          ),
        ),
      );
    }
  });

  test(
    'ZPL readable captions include the retail check and normalize Code 93',
    () {
      const field = KoiPositionedBarcodeElement(
        x: 220,
        y: 250,
        type: 'EAN8',
        data: '9638507',
      );
      for (final rotation in [180, 270]) {
        final barcode = field.copyWith(rotation: rotation);
        expect(
          KoiZplRenderer.linearBarcodeLayout(barcode).captionText,
          '96385074',
        );
        expect(_print(_label([barcode])), contains('^FD96385074^FS'));
      }
      expect(
        KoiZplRenderer.linearBarcodeLayout(
          field.copyWith(type: '93', data: 'A\x01\x7f'),
        ).captionText,
        'A  ',
      );
    },
  );

  test('ZPL Code 93 counts every shift and enforces quiet zones', () {
    const setup = KoiLabelSetupElement(widthMm: 40, heightMm: 30);
    const field = KoiPositionedBarcodeElement(
      type: '93',
      x: 100,
      y: 20,
      data: 'Aa?&',
      readable: 0,
    );
    KoiLabelDocument job(KoiPositionedBarcodeElement barcode) =>
        KoiLabelDocument(elements: [setup, barcode]);
    expect(_print(job(field)), contains("^FH_^FDA)A'J(F^FS"));
    expect(KoiZplRenderer.linearBarcodePattern(field).layout.widthDots, 200);
    final invalid = _zpl.render(job(field.copyWith(x: 101)));
    expect(invalid.chunks, isEmpty);
    expect(invalid.diagnostics.single.path, 'elements[1]');
    expect(invalid.diagnostics.single.message, contains('quiet zone'));
    expect(
      _print(job(field.copyWith(data: '\x00\x1f\x7f'))),
      contains("^FD'U'E'T^FS"),
    );
  });

  test('ZPL native Code 93 field converts all 128 ASCII values', () {
    final field = KoiNativeCommandCatalog.forProtocol(KoiCommandProtocol.zpl)
        .singleWhere((command) => command.id == '^FD <Code 93>');
    final input = List.generate(
      128,
      (byte) => byte.toRadixString(16).padLeft(2, '0'),
    ).join(' ');
    const expected =
        "'U&A&B&C&D&E&F&G&H&I&J&K&L&M&N&O"
        "&P&Q&R&S&T&U&V&W&X&Y&Z'A'B'C'D'E "
        r'(A(B(C$%(F(G(H(I(J+(L-./'
        "0123456789(Z'F'G'H'I'J"
        "'VABCDEFGHIJKLMNO"
        "PQRSTUVWXYZ'K'L'M'N'O"
        "'W)A)B)C)D)E)F)G)H)I)J)K)L)M)N)O"
        ")P)Q)R)S)T)U)V)W)X)Y)Z'P'Q'R'S'T";
    expect(field.encode([input]), ascii.encode('^FH_^FD$expected'));
    expect(() => field.encode(['80']), throwsFormatException);
    expect(() => field.encode(['61' * 1537]), throwsFormatException);
    final syntax = KoiZplSyntax(formatPrefix: 0x26);
    expect(
      field.encodeWithZplSyntax(['01 61'], syntax).bytes,
      ascii.encode('&FH_&FD_26A)A'),
    );
  });

  test('ZPL rejects out-of-range text blocks and quoted field capacity', () {
    const block = KoiLabelBlockTextElement(
      x: 24,
      y: 24,
      width: 200,
      height: 80,
      text: 'TEST',
    );
    for (final (field, code, property) in [
      (block.copyWith(width: 0), 'invalidTextSize', null),
      (block.copyWith(align: 3), 'unsupported', 'align'),
      (block.copyWith(fit: 1), 'unsupported', 'fit'),
      (block.copyWith(text: 'A' * 3100), 'invalidText', 'text'),
      (
        KoiLabelImageElement(
          x: 24,
          y: 24,
          width: 0,
          imageBytes: Uint8List(0),
        ),
        'invalidImage',
        null,
      ),
    ]) {
      final result = _zpl.render(_label([field]));
      expect(result.chunks, isEmpty);
      expect(
        result.diagnostics.map((item) => (item.code, item.property)),
        contains((code, property)),
      );
    }
  });

  test('ZPL rasterized QR honors medium and quartile correction', () {
    const field = KoiPositionedQrCodeElement(
      x: 200,
      y: 50,
      data: 'ABC45',
      cellSize: 4,
      rotation: 90,
    );
    for (final level in ['M', 'Q']) {
      final symbol = field.copyWith(eccLevel: level);
      final raster = KoiZplRenderer.qrBitmap(symbol);
      expect(raster.x, 100);
      expect(raster.y, 34);
      expect(img.decodePng(raster.imageBytes)!.width, 116);
      expect(_print(_label([symbol])), contains('^GFA,'));
    }
  });

  test('ZPL checks label sizes before converting millimeters to dots', () {
    final outOfRange = int.parse('2305843009213693953');
    for (final setup in [
      _setup.copyWith(widthMm: outOfRange),
      _setup.copyWith(heightMm: outOfRange),
    ]) {
      final result = _zpl.render(
        KoiLabelDocument(elements: [setup, const KoiLabelPrintElement()]),
      );
      expect(result.chunks, isEmpty);
      final field = result.diagnostics.singleWhere(
        (diagnostic) => diagnostic.path == 'elements[0]',
      );
      expect(field.code, 'invalidSize');
    }
  });

  test(
    'ZPL rejects invisible fields past label home with their original index',
    () {
      const setup = KoiLabelSetupElement(
        widthMm: 20,
        heightMm: 20,
        referenceX: 12,
      );
      const first = KoiLabelLineElement(x: 20, y: 20, width: 30, height: 1);
      for (final outside in <KoiLabelElement>[
        const KoiLabelBoxElement(x: 152, y: 20, width: 20, height: 20),
        const KoiLabelCircleElement(x: 152, y: 20, diameter: 20),
        const KoiLabelEllipseElement(x: 152, y: 20, width: 20, height: 20),
        const KoiLabelDiagonalElement(x: 152, y: 20, xEnd: 172, yEnd: 40),
        const KoiPositionedTextElement(x: 152, y: 20, text: 'SHIP'),
        const KoiLabelBlockTextElement(
          x: 152,
          y: 20,
          width: 60,
          height: 48,
          text: 'BOX',
        ),
      ]) {
        final result = _zpl.render(
          KoiLabelDocument(
            elements: [setup, first, const KoiLabelPrintElement(), outside],
          ),
        );
        expect(result.chunks, isEmpty);
        expect(result.diagnostics.single.path, 'elements[3]');
      }
      expect(
        _print(
          const KoiLabelDocument(
            elements: [
              setup,
              KoiLabelCircleElement(x: 147, y: 20, diameter: 20),
              KoiLabelDiagonalElement(x: 152, y: 20, xEnd: 140, yEnd: 40),
            ],
          ),
        ),
        contains('^GC20'),
      );
    },
  );

  test('ZPL geometry encoding errors identify the field', () {
    final result = _zpl.render(
      _label([
        const KoiLabelPrintElement(),
        const KoiPositionedQrCodeElement(x: 15, y: 50, data: 'A', cellSize: 4),
      ]),
    );
    expect(result.chunks, isEmpty);
    expect(result.diagnostics.single.path, 'elements[2]');
    expect(result.diagnostics.single.message, contains('quiet zone'));
  });

  test('writes one independently printable Zebra format per label page', () {
    final result = _zpl.render(
      _label([
        const KoiPositionedTextElement(x: 3, y: 7, text: 'A082'),
        const KoiLabelPrintElement(copies: 2, sets: 3),
        const KoiLabelLineElement(x: 10, y: 12, width: 40, height: 2),
      ]),
      dotsPerLine: 832,
    );
    expect(result.layout.widthDots, 640);
    expect(result.layout.dpi, 203);
    const header = '^XA\n^PW640^LL400,Y\n^LH0,0\n^PON\n^CI13^FWN^LRN^PMN\n';
    expect(result.chunks.map(ascii.decode), [
      '$header^FO3,7^A0N,24,12^FH_^FDA082^FS\n^PQ6,0,0,N\n^XZ\n',
      '$header^FO10,12^GB40,2,2,B,0^FS\n^PQ1,0,0,N\n^XZ\n',
    ]);
    expect(_zpl.protocol, KoiCommandProtocol.zpl);
  });

  test('uses hardware dots/mm and the authored origin at 300 DPI', () {
    const doc = KoiLabelDocument(
      elements: [
        KoiLabelSetupElement(
          widthMm: 74,
          heightMm: 45,
          dpi: 300,
          paperType: KoiLabelPaperType.continuous,
          direction: KoiLabelDirection.backward,
          referenceX: 4,
          referenceY: 3,
        ),
        KoiPositionedTextElement(x: 35, y: 80, text: 'ABC', rotation: 90),
      ],
    );
    expect(koiZplDotsPerMillimeter(203), 8);
    expect(koiZplDotsPerMillimeter(300), 12);
    expect(() => koiZplDotsPerMillimeter(204), throwsArgumentError);
    expect(
      _print(doc),
      contains('^PW888^LL540,Y\n^LH4,3\n^POI\n'),
    );
    final tooNarrow = _zpl.render(
      doc,
      context: const KoiRenderContext(dotsPerLine: 887),
    );
    expect(tooNarrow.diagnostics.single.property, 'widthMm');
    expect(tooNarrow.chunks, isEmpty);
  });

  test('can preserve calibrated length on gap and mark media', () {
    final result = const KoiZplRenderer(labelLengthAppliesToAllMedia: false)
        .render(_label([const KoiLabelPrintElement()]));
    expect(result.isValid, isTrue);
    expect(ascii.decode(result.chunks.single), contains('^PW640^LL400,N'));
  });

  test('retains printer media tracking for every structured job', () {
    for (final paperType in KoiLabelPaperType.values) {
      final label = KoiLabelDocument(
        elements: [
          _setup.copyWith(paperType: paperType),
          const KoiLabelLineElement(x: 10, y: 20, width: 20, height: 1),
          const KoiLabelPrintElement(),
          const KoiLabelLineElement(x: 15, y: 20, width: 20, height: 1),
        ],
      );
      final result = _zpl.render(label);
      expect(result.isValid, isTrue, reason: '$paperType');
      expect(result.chunks.length, 2);
      for (final page in result.chunks.map(ascii.decode)) {
        expect(page, startsWith('^XA\n^PW640^LL400,Y\n'));
        expect(page, isNot(contains('^MN')), reason: '$paperType');
      }
    }
  });

  test('draws native shapes and scopes inverse to the preceding area', () {
    final text = _print(
      _label([
        const KoiLabelBoxElement(x: 4, y: 5, width: 80, height: 30),
        const KoiPositionedTextElement(x: 10, y: 8, text: 'Pre'),
        const KoiLabelReverseElement(x: 4, y: 5, width: 80, height: 30),
        const KoiPositionedTextElement(x: 40, y: 8, text: 'Post'),
        const KoiLabelCircleElement(x: 4, y: 60, diameter: 9),
        const KoiLabelEllipseElement(x: 20, y: 60, width: 21, height: 13),
        const KoiLabelDiagonalElement(x: 60, y: 40, xEnd: 51, yEnd: 31),
        const KoiLabelDiagonalElement(x: 70, y: 31, xEnd: 61, yEnd: 40),
        const KoiLabelDiagonalElement(x: 42, y: 32, xEnd: 42, yEnd: 46),
      ]),
    );
    expect(text, contains('^FO4,5^GB80,30,2,B,0^FS\n'));
    expect(text, contains('^FDPre^FS\n^FO4,5^FR^GB80,30,30,B,0^FS\n'));
    expect(text, contains('^FS\n^FO40,8^A0N,24,12^FH_^FDPost^FS\n'));
    expect(text, contains('^FO4,60^GC9,2,B^FS\n'));
    expect(text, contains('^FO20,60^GE21,13,2,B^FS\n'));
    expect(text, contains('^FO51,31^GD10,10,2,B,L^FS\n'));
    expect(text, contains('^FO61,31^GD10,10,2,B,R^FS\n'));
    expect(text, contains('^FO42,32^GB2,15,2,B,0^FS\n'));
  });

  test(
    'escapes ordinary ASCII fields and lays out text within block height',
    () {
      final text = _print(
        _label([
          const KoiPositionedTextElement(x: 20, y: 15, text: r'A^XZ~_\",'),
          const KoiLabelBlockTextElement(
            x: 10,
            y: 30,
            width: 60,
            height: 49,
            text: 'AB\r\nCD\nEF',
            align: 1,
            space: 1,
          ),
        ]),
      );
      expect(text, contains('^FH_^FDA_5EXZ_7E_5F_5C",^FS'));
      expect(text, contains('^FO28,30^A0N,24,12^FH_^FDAB^FS\n'));
      expect(text, contains('^FO28,55^A0N,24,12^FH_^FDCD^FS\n'));
      expect(text, isNot(contains('^FDEF')));
      expect(RegExp(r'\^XZ').allMatches(text), hasLength(1));
    },
  );

  test('emits native 1D symbologies with ZPL-specific data representation', () {
    const contracts = [
      ('128', r'X>^~_\"Y', '^BCN,65,N,N,N,N^FH_^FD>:X>0><>=_5F_5C"Y^FS'),
      ('CODE39', 'Q123-X', '^B3N,N,65,N,N^FH_^FDQ123-X^FS'),
      ('CODE93', 'Q123-X', '^BAN,65,N,N,N^FH_^FDQ123-X^FS'),
      ('JAN13', '4006381333931', '^BEN,65,N,N^FH_^FD400638133393^FS'),
      ('EAN8', '55123457', '^B8N,65,N,N^FH_^FD5512345^FS'),
      ('UPCA', '036000291452', '^BUN,65,N,N,Y^FH_^FD03600029145^FS'),
      ('UPCE', '04252614', '^B9N,65,N,N,Y^FH_^FD4210000526^FS'),
      ('ITF', '123456', '^B2N,65,N,N,N^FH_^FD123456^FS'),
      ('CODA', 'a123b', '^BKN,N,65,N,N,A,B^FH_^FD123^FS'),
    ];
    for (final (type, data, expected) in contracts) {
      final text = _print(
        _label([
          KoiPositionedBarcodeElement(
            x: 30,
            y: 35,
            height: 65,
            type: type,
            data: data,
            readable: 0,
          ),
        ]),
      );
      expect(text, contains('^FO30,35^BY2,2.0$expected'), reason: type);
    }
  });

  test('matches all Zebra UPC-E manufacturer and product ranges', () {
    const barcode = KoiPositionedBarcodeElement(
      x: 50,
      y: 40,
      type: 'UPCE',
      data: '4210000526',
    );
    for (final (body, short, caption) in const [
      ('4200000999', '429990', '04299907'),
      ('4210000526', '425261', '04252614'),
      ('4220000526', '425262', '04252623'),
      ('4230000056', '423563', '04235634'),
      ('4234000006', '423464', '04234647'),
      ('4234500006', '423456', '04234562'),
      ('4234500007', '423457', '04234579'),
      ('4234500008', '423458', '04234586'),
      ('4234500009', '423459', '04234593'),
    ]) {
      final expanded = barcode.copyWith(data: body);
      final result = _print(_label([expanded]));
      expect(result, contains('^B9N,60,N,N,Y^FH_^FD$body^FS'));
      expect(result, contains('^FD$caption^FS'));
      expect(KoiZplRenderer.linearBarcodeLayout(expanded).displayData, short);
      expect(_print(_label([barcode.copyWith(data: short)])), result);
    }
    for (final invalid in [
      '4200001000',
      '4230000100',
      '4234000010',
      '4234500004',
      '4234500010',
    ]) {
      final result = _zpl.render(_label([barcode.copyWith(data: invalid)]));
      expect(result.chunks, isEmpty);
      expect(
        result.diagnostics.single.message,
        contains('cannot be shortened'),
      );
    }
  });

  test('exposes the wire symbology and physical linear barcode geometry', () {
    const element = KoiPositionedBarcodeElement(
      x: 24,
      y: 25,
      data: 'ABC',
      type: 'Code39',
      wide: 5,
    );
    final layout = KoiZplRenderer.linearBarcodeLayout(element);
    expect(layout.type, '39');
    expect(layout.widthDots, 143);
    expect(layout.quietZoneDots, 20);
    expect(layout.wideToNarrowRatio, 2.5);
    expect(layout.displayData, 'ABC');
    expect(layout.heightDots, 82);
    expect(layout.captionText, '*ABC*');
    expect(layout.captionHeightDots, 18);
    expect(layout.captionGapDots, 4);
    expect(layout.captionWidthDots, 58);
    expect(layout.captionOffsetDots, 42);
    expect(
      _print(_label([element])),
      contains('^FO24,25^BY2,2.5^B3'),
    );
    final codabar = KoiZplRenderer.linearBarcodeLayout(
      element.copyWith(type: 'CODA', data: 'a123b'),
    );
    expect(codabar.type, 'CODABAR');
    expect(codabar.displayData, 'A123B');
    expect(
      () => KoiZplRenderer.linearBarcodeLayout(element.copyWith(narrow: 0)),
      throwsFormatException,
    );
  });

  test('checks the retail quiet zones against the rotated label edges', () {
    const setup = KoiLabelSetupElement(widthMm: 40, heightMm: 40);
    const side = 320;
    KoiRenderResult render(KoiPositionedBarcodeElement field) =>
        _zpl.render(KoiLabelDocument(elements: [setup, field]));
    for (final (type, data, width, leading) in [
      ('EAN13', '590123412345', 190, 22),
      ('UPCE', '425261', 102, 18),
    ]) {
      const trailing = 14;
      final farEdge = side - width - trailing;
      final nearEdge = width + trailing;
      for (final (rotation, x, y, dx, dy, fieldX, fieldY) in [
        (0, farEdge, 100, 1, 0, farEdge, 100),
        (90, 100, farEdge, 0, 1, 40, farEdge),
        (180, nearEdge, 100, -1, 0, trailing, 40),
        (270, 100, nearEdge, 0, -1, 100, trailing),
      ]) {
        final field = KoiPositionedBarcodeElement(
          x: x,
          y: y,
          type: type,
          data: data,
          readable: 0,
          rotation: rotation,
        );
        final valid = render(field)..throwIfInvalid();
        expect(
          valid.chunks.map(String.fromCharCodes).join(),
          contains('^FO$fieldX,$fieldY^BY2,2.0'),
        );
        final clipped = render(field.copyWith(x: x + dx, y: y + dy));
        expect(clipped.chunks, isEmpty);
        expect(clipped.diagnostics.single.message, contains('quiet zone'));
      }
      final normal = KoiPositionedBarcodeElement(
        x: leading,
        y: 100,
        type: type,
        data: data,
        readable: 0,
      );
      expect(render(normal).isValid, isTrue);
      expect(render(normal.copyWith(x: leading - 1)).chunks, isEmpty);
      expect(KoiZplRenderer.linearBarcodeLayout(normal).quietZoneDots, leading);
    }
  });

  test('keeps bar height while fitting and rotating the readable caption', () {
    const barcode = KoiPositionedBarcodeElement(x: 40, y: 318, data: 'AB');
    final result = _print(_label([barcode]));
    expect(result, contains('^FO40,318^BY2,2.0^BCN,60,N,N,N,N'));
    expect(result, contains('^FO86,382^ADN,18,10^FH_^FDAB^FS'));
    final clipped = _zpl.render(
      KoiLabelDocument(
        elements: [_setup.copyWith(referenceY: 1), barcode],
      ),
    );
    expect(clipped.chunks, isEmpty);
    expect(clipped.diagnostics.single.message, contains('interpretation text'));
    expect(
      _zpl.render(_label([barcode.copyWith(y: 319, readable: 0)])).isValid,
      isTrue,
    );

    final rotated = barcode.copyWith(x: 82, y: 40, rotation: 90);
    final rotatedResult = _print(_label([rotated]));
    expect(rotatedResult, contains('^FO22,40^BY2,2.0^BCR,60,N,N,N,N'));
    expect(rotatedResult, contains('^FO0,86^ADR,18,10^FH_^FDAB^FS'));
    expect(_zpl.render(_label([rotated.copyWith(x: 81)])).chunks, isEmpty);

    final narrow = barcode.copyWith(narrow: 1);
    expect(
      _print(_label([narrow])),
      contains('^FO63,380^AAN,9,5^FH_^FDAB^FS'),
    );

    final upce = barcode.copyWith(x: 34, y: 40, type: 'UPCE', data: '425261');
    expect(
      KoiZplRenderer.linearBarcodeLayout(upce).captionText,
      '04252614',
    );
    expect(_print(_label([upce])), contains('^FD04252614^FS'));
  });

  test(
    'uses native QR for ASCII and decodes actual rotated UTF-8 raster bytes',
    () {
      const asciiField = KoiPositionedQrCodeElement(
        x: 40,
        y: 35,
        data: 'TMS-001',
      );
      expect(KoiZplRenderer.usesQrBitmap(asciiField), isFalse);
      expect(
        _print(_label([asciiField])),
        contains('^BQN,2,6^FH_^FDLA,TMS-001^FS'),
      );
      final nativeNumeric = asciiField.copyWith(
        data: '123456789012345678901234567890',
      );
      final numericBitmap = KoiZplRenderer.qrBitmap(nativeNumeric);
      expect(img.decodePng(numericBitmap.imageBytes)!.width, (21 + 8) * 6);

      final utf8Field = asciiField.copyWith(
        x: 320,
        y: 65,
        rotation: 90,
        data: '中文',
      );
      final graphic = KoiZplRenderer.qrBitmap(utf8Field);
      expect(KoiZplRenderer.usesQrBitmap(utf8Field), isTrue);
      expect(graphic.y, 65 - 24);
      final text = _print(_label([utf8Field]));
      final match = RegExp(r'\^GFA,(\d+),(\d+),(\d+),([0-9A-F]+)\^FS')
          .firstMatch(text)!;
      final rowBytes = int.parse(match[3]!);
      final size = int.parse(match[1]!);
      final body = match[4]!;
      expect(match[1], match[2]);
      expect(body.length, 2 * size);
      final pixels = Int32List(size * 8);
      for (var offset = 0; offset < size; offset++) {
        final byte = int.parse(
          body.substring(offset * 2, offset * 2 + 2),
          radix: 16,
        );
        for (var bit = 0; bit < 8; bit++) {
          pixels[offset * 8 + bit] = (byte & (128 >> bit)) == 0
              ? 0xffffffff
              : 0xff000000;
        }
      }
      final result = zxing.QRCodeReader().decode(
        zxing.BinaryBitmap(
          zxing.HybridBinarizer(
            zxing.RGBLuminanceSource(rowBytes * 8, size ~/ rowBytes, pixels),
          ),
        ),
      );
      final segments =
          result.resultMetadata[zxing.ResultMetadataType.byteSegments]!
              as List<List<int>>;
      expect(
        utf8.decode(
          segments.expand((row) => row).map((byte) => byte & 255).toList(),
        ),
        '中文',
      );
    },
  );

  test(
    'raster uses black bits and white pad pixels, including transparency',
    () {
      final image = img.Image(width: 9, height: 2, numChannels: 4)
        ..setPixelRgba(0, 0, 0, 0, 0, 255)
        ..setPixelRgba(8, 0, 0, 0, 0, 255)
        ..setPixelRgba(6, 1, 60, 60, 60, 255);
      final bytes = Uint8List.fromList(img.encodePng(image));
      final output = _print(
        _label([KoiLabelImageElement(x: 5, y: 9, imageBytes: bytes)]),
      );
      expect(output, contains('^FO5,9^GFA,4,4,2,80800200^FS\n'));
    },
  );

  test('band-splits ASCII graphics to keep each record below 100000 bytes', () {
    final image = img.Image(width: 640, height: 1250);
    final bytes = Uint8List.fromList(img.encodePng(image));
    final label = KoiLabelDocument(
      elements: [
        const KoiLabelSetupElement(widthMm: 80, heightMm: 160),
        KoiLabelImageElement(x: 0, y: 0, imageBytes: bytes),
      ],
    );
    final output = _print(label);
    expect(output, contains('^FO0,0^GFA,99920,99920,80,'));
    expect(output, contains('^FO0,1249^GFA,80,80,80,'));
  });

  test('writes bounded native PDF417 and rejects device-specific options', () {
    const e = KoiLabelPdf417Element(
      x: 10,
      y: 15,
      data: 'DATA',
      rows: 6,
      width: 240,
    );
    expect(
      _print(_label([e])),
      contains('^FO10,15^BY2^B7N,3,1,3,6,N^FH_^FDDATA^FS'),
    );
    expect(
      _print(_label([e.copyWith(width: 480, height: 80, rows: 10)])),
      contains('^FO10,15^BY2^B7N,3,1,3,10,N^FH_^FDDATA^FS'),
    );
    for (final invalid in [
      e.copyWith(option: 'E4'),
      // The default 200-dot request cannot fit the minimum two-dot modules.
      e.copyWith(width: 200),
      // The dimensions can fit, but Zebra would omit this 990-codeword symbol.
      e.copyWith(width: 520, height: 540, rows: 90, columns: 11),
    ]) {
      final result = _zpl.render(
        KoiLabelDocument(
          elements: [_setup.copyWith(heightMm: 80), invalid],
        ),
      );
      expect(result.chunks, isEmpty);
      expect(result.diagnostics.single.code, 'invalidBarcode');
    }
  });

  test('PDF417 preview encodes complete and partial groups of six bytes', () {
    const field = KoiLabelPdf417Element(
      x: 100,
      y: 100,
      data: 'ABCDEF',
      rows: 5,
      width: 240,
    );
    for (final (data, latch, tail) in [
      ('ABCDEF', 0x18e34, 0x18f92),
      ('ABCDEFG', 0x10422, 0x1f4e4),
    ]) {
      final barcode = field.copyWith(data: data);
      final pattern = KoiZplRenderer.pdf417Pattern(barcode);
      expect(
        KoiZplRenderer.pdf417Layout(barcode),
        (widthDots: 240, heightDots: 30),
      );
      // The six ASCII bytes have base-900 digits 109, 326, 368, 127, 330.
      // Start and left-indicator patterns occupy the first 34 modules.
      final patterns = [
        for (final row in pattern.rows.take(3))
          [
            for (var column = 0; column < 3; column++)
              row
                  .skip(34 + column * 17)
                  .take(17)
                  .fold(
                    0,
                    (bits, module) => (bits << 1) | module,
                  ),
          ],
      ];
      expect(patterns, [
        [0x15020, latch, 0x14210],
        [0x193c6, 0x191d0, 0x1f446],
        [0x1897c, tail, 0x18f92],
      ]);
    }
  });

  test('PDF417 emits explicit geometry and preserves it in the matrix', () {
    const field = KoiLabelPdf417Element(
      x: 100,
      y: 100,
      data: 'DATA',
      width: 240,
    );
    for (final rows in [0, 6, 10]) {
      final symbol = field.copyWith(rows: rows);
      final pattern = KoiZplRenderer.pdf417Pattern(symbol);
      final rowCount = rows == 0 ? 4 : rows;
      expect(pattern.plan.columns, 3);
      expect(pattern.plan.rows, rowCount);
      expect(pattern.plan.errorLevel, 1);
      expect(pattern.plan.rowHeightModules, 3);
      expect(pattern.plan.moduleDots, 2);
      expect(pattern.plan.quietZoneDots, 4);
      expect(pattern.plan.widthDots, 240);
      expect(pattern.plan.heightDots, rowCount * 6);
      expect(pattern.rows, hasLength(rowCount));
      for (final row in pattern.rows) {
        expect(row, hasLength(120));
        expect(row.take(17).fold(0, (value, bit) => value * 2 + bit), 0x1fea8);
        expect(row.skip(102).fold(0, (value, bit) => value * 2 + bit), 0x3fa29);
      }
      expect(_print(_label([symbol])), contains('^BY2^B7N,3,1,3,$rowCount,N'));
      expect(
        _print(_label([symbol.copyWith(rotation: 90)])),
        contains('^FO${100 - pattern.plan.heightDots},100^BY2^B7R'),
      );
    }
  });

  test(
    'variable linear barcode layout shares the exact narrow and wide runs',
    () {
      const fields = [
        KoiPositionedBarcodeElement(x: 50, y: 50, type: '39', data: 'AB12'),
        KoiPositionedBarcodeElement(x: 50, y: 50, type: 'ITF', data: '123456'),
        KoiPositionedBarcodeElement(x: 50, y: 50, type: 'CODA', data: 'C123D'),
      ];
      for (final (index, field) in fields.indexed) {
        final symbol = field.copyWith(narrow: 2, wide: 5, readable: 0);
        final (:layout, :runs) = KoiZplRenderer.linearBarcodePattern(symbol);
        expect(runs.toSet(), {2, 5});
        expect(runs.length, [59, 37, 39][index]);
        expect(runs.fold(0, (sum, run) => sum + run), layout.widthDots);
        expect(layout.widthDots, [172, 113, 114][index]);
        expect(_print(_label([symbol])), contains('^BY2,2.5'));
      }
    },
  );

  test('includes the physical label home in field and quiet-zone checks', () {
    final image = img.Image(width: 9, height: 2);
    final bytes = Uint8List.fromList(img.encodePng(image));
    final fields = <KoiLabelElement>[
      const KoiPositionedBarcodeElement(
        x: 506,
        y: 40,
        data: 'AB',
        readable: 0,
      ),
      const KoiPositionedQrCodeElement(x: 490, y: 40, data: 'AB'),
      const KoiPositionedQrCodeElement(x: 490, y: 40, data: '中文'),
      const KoiLabelPdf417Element(
        x: 396,
        y: 15,
        data: 'DATA',
        rows: 6,
        width: 240,
      ),
      KoiLabelImageElement(x: 631, y: 50, imageBytes: bytes),
    ];
    for (final field in fields) {
      expect(_zpl.render(_label([field])).isValid, isTrue, reason: '$field');
      final invalid = _zpl.render(
        KoiLabelDocument(
          elements: [_setup.copyWith(referenceX: 1), field],
        ),
      );
      expect(invalid.chunks, isEmpty, reason: '$field');
      expect(invalid.diagnostics.single.message, contains('fit the label'));
    }

    const rotated = KoiPositionedBarcodeElement(
      x: 100,
      y: 266,
      data: 'AB',
      rotation: 90,
      readable: 0,
    );
    expect(_zpl.render(_label([rotated])).isValid, isTrue);
    expect(
      _zpl
          .render(
            KoiLabelDocument(
              elements: [_setup.copyWith(referenceY: 1), rotated],
            ),
          )
          .chunks,
      isEmpty,
    );
    final leadingMargin = KoiLabelDocument(
      elements: [
        _setup.copyWith(referenceX: 20),
        const KoiPositionedBarcodeElement(
          x: 0,
          y: 40,
          data: 'AB',
          readable: 0,
        ),
      ],
    );
    expect(_print(leadingMargin), contains('^FO0,40^BY2,2.0^BC'));
  });

  test(
    'accepts complete raw formats verbatim and rejects mixed or partial input',
    () {
      const raw = ' ^XA\r\n^FO12,7^FDA^FS^XZ\n^XA^FDanother^FS^XZ\n';
      final label = _label([const KoiRawCommandElement(raw)]);
      expect(koiHasRawLabelPrint(label, KoiCommandProtocol.zpl), isTrue);
      expect(_print(label), raw);
      for (final bad in [
        '^XA^FD123^FS',
        '^XZ^XA',
        '^XA^XA^XZ',
        'TSPL',
        '^XA^FD中^FS^XZ',
        '^XA^XZtrailing',
      ]) {
        expect(koiIsCompleteRawZpl(bad), isFalse, reason: bad);
        final result = _zpl.render(_label([KoiRawCommandElement(bad)]));
        expect(result.chunks, isEmpty, reason: bad);
        expect(result.diagnostics.single.path, 'elements[1]');
      }
      final mixed = _label([
        const KoiRawCommandElement(raw),
        const KoiLabelPrintElement(),
      ]);
      expect(_zpl.render(mixed).chunks, isEmpty);
      expect(
        () => koiPlanLabelPages(mixed, KoiCommandProtocol.zpl),
        throwsFormatException,
      );
    },
  );

  test(
    'reports unsupported host, geometry and device fields before encoding',
    () {
      const source = KoiPositionedTextElement(
        x: 10,
        y: 20,
        text: '仓库',
        bold: true,
      );
      expect(_zpl.validate(_label([source]), hostText: true), isEmpty);
      expect(_zpl.render(_label([source])).diagnostics.map((d) => d.property), [
        'bold',
        'text',
      ]);
      for (final entry in <(KoiLabelElement, String)>[
        (source.copyWith(x: -1), 'invalidPosition'),
        (source.copyWith(text: 'X\nY'), 'invalidText'),
        (source.copyWith(font: 'HP.FNT'), 'unsupported'),
        (source.copyWith(fontSize: 0, rotation: 2), 'invalidTextSize'),
        (
          const KoiLabelBoxElement(
            x: 1,
            y: 1,
            width: 2,
            height: 5,
            thickness: 3,
          ),
          'invalidSize',
        ),
        (
          const KoiLabelLineElement(x: 1, y: 1, width: 0, height: 5),
          'invalidSize',
        ),
        (const KoiLabelCircleElement(x: 1, y: 1, diameter: 2), 'invalidSize'),
        (
          const KoiLabelEllipseElement(x: 1, y: 1, width: 50, height: 1),
          'invalidSize',
        ),
        (
          const KoiLabelDiagonalElement(x: 1, y: 1, xEnd: -2, yEnd: 3),
          'invalidSize',
        ),
        (const KoiLabelPrintElement(copies: 99999999, sets: 2), 'copies'),
        (const KoiLabelCutElement(), 'unsupported'),
        (const KoiLabelFeedElement(dots: 2), 'unsupported'),
        (const KoiLabelBeepElement(interval: 1), 'unsupported'),
        (
          const KoiLabelForEachElement(listKey: 'rows', templates: []),
          'unexpandedTemplate',
        ),
        (
          const KoiPositionedBarcodeElement(
            x: 20,
            y: 20,
            data: '4006381333930',
            type: 'EAN13',
          ),
          'invalidBarcode',
        ),
        (
          const KoiPositionedQrCodeElement(
            x: 20,
            y: 20,
            data: '1',
            eccLevel: 'Z',
          ),
          'invalidQr',
        ),
      ]) {
        final result = _zpl.render(_label([entry.$1]));
        expect(result.diagnostics.map((d) => d.code), contains(entry.$2));
        expect(result.chunks, isEmpty);
      }
      for (final setup in [
        _setup.copyWith(dpi: 600),
        _setup.copyWith(widthMm: 9000),
        _setup.copyWith(speed: 8.0),
        _setup.copyWith(referenceX: -1),
        _setup.copyWith(codepage: '950'),
        _setup.copyWith(gapMm: 9),
      ]) {
        expect(
          _zpl
              .render(
                KoiLabelDocument(
                  elements: [setup, const KoiLabelPrintElement()],
                ),
              )
              .chunks,
          isEmpty,
        );
      }
      expect(_zpl.render(_label([])).chunks, isEmpty);
      expect(_zpl.render(const KoiLabelDocument(elements: [])).chunks, isEmpty);
      expect(
        _zpl.render(const KoiTicketDocument(elements: [])).chunks,
        isEmpty,
      );
    },
  );
}
