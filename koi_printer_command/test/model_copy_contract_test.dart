import 'dart:typed_data';

import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

Object json(Object value) => switch (value) {
  KoiTicketElement() => koiTicketElementToJson(value),
  KoiLabelElement() => koiLabelElementToJson(value),
  KoiTextColumn() => koiTicketElementToJson(
    KoiTextRowElement(columns: [value]),
  ),
  _ => throw StateError('Unknown fixture'),
};

void main() {
  test('CMD-03/SDK-01 KoiTextElement complete copy and nullable clearing', () {
    final original = KoiTextElement(
      text: 'ABC',
      size: KoiTextSize.values.last,
      widthSize: KoiTextSize.values.last,
      heightSize: KoiTextSize.values.last,
      align: KoiTextAlign.values.last,
      bold: true,
      reverse: true,
      underline: true,
      underlineStyle: KoiUnderlineStyle.values.last,
      font: KoiFontType.values.last,
    );
    expect(json(original.copyWith()), json(original));
    expect(original.copyWith(widthSize: null).widthSize, isNull);
    expect(original.copyWith(heightSize: null).heightSize, isNull);
  });
  test('CMD-03/SDK-01 KoiTextColumn complete copy and nullable clearing', () {
    final original = KoiTextColumn(
      text: 'ABC',
      ratio: 3,
      align: KoiTextAlign.values.last,
      bold: true,
    );
    expect(json(original.copyWith()), json(original));
  });
  test(
    'CMD-03/SDK-01 KoiTextRowElement complete copy and nullable clearing',
    () {
      const original = KoiTextRowElement(columns: []);
      expect(json(original.copyWith()), json(original));
    },
  );
  test(
    'CMD-03/SDK-01 KoiQrCodeElement complete copy and nullable clearing',
    () {
      final original = KoiQrCodeElement(
        data: 'ABC',
        encoding: KoiQrEncoding.values.last,
        rawData: [],
        size: KoiQrSize.values.last,
        strategy: KoiQrRenderStrategy.values.last,
        correction: KoiQrCorrection.values.last,
        align: KoiTextAlign.values.last,
      );
      expect(json(original.copyWith()), json(original));
      expect(original.copyWith(rawData: null).rawData, isNull);
    },
  );
  test(
    'CMD-03/SDK-01 KoiBarcodeElement complete copy and nullable clearing',
    () {
      final original = KoiBarcodeElement(
        data: 'ABC',
        type: KoiBarcodeType.values.last,
        height: 3,
        width: 3,
        align: KoiTextAlign.values.last,
        textPosition: KoiBarcodeTextPosition.values.last,
        font: KoiFontType.values.last,
      );
      expect(json(original.copyWith()), json(original));
    },
  );
  test(
    'CMD-03/SDK-01 KoiTicketImageElement complete copy and nullable clearing',
    () {
      final original = KoiTicketImageElement(
        imageBytes: Uint8List.fromList([1, 2, 3]),
        width: 3,
        align: KoiTextAlign.values.last,
        renderMode: KoiImageRenderMode.values.last,
        ditherMode: KoiImageDitherMode.values.last,
        threshold: 3,
      );
      expect(json(original.copyWith()), json(original));
      expect(original.copyWith(width: null).width, isNull);
    },
  );
  test(
    'CMD-03/SDK-01 KoiDividerElement complete copy and nullable clearing',
    () {
      const original = KoiDividerElement(char: 'ABC');
      expect(json(original.copyWith()), json(original));
    },
  );
  test(
    'CMD-03/SDK-01 KoiSpacerElement complete copy and nullable clearing',
    () {
      const original = KoiSpacerElement(lines: 3);
      expect(json(original.copyWith()), json(original));
    },
  );
  test('CMD-03/SDK-01 KoiCutElement complete copy and nullable clearing', () {
    final original = KoiCutElement(mode: KoiCutMode.values.last, feedLines: 3);
    expect(json(original.copyWith()), json(original));
  });
  test('CMD-03/SDK-01 KoiBeepElement complete copy and nullable clearing', () {
    const original = KoiBeepElement(durationMs: 3);
    expect(json(original.copyWith()), json(original));
  });
  test(
    'CMD-03/SDK-01 KoiCashDrawerElement complete copy and nullable clearing',
    () {
      final original = KoiCashDrawerElement(pin: KoiCashDrawerPin.values.last);
      expect(json(original.copyWith()), json(original));
    },
  );
  test(
    'CMD-03/SDK-01 KoiLeftMarginElement complete copy and nullable clearing',
    () {
      const original = KoiLeftMarginElement(dots: 3);
      expect(json(original.copyWith()), json(original));
    },
  );
  test(
    'CMD-03/SDK-01 KoiRawBytesElement complete copy and nullable clearing',
    () {
      const original = KoiRawBytesElement([]);
      expect(json(original.copyWith()), json(original));
    },
  );
  test(
    'CMD-03/SDK-01 KoiTicketForEachElement complete copy and nullable clearing',
    () {
      const original = KoiTicketForEachElement(listKey: 'items', templates: []);
      expect(json(original.copyWith()), json(original));
    },
  );
  test(
    'CMD-03/SDK-01 KoiLabelSetupElement complete copy and nullable clearing',
    () {
      final original = KoiLabelSetupElement(
        widthMm: 3,
        heightMm: 3,
        gapMm: 3,
        dpi: 3,
        density: 3,
        speed: 2,
        referenceX: 3,
        referenceY: 3,
        codepage: 'GBK',
        direction: KoiLabelDirection.values.last,
        paperType: KoiLabelPaperType.values.last,
        blackMarkMm: 3,
      );
      expect(json(original.copyWith()), json(original));
      expect(original.copyWith(density: null).density, isNull);
      expect(original.copyWith(speed: null).speed, isNull);
      expect(original.copyWith(codepage: null).codepage, isNull);
    },
  );
  test('CMD-03/SDK-01 KoiPositionedTextElement complete copy and '
      'nullable clearing', () {
    const original = KoiPositionedTextElement(
      x: 3,
      y: 3,
      text: 'ABC',
      fontSize: 3,
      rotation: 3,
      xScale: 3,
      yScale: 3,
      bold: true,
    );
    expect(json(original.copyWith()), json(original));
  });
  test('CMD-03/SDK-01 KoiPositionedBarcodeElement complete copy and '
      'nullable clearing', () {
    const original = KoiPositionedBarcodeElement(
      x: 3,
      y: 3,
      data: 'ABC',
      height: 3,
      readable: 3,
      rotation: 3,
      narrow: 3,
      wide: 3,
    );
    expect(json(original.copyWith()), json(original));
  });
  test('CMD-03/SDK-01 KoiPositionedQrCodeElement complete copy and '
      'nullable clearing', () {
    const original = KoiPositionedQrCodeElement(
      x: 3,
      y: 3,
      data: 'ABC',
      cellSize: 3,
      eccLevel: 'H',
      rotation: 3,
    );
    expect(json(original.copyWith()), json(original));
  });
  test(
    'CMD-03/SDK-01 KoiLabelBoxElement complete copy and nullable clearing',
    () {
      const original = KoiLabelBoxElement(
        x: 3,
        y: 3,
        width: 3,
        height: 3,
        thickness: 3,
      );
      expect(json(original.copyWith()), json(original));
    },
  );
  test(
    'CMD-03/SDK-01 KoiLabelReverseElement complete copy and nullable clearing',
    () {
      const original = KoiLabelReverseElement(x: 3, y: 3, width: 3, height: 3);
      expect(json(original.copyWith()), json(original));
    },
  );
  test(
    'CMD-03/SDK-01 KoiLabelLineElement complete copy and nullable clearing',
    () {
      const original = KoiLabelLineElement(x: 3, y: 3, width: 3, height: 3);
      expect(json(original.copyWith()), json(original));
    },
  );
  test(
    'CMD-03/SDK-01 KoiLabelImageElement complete copy and nullable clearing',
    () {
      final original = KoiLabelImageElement(
        x: 3,
        y: 3,
        imageBytes: Uint8List.fromList([1, 2, 3]),
        width: 3,
        ditherMode: KoiImageDitherMode.values.last,
        threshold: 3,
      );
      expect(json(original.copyWith()), json(original));
      expect(original.copyWith(width: null).width, isNull);
    },
  );
  test(
    'CMD-03/SDK-01 KoiLabelPrintElement complete copy and nullable clearing',
    () {
      const original = KoiLabelPrintElement(copies: 3, sets: 3);
      expect(json(original.copyWith()), json(original));
    },
  );
  test(
    'CMD-03/SDK-01 KoiLabelForEachElement complete copy and nullable clearing',
    () {
      const original = KoiLabelForEachElement(listKey: 'items', templates: []);
      expect(json(original.copyWith()), json(original));
    },
  );
  test(
    'CMD-03/SDK-01 KoiRawCommandElement complete copy and nullable clearing',
    () {
      const original = KoiRawCommandElement('ABC');
      expect(json(original.copyWith()), json(original));
    },
  );
  test('CMD-03/SDK-01 KoiLabelBlockTextElement complete copy and '
      'nullable clearing', () {
    const original = KoiLabelBlockTextElement(
      x: 3,
      y: 3,
      width: 3,
      height: 3,
      text: 'ABC',
      rotation: 3,
      xScale: 3,
      yScale: 3,
      space: 3,
      align: 3,
      fit: 3,
    );
    expect(json(original.copyWith()), json(original));
  });
  test(
    'CMD-03/SDK-01 KoiLabelCircleElement complete copy and nullable clearing',
    () {
      const original = KoiLabelCircleElement(
        x: 3,
        y: 3,
        diameter: 3,
        thickness: 3,
      );
      expect(json(original.copyWith()), json(original));
    },
  );
  test(
    'CMD-03/SDK-01 KoiLabelEllipseElement complete copy and nullable clearing',
    () {
      const original = KoiLabelEllipseElement(
        x: 3,
        y: 3,
        width: 3,
        height: 3,
        thickness: 3,
      );
      expect(json(original.copyWith()), json(original));
    },
  );
  test(
    'CMD-03/SDK-01 KoiLabelDiagonalElement complete copy and nullable clearing',
    () {
      const original = KoiLabelDiagonalElement(
        x: 3,
        y: 3,
        xEnd: 3,
        yEnd: 3,
        thickness: 3,
      );
      expect(json(original.copyWith()), json(original));
    },
  );
  test(
    'CMD-03/SDK-01 KoiLabelBeepElement complete copy and nullable clearing',
    () {
      const original = KoiLabelBeepElement(level: 3, interval: 3);
      expect(json(original.copyWith()), json(original));
    },
  );
  test(
    'CMD-03/SDK-01 KoiLabelFeedElement complete copy and nullable clearing',
    () {
      const original = KoiLabelFeedElement(dots: 3);
      expect(json(original.copyWith()), json(original));
    },
  );
  test(
    'CMD-03/SDK-01 KoiLabelPdf417Element complete copy and nullable clearing',
    () {
      const original = KoiLabelPdf417Element(
        x: 3,
        y: 3,
        width: 3,
        height: 3,
        rotation: 3,
        errorLevel: 3,
        rows: 3,
        option: 'ABC',
        data: 'ABC',
      );
      expect(json(original.copyWith()), json(original));
    },
  );
}
