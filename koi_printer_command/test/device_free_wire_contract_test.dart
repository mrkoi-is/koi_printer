import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

void main() {
  const setup = KoiLabelSetupElement(widthMm: 80, heightMm: 50);

  test(
    'label planning accepts native print boundaries and rejects mixed ones',
    () {
      for (final (protocol, command) in [
        (KoiCommandProtocol.tspl, 'PRINT 1,1\r\n'),
        (KoiCommandProtocol.cpcl, 'END\r\n'),
      ]) {
        final raw = KoiLabelDocument(
          elements: [setup, KoiRawCommandElement(command)],
        );
        expect(
          koiPlanLabelPages(raw, protocol, requirePrint: true).single,
          same(raw),
        );
        final mixed = raw.copyWith(
          elements: [...raw.elements, const KoiLabelPrintElement()],
        );
        expect(() => koiPlanLabelPages(mixed, protocol), throwsFormatException);
      }
      const fragment = KoiLabelDocument(elements: [setup]);
      expect(
        fragment.copyWith(name: 'fragment').elements,
        same(fragment.elements),
      );
      expect(
        () => koiPlanLabelPages(
          fragment,
          KoiCommandProtocol.tspl,
          requirePrint: true,
        ),
        throwsFormatException,
      );
      expect(
        () => koiPlanLabelPages(
          const KoiLabelDocument(elements: [setup, setup]),
          KoiCommandProtocol.cpcl,
        ),
        throwsFormatException,
      );
    },
  );

  test('CPCL postfeed after a print boundary stays inside that session', () {
    const print = KoiLabelPrintElement();
    const feed = KoiLabelFeedElement(dots: 18);
    const doc = KoiLabelDocument(elements: [setup, print, feed]);
    final page = koiPlanLabelPages(doc, KoiCommandProtocol.cpcl).single;
    expect(page.elements, [setup, feed, print]);
    final result = const KoiCpclRenderer().render(doc)..throwIfInvalid();
    final wire = ascii.decode(result.chunks.expand((part) => part).toList());
    expect(wire, endsWith('POSTFEED 18\r\nFORM\r\nPRINT\r\n'));
  });

  test(
    'transfer result status and printing uncertainty remain independent',
    () {
      const transferred = KoiPrintSuccess(bytesSent: 3);
      expect(transferred.status, 'transferred');
      expect(transferred.mayHavePrinted, isTrue);
      expect(transferred.deviceConfirmed, isFalse);
      const failed = KoiPrintFailure(error: 'disconnected');
      expect(failed.status, 'failed');
      expect(failed.mayHavePrinted, isFalse);
      const cancelled = KoiPrintFailure(
        error: 'cancelled',
        cancelled: true,
        mayHavePrinted: true,
      );
      expect(cancelled.status, 'cancelled');
      expect(cancelled.mayHavePrinted, isTrue);
    },
  );

  test('layout supports other head densities and zero-width dividers', () {
    expect(KoiLayoutPlanner.tsplDotsPerMillimeter(400), closeTo(15.748, 0.001));
    expect(KoiLayoutPlanner.divider(const KoiDividerElement(), 0), isEmpty);
  });

  test('compiler rejects empty or invalid encoder output before transfer', () {
    const document = KoiTicketDocument(elements: [KoiTextElement(text: 'A')]);
    for (final (chunks, code) in [
      (<List<int>>[[]], 'emptyOutput'),
      (
        <List<int>>[
          [65, 256],
        ],
        'invalidByte',
      ),
    ]) {
      final result = koiCompile(
        document,
        KoiCommandProtocol.escPos,
        () => chunks,
      );
      expect(result.chunks, isEmpty);
      expect(result.diagnostics.single.code, code);
      expect(result.diagnostics.single.path, 'document');
    }
  });

  test(
    'structured renderers reject unexpanded templates before writing bytes',
    () {
      const label = KoiLabelDocument(
        elements: [
          setup,
          KoiLabelForEachElement(listKey: 'rows', templates: []),
        ],
      );
      const ticket = KoiTicketDocument(
        elements: [
          KoiTicketForEachElement(listKey: 'rows', templates: []),
        ],
      );
      for (final (renderer, document, path) in const [
        (KoiEscPosRenderer(), ticket, 'elements[0]'),
        (KoiTsplRenderer(), label, 'elements[1]'),
        (KoiCpclRenderer(), label, 'elements[1]'),
        (KoiZplRenderer(), label, 'elements[1]'),
      ]) {
        final result = renderer.render(document);
        expect(result.chunks, isEmpty);
        expect(
          result.diagnostics.map((entry) => (entry.code, entry.path)),
          contains(('unexpandedTemplate', path)),
        );
      }
    },
  );

  test('CPCL rejects unsupported shapes, barcodes and code pages', () {
    const renderer = KoiCpclRenderer();
    for (final (media, element, code, path, property) in [
      (
        setup,
        const KoiLabelCircleElement(x: 5, y: 5, diameter: 10),
        'unsupported',
        'elements[1]',
        null,
      ),
      (
        setup,
        const KoiLabelEllipseElement(x: 5, y: 5, width: 12, height: 10),
        'unsupported',
        'elements[1]',
        null,
      ),
      (
        setup,
        const KoiPositionedBarcodeElement(type: 'OTHER', data: 'A', x: 5, y: 5),
        'unsupported',
        'elements[1]',
        'type',
      ),
      (
        setup.copyWith(codepage: '8859-1'),
        const KoiPositionedTextElement(text: 'A', x: 5, y: 5),
        'invalidCodePage',
        'document',
        'codepage',
      ),
    ]) {
      final result = renderer.render(
        KoiLabelDocument(elements: [media, element]),
      );
      expect(result.chunks, isEmpty);
      expect(
        result.diagnostics.map(
          (entry) => (entry.code, entry.path, entry.property),
        ),
        contains((code, path, property)),
      );
    }
  });

  test('compiler locates invalid dimensions, copies and symbol options', () {
    const block = KoiLabelBlockTextElement(
      x: 20,
      y: 50,
      width: 80,
      height: 60,
      text: 'A',
    );
    const pdf = KoiLabelPdf417Element(x: 20, y: 20, data: 'A');
    for (final (protocol, fields, code, index, property) in [
      (
        KoiCommandProtocol.tspl,
        [setup.copyWith(dpi: 0)],
        'invalidSize',
        0,
        null,
      ),
      (
        KoiCommandProtocol.tspl,
        [setup, const KoiLabelPrintElement(copies: 0)],
        'copies',
        1,
        null,
      ),
      (
        KoiCommandProtocol.cpcl,
        [setup, block.copyWith(width: 0)],
        'invalidSize',
        1,
        null,
      ),
      (
        KoiCommandProtocol.cpcl,
        [setup, block.copyWith(space: -24)],
        'invalidParameter',
        1,
        'space',
      ),
      (
        KoiCommandProtocol.zpl,
        [setup, pdf.copyWith(option: '?')],
        'invalidParameter',
        1,
        'option',
      ),
      (
        KoiCommandProtocol.tspl,
        [setup, pdf.copyWith(option: 'E')],
        'invalidParameter',
        1,
        'option',
      ),
      (
        KoiCommandProtocol.tspl,
        [setup, pdf.copyWith(option: 'Q1')],
        'invalidParameter',
        1,
        'option',
      ),
    ]) {
      final result = koiCompile(
        KoiLabelDocument(elements: fields),
        protocol,
        () => throw StateError('invalid documents must not be encoded'),
      );
      expect(result.chunks, isEmpty);
      expect(
        result.diagnostics.map((e) => (e.code, e.path, e.property)),
        contains((code, 'elements[$index]', property)),
      );
    }
  });

  test('validates image origins, allowed modes, and transparent paper', () {
    final image = img.Image(width: 8, height: 1)
      ..clear(img.ColorRgb8(255, 255, 255))
      ..setPixelRgb(0, 0, 0, 0, 0);
    final bytes = img.encodePng(image);
    final transparent = koiPreviewImageData(bytes, transparentPaper: true);
    final decoded = img.decodePng(transparent.bytes)!;
    expect((transparent.widthDots, transparent.heightDots), (8, 1));
    expect(decoded.getPixel(0, 0).a, 255);
    expect(decoded.getPixel(1, 0).a, 0);

    for (final (x, y) in [(-1, 0), (0, -1), (65536, 0), (0, 65536)]) {
      final result = const KoiCpclRenderer().render(
        KoiLabelDocument(
          elements: [
            setup,
            KoiLabelImageElement(x: x, y: y, imageBytes: bytes),
          ],
        ),
      );
      expect(result.chunks, isEmpty);
      expect(
        result.diagnostics.map((e) => (e.code, e.property)),
        contains(('invalidPosition', 'x/y')),
      );
    }
    const capabilities = KoiEscPosCapabilities(
      imageModes: {KoiImageRenderMode.graphics},
    );
    expect(capabilities.qrImageMode, KoiImageRenderMode.graphics);
    final unsupported = koiCompile(
      KoiTicketDocument(elements: [KoiTicketImageElement(imageBytes: bytes)]),
      KoiCommandProtocol.escPos,
      () => throw StateError('unsupported image must not be encoded'),
      escPosCapabilities: capabilities,
    );
    expect(unsupported.chunks, isEmpty);
    expect(
      unsupported.diagnostics.map((e) => (e.code, e.property)),
      contains(('unsupported', 'renderMode')),
    );
    final truncated = Uint8List.sublistView(bytes, 0, 16);
    final damaged = const KoiEscPosRenderer().render(
      KoiTicketDocument(
        elements: [KoiTicketImageElement(imageBytes: truncated)],
      ),
    );
    expect(damaged.chunks, isEmpty);
    expect(damaged.diagnostics.single.code, 'invalidImage');
  });

  test('ESC/POS validates Code 128 controls and expanded UPC-E forms', () {
    // Epson GS k m=73 uses {{ for one literal brace. A lone { is truncated.
    for (final value in ['{XABC', 'AB{CD', '{B{']) {
      final rejected = const KoiEscPosRenderer().render(
        KoiTicketDocument(
          elements: [
            KoiBarcodeElement(data: value),
          ],
        ),
      );
      expect(rejected.chunks, isEmpty);
      expect(
        rejected.diagnostics.map((e) => e.code),
        contains('barcodeLength'),
      );
    }
    for (final (data, valid) in [
      ('01234000005', true),
      ('01234000015', false),
    ]) {
      final result = const KoiEscPosRenderer().render(
        KoiTicketDocument(
          elements: [KoiBarcodeElement(type: KoiBarcodeType.upcE, data: data)],
        ),
      );
      expect(result.isValid, valid, reason: data);
      if (valid) {
        expect(
          result.expand((chunk) => chunk),
          containsAllInOrder(ascii.encode(data)),
        );
      } else {
        expect(result.chunks, isEmpty);
      }
    }
  });

  test('ESC/POS emits GBK QR bytes and above-bar text without zero spacer', () {
    const ticket = KoiTicketDocument(
      elements: [
        KoiQrCodeElement(data: '界', encoding: KoiQrEncoding.gbk),
        KoiSpacerElement(lines: 0),
        KoiBarcodeElement(
          data: 'AB',
          textPosition: KoiBarcodeTextPosition.above,
        ),
      ],
    );
    final result = const KoiEscPosRenderer().render(ticket)..throwIfInvalid();
    final wire = latin1.decode(result.expand((chunk) => chunk).toList());
    expect(wire, contains('\x1d(k\x05\x00\x31\x50\x30\xbd\xe7'));
    expect(wire, contains('\x1dH\x01'));
    expect(wire, isNot(contains('\x1bd\x00')));
  });

  test('ESC/POS does not truncate the restored GS W width', () {
    const ticket = KoiTicketDocument(elements: [KoiBarcodeElement(data: 'AB')]);
    const renderer = KoiEscPosRenderer();
    final accepted = renderer.render(ticket, dotsPerLine: 65535)
      ..throwIfInvalid();
    final wire = latin1.decode(accepted.expand((chunk) => chunk).toList());
    expect(wire, endsWith('\x1dL\x00\x00\x1dW\xff\xff'));
    final overflow = renderer.render(ticket, dotsPerLine: 65536);
    expect(overflow.chunks, isEmpty);
    expect(overflow.diagnostics.single.code, 'encoding');
    expect(
      overflow.diagnostics.single.message,
      contains('Integer exceeds protocol field capacity'),
    );
  });

  test('ticket sent to a label renderer reports an incompatible document', () {
    const ticket = KoiTicketDocument(elements: [KoiTextElement(text: 'A')]);
    for (final renderer in [
      const KoiTsplRenderer(maxWidthDots: 400),
      const KoiCpclRenderer(),
      const KoiZplRenderer(),
    ]) {
      final result = renderer.render(
        ticket,
        context: const KoiRenderContext(dotsPerLine: 320),
      );
      expect(result.chunks, isEmpty);
      expect(
        result.diagnostics.map((e) => e.code),
        contains('protocolMismatch'),
      );
    }
  });

  test('ESC-01 validates supplied GS1 check digits before emitting bytes', () {
    for (final (type, short, full, wrong, command) in [
      (
        KoiBarcodeType.jan13,
        '400638133393',
        '4006381333931',
        '4006381333932',
        67,
      ),
      (KoiBarcodeType.jan8, '9638507', '96385074', '96385075', 68),
      (KoiBarcodeType.upcA, '03600029145', '036000291452', '036000291453', 65),
      (KoiBarcodeType.upcE, '0425261', '04252614', '04252615', 66),
      (KoiBarcodeType.upcE, '01200000345', '012000003455', '012000003454', 66),
    ]) {
      KoiRenderResult render(String data) => const KoiEscPosRenderer().render(
        KoiTicketDocument(
          elements: [KoiBarcodeElement(type: type, data: data)],
        ),
      );
      for (final valid in [short, full]) {
        final result = render(valid)..throwIfInvalid();
        final marker = String.fromCharCodes([29, 107, command, valid.length]);
        expect(
          latin1.decode(result.chunks.expand((part) => part).toList()),
          contains('$marker$valid'),
        );
      }
      final rejected = render(wrong);
      expect(rejected.chunks, isEmpty, reason: wrong);
      expect(rejected.diagnostics.single.code, 'barcodeChecksum');
      expect(rejected.diagnostics.single.path, 'elements[0]');
      expect(rejected.diagnostics.single.property, 'data');
    }
  });

  test('TSPL-01 honors Model 1 capacity by wire mode and ECC', () {
    for (final (ecc, unit, limit) in [
      ('L', 'A', 707),
      ('L', 'a', 486),
      ('L', '9', 1167),
      ('M', 'A', 531),
      ('M', 'a', 365),
      ('Q', 'A', 447),
      ('Q', 'a', 307),
      ('H', 'A', 302),
      ('H', 'a', 207),
    ]) {
      KoiRenderResult render(int count) => _label(
        KoiPositionedQrCodeElement(
          x: 10,
          y: 10,
          cellSize: 2,
          data: unit * count,
          eccLevel: ecc,
        ),
      );
      final accepted = render(limit)..throwIfInvalid();
      expect(
        accepted.chunks.map(ascii.decode),
        contains('QRCODE 10,10,$ecc,2,A,0,"${unit * limit}"\r\n'),
      );
      final rejected = render(limit + 1);
      expect(rejected.chunks, isEmpty, reason: '$ecc / $unit');
      expect(rejected.diagnostics.single.code, 'qrCapacity');
      expect(rejected.diagnostics.single.property, 'data');
    }
    for (final (count, valid) in [(243, true), (244, false)]) {
      final result = _label(
        KoiPositionedQrCodeElement(
          x: 10,
          y: 10,
          cellSize: 2,
          data: 'é' * count,
        ),
        setup: const KoiLabelSetupElement(
          widthMm: 80,
          heightMm: 50,
          codepage: 'UTF-8',
        ),
      );
      expect(result.isValid, valid);
    }
  });

  test('TSPL QR reserves quiet zone inside media and device width', () {
    // 80 mm / 50 mm at 203 DPI rounds to 639 / 400 dots. The independent
    // version 1 reference is 21 modules, with four quiet modules per side.
    for (final (x, y, rotation, width, dx, valid) in [
      (635, 10, 0, 639, 0, false),
      (589, 350, 0, 639, 0, true),
      (590, 350, 0, 639, 0, false),
      (589, 351, 0, 639, 0, false),
      (580, 20, 0, 600, 0, false),
      (539, 20, 0, 600, 11, true),
      (540, 20, 0, 600, 11, false),
      (50, 8, 90, 639, 0, true),
      (49, 8, 90, 639, 0, false),
      (50, 50, 180, 639, 0, true),
      (8, 50, 270, 639, 0, true),
      (8, 49, 270, 639, 0, false),
    ]) {
      final result = _label(
        KoiPositionedQrCodeElement(
          x: x,
          y: y,
          rotation: rotation,
          cellSize: 2,
          data: 'AUDIT',
        ),
        width: width,
        setup: KoiLabelSetupElement(
          widthMm: 80,
          heightMm: 50,
          referenceX: dx,
        ),
      );
      expect(result.isValid, valid, reason: '$x,$y $rotation $width $dx');
      if (!valid) {
        expect(result.chunks, isEmpty);
        expect(result.diagnostics.single.code, 'qrBounds');
        expect(result.diagnostics.single.path, 'elements[1]');
      }
    }
  });

  test('TSPL-02 rotates split BLOCK lines clockwise', () {
    for (final (rotation, x, space, second) in [
      (90, 80, 0, 56),
      (270, 80, 0, 104),
      (90, 39, 7, 8),
      (270, 560, 7, 591),
    ]) {
      final result = _label(
        KoiLabelBlockTextElement(
          x: x,
          y: 80,
          width: 80,
          height: 70,
          text: 'D1\nD2',
          space: space,
          rotation: rotation,
        ),
      )..throwIfInvalid();
      final rows = result.chunks
          .map(ascii.decode)
          .where((line) => line.startsWith('BLOCK '))
          .toList();
      expect(rows, hasLength(2));
      expect(rows.first, startsWith('BLOCK $x,80,'));
      expect(rows.last, startsWith('BLOCK $second,80,'));
    }
    final inverted = _label(
      const KoiLabelBlockTextElement(
        x: 80,
        y: 80,
        width: 80,
        height: 70,
        text: 'D1\nD2',
        rotation: 180,
      ),
    )..throwIfInvalid();
    expect(
      inverted.chunks.map(ascii.decode),
      contains(startsWith('BLOCK 80,56,')),
    );
  });
}

KoiRenderResult _label(
  KoiLabelElement element, {
  int? width,
  KoiLabelSetupElement setup = const KoiLabelSetupElement(
    widthMm: 80,
    heightMm: 50,
  ),
}) => const KoiTsplRenderer().render(
  KoiLabelDocument(
    elements: [setup, element, const KoiLabelPrintElement()],
  ),
  dotsPerLine: width,
);
