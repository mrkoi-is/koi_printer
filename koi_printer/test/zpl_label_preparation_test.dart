import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:material_ui/material_ui.dart';

const _setup = KoiLabelSetupElement(widthMm: 80, heightMm: 50);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'the bundled font paints distinct Chinese glyphs and bold ink',
    () async {
      const plain = KoiPositionedTextElement(x: 10, y: 20, text: '成都');
      final prepared = await koiPrepareZplLabel(
        KoiLabelDocument(
          elements: [
            _setup,
            plain,
            plain.copyWith(x: 90, text: '上海'),
            plain.copyWith(x: 180, bold: true),
            const KoiLabelPrintElement(),
          ],
        ),
      );
      expect(prepared.elements.first, same(_setup));
      expect(prepared.elements.last, isA<KoiLabelPrintElement>());
      final fields = prepared.elements
          .whereType<KoiLabelImageElement>()
          .toList();
      final pixels = await Future.wait(
        fields.map((e) => _decode(e.imageBytes)),
      );
      expect(fields.map((field) => field.x), [10, 90, 180]);
      expect(fields.map((field) => field.y), [20, 20, 20]);
      expect(pixels[0].width, 28);
      expect(pixels[0].height, 14);
      expect(pixels[0].inkDots, greaterThan(50));
      expect(pixels[0].rgba, isNot(orderedEquals(pixels[1].rgba)));
      expect(pixels[2].inkDots, greaterThan(pixels[0].inkDots));
    },
  );

  test('wraps a bounded paragraph and keeps the rotation anchor', () async {
    final prepared = await koiPrepareZplLabel(
      const KoiLabelDocument(
        elements: [
          _setup,
          KoiLabelBlockTextElement(
            x: 20,
            y: 40,
            width: 56,
            height: 48,
            text: '四川\n成都\n武侯',
          ),
          KoiPositionedTextElement(x: 80, y: 90, text: '运单', rotation: 90),
        ],
      ),
    );
    final paragraph = prepared.elements[1] as KoiLabelImageElement;
    final rotated = prepared.elements[2] as KoiLabelImageElement;
    final blockPixels = await _decode(paragraph.imageBytes);
    final rotatedPixels = await _decode(rotated.imageBytes);
    expect((blockPixels.width, blockPixels.height), (56, 48));
    expect(blockPixels.inkFromRows(0, 24), greaterThan(80));
    expect(blockPixels.inkFromRows(24, 48), greaterThan(80));
    expect((rotated.x, rotated.y), (66, 90));
    expect((rotatedPixels.width, rotatedPixels.height), (14, 28));
  });

  test(
    'ZPL block spacing extends line advance and leaves a blank gap',
    () async {
      const document = KoiLabelDocument(
        elements: [
          _setup,
          KoiLabelBlockTextElement(
            x: 20,
            y: 20,
            width: 96,
            height: 60,
            text: 'AB\nCD\nEF',
            space: 12,
          ),
        ],
      );
      final native = const KoiZplRenderer().render(document);
      expect(native.isValid, isTrue);
      final wire = ascii.decode(native.chunks.single);
      expect(wire, contains('^FO20,20'));
      expect(wire, contains('^FO20,56'));
      expect(wire, isNot(contains('^FO20,92')));
      final prepared = await koiPrepareZplLabel(document);
      final bitmap = prepared.elements[1] as KoiLabelImageElement;
      final pixels = await _decode(bitmap.imageBytes);
      expect(pixels.height, 60);
      expect(pixels.inkFromRows(0, 24), greaterThan(0));
      expect(pixels.inkFromRows(24, 36), 0);
      expect(pixels.inkFromRows(36, 60), greaterThan(0));
    },
  );

  test('ZPL previews use the printed Code 128 width and retail aliases', () {
    const cases = [
      (
        field: KoiPositionedBarcodeElement(
          x: 60,
          y: 30,
          data: '123456789012345678',
          readable: 0,
        ),
        width: 466.0,
        name: 'CODE 128',
      ),
      (
        field: KoiPositionedBarcodeElement(
          x: 60,
          y: 30,
          type: 'JAN13',
          data: '490123456789',
          readable: 0,
        ),
        width: 190.0,
        name: 'EAN 13',
      ),
      (
        field: KoiPositionedBarcodeElement(
          x: 60,
          y: 30,
          type: 'CODA',
          data: 'C123D',
          readable: 0,
        ),
        width: 102.0,
        name: 'CODABAR',
      ),
    ];
    for (final entry in cases) {
      final view = KoiPreviewRenderer.renderPositionedElement(
        entry.field,
        Colors.black,
        1,
        protocol: KoiCommandProtocol.zpl,
      ) as Positioned;
      final box = (view.child as Transform).child! as SizedBox;
      final code = box.child! as BarcodeWidget;
      expect(box.width, entry.width, reason: entry.field.type);
      expect(code.barcode.name, entry.name);
      expect(() => code.barcode.verifyBytes(code.data), returnsNormally);
    }
  });

  test(
    'ZPL preview leaves the printed bar height and puts the caption below',
    () {
      const field = KoiPositionedBarcodeElement(
        x: 60,
        y: 30,
        data: '12345678',
      );
      final view = KoiPreviewRenderer.renderPositionedElement(
        field,
        Colors.black,
        1,
        protocol: KoiCommandProtocol.zpl,
      ) as Positioned;
      final box = (view.child as Transform).child! as SizedBox;
      final children = (box.child! as Stack).children;
      final bars = children[0] as SizedBox;
      final caption = children[1] as Positioned;
      expect(bars.height, 60);
      expect((bars.child! as BarcodeWidget).drawText, isFalse);
      expect(caption.top, greaterThan(bars.height!));
      expect(box.height, caption.top! + caption.height!);
      expect(((caption.child as FittedBox).child! as Text).data, '12345678');
    },
  );

  test(
    'ZPL preview resolves ^BY before sizing bars and positioning captions',
    () {
      const field = KoiPositionedBarcodeElement(
        x: 60,
        y: 30,
        data: '12345678',
        inheritZplHeight: true,
      );
      for (final height in [193, 120]) {
        final setup = _setup.copyWith(zplBarcodeHeight: height);
        final view = KoiPreviewRenderer.renderPositionedElement(
          field,
          Colors.black,
          2,
          document: KoiLabelDocument(elements: [setup, field]),
          protocol: KoiCommandProtocol.zpl,
        ) as Positioned;
        final box = (view.child as Transform).child! as SizedBox;
        final children = (box.child! as Stack).children;
        final bars = children.first as SizedBox;
        final caption = children.last as Positioned;
        expect(bars.height, 2 * height);
        expect(caption.top, greaterThan(2 * height));
        expect(box.height, caption.top! + caption.height!);
      }
      final missing = KoiPreviewRenderer.renderPositionedElement(
        field,
        Colors.black,
        1,
        protocol: KoiCommandProtocol.zpl,
      ) as Positioned;
      expect((missing.child as Text).data, contains('^BY'));
    },
  );

  test('ZPL QR preview uses the numeric plan and quiet zone', () {
    const field = KoiPositionedQrCodeElement(
      x: 80,
      y: 80,
      data: '123456789012345678901234567890',
    );
    final view = KoiPreviewRenderer.renderPositionedElement(
      field,
      Colors.black,
      1,
      protocol: KoiCommandProtocol.zpl,
    ) as Positioned;
    final image = view.child as Image;
    expect((view.left, view.top), (56, 56));
    expect((image.width, image.height), (174, 174));
  });

  test('ZPL PDF417 preview draws each row selected by the wire encoder', () {
    const field = KoiLabelPdf417Element(
      x: 50,
      y: 20,
      width: 480,
      height: 80,
      data: 'DATA',
    );
    for (final rows in [6, 10]) {
      final view = KoiPreviewRenderer.renderPositionedElement(
        field.copyWith(width: 240, rows: rows),
        Colors.black,
        1,
        protocol: KoiCommandProtocol.zpl,
      ) as Positioned;
      final box = (view.child as Transform).child! as SizedBox;
      final code = box.child! as BarcodeWidget;
      expect((box.width, box.height), (240, rows * 6));
      final bars = code.barcode
          .makeBytes(code.data, width: box.width!, height: box.height!)
          .whereType<BarcodeBar>()
          .toList();
      expect(bars.map((bar) => bar.top).toSet(), {
        for (var row = 0; row < rows; row++) row * 6,
      });
      expect(
        bars.every((bar) => bar.height == 6 && bar.width % 2 == 0),
        isTrue,
      );
      expect(bars.where((bar) => bar.right == 240), hasLength(rows));
    }
  });

  test(
    'ZPL Code39 preview paints the requested narrow and wide dot counts',
    () {
      const field = KoiPositionedBarcodeElement(
        x: 50,
        y: 50,
        data: 'AB12',
        type: '39',
        wide: 5,
        readable: 0,
      );
      final view = KoiPreviewRenderer.renderPositionedElement(
        field,
        Colors.black,
        1,
        protocol: KoiCommandProtocol.zpl,
      ) as Positioned;
      final box = (view.child as Transform).child! as SizedBox;
      final code = box.child! as BarcodeWidget;
      final bars = code.barcode
          .makeBytes(code.data, width: box.width!, height: box.height!)
          .whereType<BarcodeBar>()
          .toList();
      expect(bars.map((bar) => bar.width).toSet(), {2, 5});
      expect(bars.last.right, 172);
    },
  );

  test('reports a missing glyph with the original element position', () async {
    await expectLater(
      koiPrepareZplLabel(
        const KoiLabelDocument(
          elements: [
            _setup,
            KoiPositionedTextElement(x: 0, y: 0, text: '成都\u{10FFFF}'),
          ],
        ),
      ),
      throwsA(
        isA<KoiZplPreparationException>()
            .having((e) => e.diagnostic.path, 'path', 'elements[1]')
            .having((e) => e.diagnostic.code, 'code', 'missingGlyph')
            .having((e) => e.diagnostic.property, 'property', 'text'),
      ),
    );
  });

  test(
    'supports text fit and clips a rotated field at the page edge',
    () async {
      final prepared = await koiPrepareZplLabel(
        const KoiLabelDocument(
          elements: [
            _setup,
            KoiLabelBlockTextElement(
              x: 20,
              y: 40,
              width: 64,
              height: 19,
              text: '中文物流',
              align: 1,
              fit: 1,
            ),
            KoiPositionedTextElement(x: 10, y: 90, text: '运单', rotation: 90),
          ],
        ),
      );
      final fitted = prepared.elements[1] as KoiLabelImageElement;
      final rotated = prepared.elements[2] as KoiLabelImageElement;
      final dimensions = await _decode(fitted.imageBytes);
      expect(dimensions.height, lessThanOrEqualTo(19));
      expect(dimensions.inkDots, greaterThan(0));
      expect((rotated.x, rotated.y), (0, 90));
      expect((await _decode(rotated.imageBytes)).width, 10);
    },
  );

  testWidgets('ZPL preview keeps graphic ink transparent and reverses it', (
    tester,
  ) async {
    final png = await tester.runAsync(_singleDot);
    expect(png, isNotNull);
    final document = KoiLabelDocument(
      elements: [
        const KoiLabelSetupElement(widthMm: 16, heightMm: 12),
        const KoiLabelLineElement(x: 8, y: 12, width: 12, height: 2),
        KoiLabelImageElement(x: 10, y: 11, imageBytes: png!),
        KoiLabelImageElement(x: 30, y: 30, imageBytes: png),
        const KoiLabelReverseElement(x: 10, y: 9, width: 8, height: 8),
      ],
    );
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: key,
            child: KoiPreviewRenderer.build(
              document: document,
              paperWidthPx: 128,
              labelProtocol: KoiCommandProtocol.zpl,
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      final images = find.byType(Image);
      for (var i = 0; i < 2; i++) {
        final finder = images.at(i);
        final image = tester.widget<Image>(finder);
        await precacheImage(image.image, tester.element(finder));
      }
    });
    await tester.pumpAndSettle();
    final pixels = await tester.runAsync(() async {
      final repaint =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final raster = await repaint.toImage(pixelRatio: 128 / (16 * 3.78));
      try {
        final bytes = await raster.toByteData();
        return _Pixels(
          raster.width,
          raster.height,
          bytes!.buffer.asUint8List(),
        );
      } finally {
        raster.dispose();
      }
    });
    expect(pixels!.darkAt(8, 12), isTrue, reason: 'outside reverse');
    expect(pixels.darkAt(14, 15), isTrue, reason: 'background becomes ink');
    expect(pixels.darkAt(13, 12), isFalse, reason: 'overlapping line reversed');
    expect(
      pixels.darkAt(28, 30),
      isFalse,
      reason: 'untouched paper stays white',
    );
    expect(pixels.darkAt(30, 30), isTrue, reason: 'bitmap ink stays visible');
    expect(
      pixels.darkAt(33, 32),
      isFalse,
      reason: 'bitmap paper is transparent',
    );
  });

  testWidgets('the public ZPL preview prepares text and reports glyph errors', (
    tester,
  ) async {
    Widget host(String text) => MaterialApp(
      home: KoiPreviewRenderer.build(
        document: KoiLabelDocument(
          elements: [
            _setup,
            KoiPositionedTextElement(x: 10, y: 20, text: text),
          ],
        ),
        paperWidthPx: 320,
        labelProtocol: KoiCommandProtocol.zpl,
      ),
    );
    Future<KoiLabelDocument>? preparation() => tester
        .widget<FutureBuilder<KoiLabelDocument>>(
          find.byType(FutureBuilder<KoiLabelDocument>),
        )
        .future;

    await tester.runAsync(() async {
      await tester.pumpWidget(host('物流'));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await preparation();
    });
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);

    await tester.runAsync(() async {
      await tester.pumpWidget(host('\u{10FFFF}'));
      await expectLater(
        preparation(),
        throwsA(isA<KoiZplPreparationException>()),
      );
    });
    await tester.pump();
    expect(find.textContaining('missingGlyph at elements[1]'), findsOneWidget);
  });
}

