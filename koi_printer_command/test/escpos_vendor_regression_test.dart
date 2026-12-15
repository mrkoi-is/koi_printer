import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';
import 'package:zxing2/qrcode.dart' as qr;

const _renderer = KoiEscPosRenderer();
const _qrPrefix = [0x1d, 0x28, 0x6b, 3, 0, 0x31];

void main() {
  test('equal gray and alpha-composited luminance stay white at threshold', () {
    final ramp = img.Image(width: 256, height: 2, numChannels: 4);
    for (var i = 0; i < 256; i++) {
      ramp
        ..setPixelRgba(i, 0, i, i, i, 255)
        ..setPixelRgba(i, 1, 0, 0, 0, 255 - i);
    }
    final png = img.encodePng(ramp);
    for (var t = 0; t <= 255; t++) {
      final normalized = koiNormalizeImage(png, threshold: t);
      for (final pixel in normalized) {
        if (pixel.r != (pixel.x < t ? 0 : 255)) {
          fail('threshold $t, pixel ${pixel.x},${pixel.y}');
        }
      }
    }
  });

  test('Epson 10.13 raster ceilings split exact rows with no lost pixels', () {
    for (final (model, limit) in [
      (KoiEpsonApg1013.j2000, 4607),
      (KoiEpsonApg1013.j2100, 4607),
      (KoiEpsonApg1013.t90, 4095),
      (KoiEpsonApg1013.l90, 4095),
      (KoiEpsonApg1013.t88IV, 2303),
      (KoiEpsonApg1013.t20, 2303),
      (KoiEpsonApg1013.t88V, 2303),
      (KoiEpsonApg1013.t70, 2303),
    ]) {
      final image = img.Image(width: 8, height: limit + 1);
      img.fill(image, color: img.ColorRgb8(255, 255, 255));
      image
        ..setPixelRgb(0, limit - 1, 0, 0, 0)
        ..setPixelRgb(7, limit, 0, 0, 0);
      final result =
          KoiEscPosRenderer(capabilities: KoiEscPosCapabilities(apg1013: model))
              .render(
                KoiTicketDocument(
                  elements: [
                    KoiTicketImageElement(imageBytes: img.encodePng(image)),
                  ],
                ),
              );
      final bytes = result.chunks.single;
      final first = _indexOf(bytes, [
        29,
        118,
        48,
        0,
        1,
        0,
        limit % 256,
        limit ~/ 256,
      ]);
      expect(first, greaterThan(0));
      expect(bytes.skip(first + 8).take(limit - 1), everyElement(0));
      expect(bytes.skip(first + 8 + limit - 1).take(10), [
        128,
        29,
        118,
        48,
        0,
        1,
        0,
        1,
        0,
        1,
      ]);
    }
  });
  test('APG exclusions also apply to QR image fallback', () {
    for (final model in [
      KoiEpsonApg1013.p60,
      KoiEpsonApg1013.u220,
      KoiEpsonApg1013.u230,
    ]) {
      final caps = KoiEscPosCapabilities(apg1013: model);
      expect(caps.qrImageMode, isNull);
      final result = KoiEscPosRenderer(capabilities: caps).render(
        const KoiTicketDocument(
          elements: [
            KoiQrCodeElement(data: 'A', strategy: KoiQrRenderStrategy.img),
          ],
        ),
      );
      expect(result.chunks, isEmpty);
      expect(result.diagnostics.first.code, 'unsupported');
      expect(
        KoiEscPosCapabilities(
          apg1013: model,
          imageModes: const {
            KoiImageRenderMode.raster,
            KoiImageRenderMode.graphics,
          },
        ).qrImageMode,
        KoiImageRenderMode.graphics,
      );
    }
  });
  test('FS q checks every image width, even with complete pixel data', () {
    final forms = KoiNativeCommandCatalog.forProtocol(
      KoiCommandProtocol.escPos,
    );
    final single = forms.singleWhere((item) => item.id == 'FS q <image>');
    final batch = forms.singleWhere((item) => item.id == 'FS q');
    final good = 'aa' * (1023 * 8);
    final bad = 'aa' * (1024 * 8);
    expect(single.encode(['1023', '1', good]), batch.encode(['ff030100$good']));
    expect(() => single.encode(['1024', '1', bad]), throwsFormatException);
    expect(
      () => batch.encode(['ff030100${good}00040100$bad']),
      throwsFormatException,
    );
  });

  test('Function 113 column graphics use the three documented colors', () {
    final forms = KoiNativeCommandCatalog.forProtocol(
      KoiCommandProtocol.escPos,
    );
    for (final prefix in ['GS ( L', 'GS 8 L']) {
      final command = forms.singleWhere(
        (item) => item.id == '$prefix <fn=113>',
      );
      for (final c in [48, 49, 50, 51, 52, 255]) {
        final args = ['1', '1', '$c', '1', '1', '80'];
        if (c >= 49 && c <= 51) {
          expect(command.encode(args).skip(prefix == 'GS ( L' ? 5 : 7), [
            48,
            113,
            48,
            1,
            1,
            c,
            1,
            0,
            1,
            0,
            128,
          ]);
        } else {
          expect(() => command.encode(args), throwsFormatException);
        }
      }
    }
  });

  test('GS ( Q enforces line axes and strict rectangle bounds', () {
    final forms = KoiNativeCommandCatalog.forProtocol(
      KoiCommandProtocol.escPos,
    );
    final line = forms.singleWhere((item) => item.id == 'GS ( Q <fn=48>');
    final box = forms.singleWhere((item) => item.id == 'GS ( Q <fn=49>');
    for (final coords in ['10 20 270 125', '10 20 10 20']) {
      expect(
        () => line.encode([...coords.split(' '), '1', '1']),
        throwsFormatException,
      );
    }
    for (final coords in [
      '10 20 9 21',
      '10 20 11 19',
      '10 20 10 21',
      '10 20 11 20',
    ]) {
      expect(
        () => box.encode([...coords.split(' '), '1', '1']),
        throwsFormatException,
      );
    }
    for (final coords in [
      '10 20 10 5',
      '10 5 10 20',
      '20 5 10 5',
      '10 5 20 5',
    ]) {
      final args = coords.split(' ');
      expect(line.encode([...args, '1', '3']), [
        29,
        40,
        81,
        12,
        0,
        48,
        for (final coord in args) ...[int.parse(coord), 0],
        1,
        3,
        48,
      ]);
    }
  });

  test('ESC/POS Code 39 accepts explicitly authored start and stop guards', () {
    const barcode = KoiBarcodeElement(data: 'ABC', type: KoiBarcodeType.code39);
    final baseline = KoiLayoutPlanner.barcodePatternDots(barcode);
    for (final data in ['ABC', '*ABC', 'ABC*', '*ABC*']) {
      final element = barcode.copyWith(data: data);
      expect(KoiLayoutPlanner.barcodePatternDots(element), baseline);
      final result = _renderer.render(
        KoiTicketDocument(elements: [element]),
        dotsPerLine: 198,
      )..throwIfInvalid();
      expect(
        _indexOf(result.expand((bytes) => bytes).toList(), [
          0x1d,
          0x6b,
          69,
          data.length,
          ...ascii.encode(data),
        ]),
        isNonNegative,
        reason: data,
      );
    }
    for (final invalid in ['*', '**', 'AB*C', '**ABC']) {
      final result = _renderer.render(
        KoiTicketDocument(elements: [barcode.copyWith(data: invalid)]),
      );
      expect(result.chunks, isEmpty);
      expect(result.diagnostics.single.code, 'barcodeCharacters');
    }
  });

  test('ESC/POS can explicitly select Model 2 for each standard native QR', () {
    const renderer = KoiEscPosRenderer(
      capabilities: KoiEscPosCapabilities(selectQrModel2: true),
    );
    for (final strategy in [
      KoiQrRenderStrategy.normal,
      KoiQrRenderStrategy.legend,
    ]) {
      final doc = KoiTicketDocument(
        elements: [
          KoiQrCodeElement(data: 'AUDIT', strategy: strategy),
        ],
      );
      List<int> bytes(KoiEscPosRenderer engine) => (engine.render(
        doc,
      )..throwIfInvalid()).chunks.expand((chunk) => chunk).toList();
      const model = [0x1d, 0x28, 0x6b, 4, 0, 49, 65, 50, 0];
      final original = bytes(_renderer);
      final moduleFrame = _indexOf(original, [..._qrPrefix, 0x43]);
      expect(moduleFrame, greaterThanOrEqualTo(0));
      expect(bytes(renderer), [
        ...original.take(moduleFrame),
        ...model,
        ...original.skip(moduleFrame),
      ]);
    }
  });

  test('ESC-02 legacy QR restores the model code page after reset', () {
    const renderer = KoiEscPosRenderer(
      capabilities: KoiEscPosCapabilities(
        codePageSlots: {KoiCodePage.wpc1252: 9},
      ),
    );
    final result = renderer.render(
      KoiTicketDocument(
        codePage: KoiCodePage.wpc1252,
        elements: [
          const KoiTextElement(text: 'BEFORE €'),
          const KoiLeftMarginElement(dots: 60),
          KoiQrCodeElement(
            data: 'A' * 42,
            strategy: KoiQrRenderStrategy.legend,
          ),
          const KoiTextElement(text: 'AFTER €'),
        ],
      ),
    )..throwIfInvalid();
    final wire = result.chunks.expand((chunk) => chunk).toList();
    final reset = _indexOf(wire, [0x1d, 0x40]);
    final after = _indexOf(wire, [...'AFTER '.codeUnits, 0x80]);
    expect(reset, greaterThan(0));
    expect(after, greaterThan(reset));
    expect(
      _indexOf(wire.sublist(reset, after), [0x1b, 0x74, 9]),
      greaterThan(0),
    );
    expect(
      _indexOf(wire.sublist(reset, after), [0x1d, 0x4c, 60, 0]),
      greaterThan(0),
    );
    expect(
      result.chunks
          .where((c) => c.isNotEmpty && c.every((b) => b == 0x41))
          .map((c) => c.length),
      [20, 20, 2],
    );
  });

  test(
    'ESC-03 rows and dividers use the remaining width and left alignment',
    () {
      const doc = KoiTicketDocument(
        paperSize: KoiPaperSize(widthMm: 58, widthDots: 320),
        elements: [
          KoiTextElement(text: 'RIGHT', align: KoiTextAlign.right),
          KoiLeftMarginElement(dots: 60),
          KoiTextRowElement(
            columns: [
              KoiTextColumn(text: 'ITEM'),
              KoiTextColumn(text: 'AMOUNT', align: KoiTextAlign.right),
            ],
          ),
          KoiDividerElement(),
          KoiLeftMarginElement(),
          KoiDividerElement(),
        ],
      );
      final result = _renderer.render(doc)..throwIfInvalid();
      final lines = latin1.decode(result.chunks.single).split('\n');
      expect(lines[1], contains('\x1ba\x00'));
      final row = lines[1].substring(lines[1].indexOf('ITEM'));
      expect(
        row.replaceAll(RegExp(r'\x1bE.'), ''),
        'ITEM${' ' * 11}AMOUNT',
      );
      expect(lines[2], contains('\x1ba\x00'));
      expect(lines[2], endsWith('-' * 21));
      expect(lines[3], endsWith('-' * 26));
    },
  );

  test('ESC-03 double-width divider glyphs fit beside the left margin', () {
    const doc = KoiTicketDocument(
      paperSize: KoiPaperSize(widthMm: 58, widthDots: 320),
      elements: [
        KoiLeftMarginElement(dots: 60),
        KoiDividerElement(char: '一'),
      ],
    );
    final result = _renderer.render(doc)..throwIfInvalid();
    // 260 dots allow ten 24-dot glyphs. GBK CJK mode surrounds the run.
    final glyphs = List<int>.generate(20, (i) => i.isEven ? 0xd2 : 0xbb);
    expect(
      _indexOf(result.chunks.single, [0x1c, 0x26, ...glyphs, 0x1c, 0x2e, 0x0a]),
      greaterThan(0),
    );
  });

  test('ESC-04 yen uses the same encoding in normal text and columns', () {
    for (final (page, encoded) in [
      (KoiCodePage.wpc1252, [0xa5]),
      (KoiCodePage.gbk, [0xa3, 0xa4]),
    ]) {
      final result = _renderer.render(
        KoiTicketDocument(
          codePage: page,
          elements: const [
            KoiTextElement(text: 'Total ¥'),
            KoiTextRowElement(columns: [KoiTextColumn(text: 'Total ¥')]),
          ],
        ),
      )..throwIfInvalid();
      final lines = latin1.decode(result.chunks.single).split('\n');
      for (final line in lines.take(2)) {
        expect(line, contains(latin1.decode(encoded)));
      }
    }
  });
  test('EAN-13 and UPC-E reserve the separate required quiet zones', () {
    const renderer = KoiEscPosRenderer();
    for (final (type, data, width, leading) in [
      (KoiBarcodeType.jan13, '590123412345', 190, 22),
      (KoiBarcodeType.upcE, '425261', 102, 18),
    ]) {
      const margin = 17;
      const trailing = 14;
      final symbol = KoiBarcodeElement(data: data, type: type);
      expect(KoiLayoutPlanner.barcodeQuietZoneDots(symbol), leading);
      final ticket = KoiTicketDocument(
        elements: [
          const KoiLeftMarginElement(dots: margin),
          symbol,
        ],
      );
      final exact = renderer.render(
        ticket,
        dotsPerLine: margin + leading + width + trailing,
      )..throwIfInvalid();
      final commands = KoiEscPosDisassembler.parse(
        exact.chunks.expand((chunk) => chunk).toList(),
      );
      expect(
        commands.map((command) => command.rawBytes),
        containsAllInOrder([
          [0x1d, 0x4c, margin + leading, 0],
          [0x1d, 0x57, width, 0],
          [0x1d, 0x4c, margin, 0],
          [0x1d, 0x57, leading + width + trailing, 0],
        ]),
      );
      final clipped = renderer.render(
        ticket,
        dotsPerLine: margin + leading + width + trailing - 1,
      );
      expect(clipped.chunks, isEmpty);
      expect(clipped.diagnostics.single.code, 'barcodeWidth');
    }
  });

  test('raster print area accounts for both left margin and row padding', () {
    final image = img.Image(width: 257, height: 5);
    final doc = KoiTicketDocument(
      elements: [
        const KoiLeftMarginElement(dots: 60),
        KoiTicketImageElement(imageBytes: img.encodePng(image), width: 257),
      ],
    );
    final output = _renderer.render(doc, dotsPerLine: 320);
    expect(output.isValid, isTrue, reason: '${output.diagnostics}');
    expect(
      _indexOf(output.chunks.single, [0x1d, 0x76, 0x30, 0, 32, 0]),
      greaterThan(0),
    );
    final noRoom = _renderer.render(doc, dotsPerLine: 67);
    expect(noRoom.chunks, isEmpty);
    expect(noRoom.diagnostics.single.code, 'imageSize');
  });

  test(
    'splits raster rows at the model limit without moving padded pixels',
    () {
      final image = img.Image(width: 9, height: 4097);
      img.fill(image, color: img.ColorRgb8(255, 255, 255));
      image
        ..setPixelRgb(8, 0, 0, 0, 0)
        ..setPixelRgb(0, 4096, 0, 0, 0);
      final doc = KoiTicketDocument(
        elements: [
          KoiTicketImageElement(imageBytes: img.encodePng(image)),
        ],
      );
      final result = const KoiEscPosRenderer(
        capabilities: KoiEscPosCapabilities(maxRasterRows: 4096),
      ).render(doc);
      final bytes = result.chunks.single;
      final firstBand = _indexOf(bytes, [0x1d, 0x76, 0x30, 0, 2, 0, 0, 16]);
      expect(firstBand, greaterThan(0));
      expect(bytes.skip(firstBand + 8).take(2), [0, 128]);
      expect(bytes.skip(firstBand + 8 + 8192), [
        0x1d,
        0x76,
        0x30,
        0,
        2,
        0,
        1,
        0,
        128,
        0,
      ]);
    },
  );

  test('Code39 uses the same documented widths in validation and output', () {
    const renderer = KoiEscPosRenderer(
      capabilities: KoiEscPosCapabilities(
        barcodeWidths: {2: (narrow: 2, wide: 5)},
      ),
    );
    const doc = KoiTicketDocument(
      elements: [
        KoiBarcodeElement(data: 'ABCDEFG1234567', type: KoiBarcodeType.code39),
      ],
    );
    for (final width in [455, 501]) {
      final result = renderer.render(doc, dotsPerLine: width);
      expect(result.chunks, isEmpty);
      expect(result.diagnostics.single.code, 'barcodeWidth');
    }
    final bytes = renderer.render(doc, dotsPerLine: 502).chunks.single;
    expect(
      _indexOf(bytes, [0x1d, 0x4c, 20, 0, 0x1d, 0x57, 206, 1]),
      greaterThan(0),
    );
    expect(_indexOf(bytes, [0x1d, 0x77, 2, 0x1d, 0x6b, 69]), greaterThan(0));
  });

  test(
    'native-disabled QR decodes to the original bytes with its quiet zone',
    () {
      const renderer = KoiEscPosRenderer(supportsNativeQr: false);
      const payload = [0x41, 0xff, 0x5a];
      const element = KoiQrCodeElement(
        data: 'other',
        rawData: payload,
        size: KoiQrSize.size1,
      );
      const doc = KoiTicketDocument(elements: [element]);
      final result = renderer.render(doc, dotsPerLine: 32);
      expect(result.isValid, isTrue, reason: '${result.diagnostics}');
      final bytes = result.chunks.single;
      expect(_indexOf(bytes, _qrPrefix), -1);
      final rasterAt = _indexOf(bytes, [0x1d, 0x76, 0x30, 0, 4, 0, 29, 0]);
      final data = Uint8List.fromList(bytes.sublist(rasterAt + 8));
      final pixels = Int32List(32 * 29);
      for (var y = 0; y < 29; y++) {
        for (var x = 0; x < 32; x++) {
          final ink = data[y * 4 + x ~/ 8] & (128 >> (x % 8)) != 0;
          pixels[y * 32 + x] = ink ? 0xff000000 : 0xffffffff;
          if (x < 4 || x >= 25 || y < 4 || y >= 25) {
            expect(ink, isFalse);
          }
        }
      }
      final resultBitmap = qr.BinaryBitmap(
        qr.HybridBinarizer(
          qr.RGBLuminanceSource(32, 29, pixels),
        ),
      );
      final decoded = qr.QRCodeReader().decode(resultBitmap);
      final segments =
          decoded.resultMetadata[qr.ResultMetadataType.byteSegments]! as List;
      final octets = segments
          .cast<List<int>>()
          .expand((segment) => segment)
          .map((byte) => byte & 0xff);
      expect(octets, orderedEquals(payload));
      final requestedNative = renderer.render(
        doc,
        qrStrategy: KoiQrRenderStrategy.normal,
      );
      expect(requestedNative.chunks, isEmpty);
      final noBitmap = const KoiEscPosRenderer(
        supportsNativeQr: false,
        capabilities: KoiEscPosCapabilities(imageModes: {}),
      ).render(doc);
      expect(noBitmap.chunks, isEmpty);
      expect(noBitmap.diagnostics.single.property, 'strategy');
    },
  );

  test('native and chunked QR issue print without a size response request', () {
    for (final strategy in [
      KoiQrRenderStrategy.normal,
      KoiQrRenderStrategy.legend,
    ]) {
      final output = _renderer.render(
        KoiTicketDocument(
          paperSize: KoiPaperSize.mm58,
          elements: [
            const KoiLeftMarginElement(dots: 12),
            KoiQrCodeElement(data: 'ABC', strategy: strategy),
          ],
        ),
      );
      expect(output.isValid, isTrue, reason: output.diagnostics.join('\n'));
      final bytes = output.chunks.expand((chunk) => chunk).toList();
      final printAt = _indexOf(bytes, [..._qrPrefix, 0x51, 0x30]);
      expect(printAt, greaterThanOrEqualTo(0));
      expect(_indexOf(bytes, [..._qrPrefix, 0x52, 0x30]), -1);
      // 24-dot inset per side with the caller's existing 12-dot margin.
      expect(
        _indexOf(bytes, [0x1d, 0x4c, 36, 0, 0x1d, 0x57, 68, 1]),
        inInclusiveRange(0, printAt - 1),
      );
      expect(
        _indexOf(bytes, [0x1d, 0x4c, 12, 0, 0x1d, 0x57, 116, 1]),
        greaterThan(printAt),
      );
      final verticalFeed = [0x1b, 0x4a, 24];
      expect(_indexOf(bytes, verticalFeed), inInclusiveRange(0, printAt - 1));
      expect(_indexOf(bytes.sublist(printAt), verticalFeed), greaterThan(0));
    }
  });

  test('QR requires four-module quiet zones and raster byte alignment', () {
    const native = KoiTicketDocument(
      elements: [KoiQrCodeElement(data: 'ABC', size: KoiQrSize.size8)],
    );
    // Version 1 (21 modules) plus four modules on each side at eight dots.
    expect(_renderer.render(native, dotsPerLine: 232).isValid, isTrue);
    final narrow = _renderer.render(native, dotsPerLine: 231);
    expect(narrow.chunks, isEmpty);
    expect(narrow.diagnostics.single.code, 'qrWidth');
    final margin = _renderer.render(
      const KoiTicketDocument(
        elements: [
          KoiLeftMarginElement(dots: 1),
          KoiQrCodeElement(data: 'ABC', size: KoiQrSize.size8),
        ],
      ),
      dotsPerLine: 232,
    );
    expect(margin.diagnostics.single.code, 'qrWidth');

    const raster = KoiTicketDocument(
      elements: [
        KoiQrCodeElement(
          data: 'ABC',
          size: KoiQrSize.size1,
          strategy: KoiQrRenderStrategy.img,
        ),
      ],
    );
    expect(_renderer.render(raster, dotsPerLine: 31).isValid, isFalse);
    final output = _renderer.render(raster, dotsPerLine: 32);
    expect(output.isValid, isTrue, reason: output.diagnostics.join('\n'));
    final bytes = output.chunks.single;
    final header = _indexOf(bytes, [0x1d, 0x76, 0x30, 0, 4, 0, 29, 0]);
    expect(header, greaterThanOrEqualTo(0));
    final image = bytes.sublist(header + 8);
    const quietRowsBytes = 4 * 4;
    expect(image.take(quietRowsBytes), everyElement(0));
    expect(image.skip(image.length - quietRowsBytes), everyElement(0));
    for (var row = 0; row < 29; row++) {
      expect(image[row * 4] & 0xf0, 0);
      expect(image[row * 4 + 3] & 0x7f, 0);
    }
  });

  test('Code 128 B width includes start, checksum, stop, and quiet zones', () {
    const doc = KoiTicketDocument(
      elements: [
        KoiBarcodeElement(data: '{Babcdefghijklmnopqrst'),
      ],
    );
    // 255 printed modules and two 10-module quiet zones, each two dots wide.
    final output = _renderer.render(doc, dotsPerLine: 549);
    expect(output.chunks, isEmpty);
    expect(output.diagnostics.single.code, 'barcodeWidth');
    expect(_renderer.render(doc, dotsPerLine: 550).isValid, isTrue);

    final fallback = _renderer.render(
      const KoiTicketDocument(
        paperSize: KoiPaperSize.mm58,
        elements: [
          KoiQrCodeElement(
            data: 'abcdefghijklmnopqrst',
            strategy: KoiQrRenderStrategy.barcode,
          ),
        ],
      ),
    );
    expect(fallback.chunks, isEmpty);
    expect(fallback.diagnostics.single.code, 'barcodeWidth');
  });

  test('Code 39 preserves the printable area for wider native bars', () {
    const document = KoiTicketDocument(
      paperSize: KoiPaperSize(widthMm: 80, widthDots: 512, dpi: 180),
      elements: [
        KoiLeftMarginElement(dots: 8),
        KoiBarcodeElement(
          data: 'ABC123456',
          type: KoiBarcodeType.code39,
          width: 3,
          textPosition: KoiBarcodeTextPosition.none,
        ),
      ],
    );
    const barcode = [0x1d, 0x6b, 69, 9, 65, 66, 67, 49, 50, 51, 52, 53, 54];
    // An Epson TM-T88VI uses 3-dot narrow and 8-dot wide elements for
    // GS w 3. This symbol uses 492 dots, so it fits the full 504-dot area.
    const area = [0x1d, 0x4c, 8, 0, 0x1d, 0x57, 0xf8, 1];
    final output = _renderer.render(document)..throwIfInvalid();
    final bytes = output.chunks.single;
    final printAt = _indexOf(bytes, barcode);
    expect(printAt, greaterThan(0));
    expect(_indexOf(bytes, area), inInclusiveRange(0, printAt - 1));
    expect(_indexOf(bytes.sublist(printAt), area), greaterThan(0));
    expect(_indexOf(bytes, [0x1d, 0x57, 0xbc, 1]), -1);

    // Wider media still allows the two 30-dot insets around the symbol.
    final wider = _renderer.render(document, dotsPerLine: 640)
      ..throwIfInvalid();
    final wideBytes = wider.chunks.single;
    final widePrintAt = _indexOf(wideBytes, barcode);
    expect(
      _indexOf(wideBytes, [0x1d, 0x4c, 38, 0, 0x1d, 0x57, 0x3c, 2]),
      inInclusiveRange(0, widePrintAt - 1),
    );
    expect(
      _indexOf(wideBytes, [0x1d, 0x4c, 8, 0, 0x1d, 0x57, 0x78, 2]),
      greaterThan(widePrintAt),
    );
  });

  test('UPC-E accepts expanded TP805 data and validates the leading NSC', () {
    KoiRenderResult upce(String data) => _renderer.render(
      KoiTicketDocument(
        elements: [KoiBarcodeElement(type: KoiBarcodeType.upcE, data: data)],
      ),
    );
    for (final data in [
      '123450',
      '0123450',
      '01234505',
      '01200000345',
      '012000003455',
    ]) {
      final output = upce(data);
      expect(output.isValid, isTrue, reason: '$data ${output.diagnostics}');
      expect(
        _indexOf(output.chunks.single, [
          0x1d,
          0x6b,
          66,
          data.length,
          ...data.codeUnits,
        ]),
        greaterThanOrEqualTo(0),
      );
    }
    for (final data in ['1234567', '11200000345', '01234500000']) {
      final output = upce(data);
      expect(output.chunks, isEmpty, reason: data);
      expect(output.diagnostics.single.code, 'barcodeCharacters');
    }
  });

  test('DLE EOT validates framing separately from parsing each status bit', () {
    final recoverable = KoiEscPosStatusQuery.parseErrorStatus(0x16);
    expect(KoiEscPosStatusQuery.isStatusResponse([0x16]), isTrue);
    expect(recoverable.recoverableError, isTrue);
    expect(recoverable.cutterError, isFalse);
    expect(recoverable.unrecoverableError, isFalse);
    expect(recoverable.autoRecoverableError, isFalse);
    for (final invalid in <List<int>>[
      [],
      [0xff],
      [0x12, 0x16],
      [-238],
      [0x112],
    ]) {
      expect(KoiEscPosStatusQuery.isStatusResponse(invalid), isFalse);
    }
  });
}

int _indexOf(List<int> bytes, List<int> wanted) {
  for (var offset = 0; offset <= bytes.length - wanted.length; offset++) {
    if (wanted.asMap().entries.every(
      (entry) => bytes[offset + entry.key] == entry.value,
    )) {
      return offset;
    }
  }
  return -1;
}
