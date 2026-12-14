import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';
import 'package:material_ui/material_ui.dart';

const _setup = KoiLabelSetupElement(
  widthMm: 60,
  heightMm: 40,
);
const _field = KoiPositionedTextElement(x: 120, y: 100, text: 'AB');
const _block = KoiLabelBlockTextElement(
  x: 50,
  y: 50,
  width: 140,
  height: 60,
  text: 'X',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('files and fonts are local to one preview', (tester) async {
    const label = KoiLabelDocument(
      elements: [
        _setup,
        _field,
        _block,
        KoiRawCommandElement('PUTBMP 10,10,"SAMPLE.BMP"'),
        KoiRawCommandElement('PUTBMP 20,10,"SAMPLE.BMP",1'),
        KoiRawCommandElement('PUTBMP 30,10,"SAMPLE.BMP",8,80'),
        KoiRawCommandElement('PUTPCX 40,10,"SAMPLE.PCX"'),
        KoiRawCommandElement('PUTPNG 50,10, "test.png"'),
        KoiRawCommandElement('PUTPNG 60,10,"test.png"\r\nCLS'),
        KoiRawCommandElement('PUTBMP 70000,1,"SAMPLE.BMP"'),
        KoiLabelPrintElement(),
      ],
    );
    final saved = label.toJsonString();
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAMAAAACCAIAAAASFvFN'
      'AAAAC0lEQVR4nGNgwAQAABQAAX3+Hu4AAAAASUVORK5CYII=',
    );
    final assets = KoiTsplPreviewResources(
      fontFamilies: const {'TSS24.BF2': 'DemoFamily'},
      images: {
        'SAMPLE.BMP': bytes,
        'SAMPLE.PCX': bytes,
        'test.png': bytes,
      },
    );

    for (final resources in [
      const KoiTsplPreviewResources(),
      assets,
      const KoiTsplPreviewResources(),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: KoiPreviewRenderer.build(
              document: label,
              paperWidthPx: 360,
              tsplResources: resources,
            ),
          ),
        ),
      );
      final mapped = resources == assets;
      final font = mapped ? 'DemoFamily' : 'monospace';
      for (final value in ['AB', 'X']) {
        expect(tester.widget<Text>(find.text(value)).style!.fontFamily, font);
      }
      expect(
        find.textContaining(
          mapped ? '模拟 TSS24.BF2' : '设备字体 TSS24.BF2 未映射',
          findRichText: true,
        ),
        findsOneWidget,
      );
      for (final name in ['SAMPLE.BMP', 'SAMPLE.PCX', 'test.png']) {
        expect(
          find.textContaining(
            mapped ? '使用本地图像模拟 $name' : '未提供设备文件 $name',
            findRichText: true,
          ),
          findsOneWidget,
        );
      }
      expect(
        find.textContaining('未执行原始 TSPL 指令', findRichText: true),
        findsOneWidget,
      );
      expect(find.byType(Image), findsNWidgets(mapped ? 5 : 0));
      if (mapped) {
        final images = tester.widgetList<Image>(find.byType(Image));
        expect(images.first.width, closeTo(3 * 3.78 / 8, 0.001));
        expect(images.first.height, closeTo(2 * 3.78 / 8, 0.001));
      }
      expect(label.toJsonString(), saved);
    }
  });

  // Nominal TSPL2 character cells, TSC programming guide pp. 114, 118.
  testWidgets('all numbered font cells and alignment anchors', (tester) async {
    for (final (font, width, height) in [
      ('1', 8, 12),
      ('2', 12, 20),
      ('3', 16, 24),
      ('4', 24, 32),
      ('5', 32, 48),
      ('6', 14, 19),
      ('7', 21, 27),
      ('8', 14, 25),
    ]) {
      for (final align in [null, 0, 1, 2, 3]) {
        final offset = align == 3
            ? width * 2
            : align == 2
            ? width
            : 0;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Stack(
                children: [
                  KoiPreviewRenderer.renderPositionedElement(
                    _field.copyWith(font: font, tsplAlignment: align),
                    Colors.black,
                    1,
                  ),
                ],
              ),
            ),
          ),
        );
        final cells = find.byType(FittedBox);
        expect(tester.getSize(cells), Size(width * 2.0, height.toDouble()));
        expect(tester.getTopLeft(cells), Offset(120.0 - offset, 100));
      }
    }
  });

  test(
    'numbered BLOCK host substitutions use the documented line height',
    () async {
      for (final (font, height) in [
        ('1', 12),
        ('2', 20),
        ('3', 24),
        ('4', 32),
        ('5', 48),
        ('6', 19),
        ('7', 27),
        ('8', 25),
      ]) {
        final page = await koiPrepareLabel(
          KoiLabelDocument(
            elements: [
              _setup,
              _block.copyWith(font: font, align: 3),
            ],
          ),
          protocol: KoiCommandProtocol.tspl,
        );
        final image = page.elements.last as KoiPreparedLabelTextImageElement;
        expect(koiNormalizeImage(image.imageBytes).height, height);
      }
    },
  );

  test('host Chinese keeps the same TSPL alignment after rotation', () async {
    Future<KoiPreparedLabelTextImageElement> raster(
      int angle,
      int align,
    ) async {
      final label = KoiLabelDocument(
        elements: [
          _setup,
          _field.copyWith(rotation: angle, text: '店', tsplAlignment: align),
        ],
      );
      final page = await koiPrepareLabel(
        label,
        protocol: KoiCommandProtocol.tspl,
        rasterizeChinese: true,
      );
      return page.elements.last as KoiPreparedLabelTextImageElement;
    }

    for (final (angle, x, y) in [
      (0, -1, 0),
      (90, 0, -1),
      (180, 1, 0),
      (270, 0, 1),
    ]) {
      final base = await raster(angle, 0);
      final image = koiNormalizeImage(base.imageBytes);
      final width = x == 0 ? image.height : image.width;
      for (final align in [1, 2, 3]) {
        final actual = await raster(angle, align);
        final shift = align == 3
            ? width
            : align == 2
            ? width ~/ 2
            : 0;
        expect(actual.x, base.x + shift * x);
        expect(actual.y, base.y + shift * y);
        expect(actual.imageBytes, base.imageBytes);
      }
    }
    for (final protocol in [
      KoiCommandProtocol.tspl,
      KoiCommandProtocol.cpcl,
      KoiCommandProtocol.zpl,
    ]) {
      final result = await KoiPreviewRenderer.prepare(
        document: KoiLabelDocument(
          elements: [
            _setup,
            _field.copyWith(
              tsplAlignment: protocol == KoiCommandProtocol.tspl ? 4 : 2,
              text: '店',
            ),
            const KoiLabelPrintElement(),
          ],
        ),
        options: KoiPrintOptions(
          protocol: protocol,
          rasterizeLabelChinese: true,
        ),
      );
      expect(result.pages, isEmpty);
      expect(
        result.diagnostics.any((d) => d.property == 'tsplAlignment'),
        isTrue,
        reason: '$protocol ${result.diagnostics}',
      );
    }
  });
}
