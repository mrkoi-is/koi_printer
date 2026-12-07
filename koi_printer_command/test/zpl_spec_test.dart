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
    const header = '^XA\n^MNW^PW640^LL400,Y\n^LH0,0\n^PON\n^CI13^FWN^LRN^PMN\n';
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
      contains('^MNN^PW888^LL540,Y\n^LH4,3\n^POI\n'),
    );
    final tooNarrow = _zpl.render(
      doc,
      context: const KoiRenderContext(dotsPerLine: 887),
    );
    expect(tooNarrow.diagnostics.single.property, 'widthMm');
    expect(tooNarrow.chunks, isEmpty);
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
    const e = KoiLabelPdf417Element(x: 10, y: 15, data: 'DATA', rows: 6);
    expect(
      _print(_label([e])),
      contains('^FO10,15^BY1^B7N,3,1,3,6,N^FH_^FDDATA^FS'),
    );
    expect(_zpl.render(_label([e.copyWith(option: 'E4')])).chunks, isEmpty);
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