Future<Uint8List> _singleDot() async {
  final recorder = ui.PictureRecorder();
  ui.Canvas(recorder).drawRect(
    const ui.Rect.fromLTWH(0, 0, 1, 1),
    ui.Paint()..color = Colors.black,
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(5, 5);
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return Uint8List.sublistView(bytes!);
  } finally {
    image.dispose();
    picture.dispose();
  }
}

Future<_Pixels> _decode(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  try {
    final frame = await codec.getNextFrame();
    try {
      final data = await frame.image.toByteData();
      return _Pixels(
        frame.image.width,
        frame.image.height,
        Uint8List.sublistView(data!),
      );
    } finally {
      frame.image.dispose();
    }
  } finally {
    codec.dispose();
  }
}

class _Pixels {
  const _Pixels(this.width, this.height, this.rgba);

  final int width;
  final int height;
  final Uint8List rgba;

  bool darkAt(int x, int y) {
    final offset = (y * width + x) * 4;
    return rgba[offset + 3] >= 128 && rgba[offset] < 128;
  }

  int get inkDots => inkFromRows(0, height);

  int inkFromRows(int start, int end) {
    var count = 0;
    for (var y = start; y < end; y++) {
      for (var x = 0; x < width; x++) {
        if (darkAt(x, y)) count++;
      }
    }
    return count;
  }
}
