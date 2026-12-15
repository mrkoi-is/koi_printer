import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

import '../fifth/paper_contract_test.dart' show capturePaper;

void main() {
  for (final renderer in const <KoiCommandRenderer>[
    KoiCpclRenderer(),
    KoiTsplRenderer(),
    KoiZplRenderer(),
  ]) {
    final protocol = renderer.protocol;
    final cpcl = protocol == KoiCommandProtocol.cpcl;
    for (final offset in [0, if (!cpcl) 7]) {
      for (final back in [false, if (!cpcl) true]) {
        for (final vertical in [false, true]) {
          for (final excess in [0, 1, 17]) {
            testWidgets(
              'paper $protocol offset=$offset reversed=$back vertical=$vertical overflow=$excess',
              (tester) async {
                final width = vertical ? 1 : 17;
                final height = vertical ? 17 : 3;
                final x = 320 - offset - width + (vertical ? 0 : excess);
                final y = 320 - offset - height + (vertical ? excess : 0);
                final doc = KoiLabelDocument(
                  elements: [
                    KoiLabelSetupElement(
                      widthMm: 40,
                      heightMm: 40,
                      referenceX: offset,
                      referenceY: offset,
                      direction: back
                          ? KoiLabelDirection.backward
                          : KoiLabelDirection.forward,
                    ),
                    KoiLabelLineElement(
                      x: x,
                      y: y,
                      width: width,
                      height: height,
                    ),
                    const KoiLabelPrintElement(),
                  ],
                );
                final paper = await capturePaper(tester, protocol, doc);
                expect([paper.width, paper.height], [320, 320]);
                for (var i = 0; i < 320 * 320; i++) {
                  final localX = (back ? 319 - i % 320 : i % 320) - offset - x;
                  final localY =
                      (back ? 319 - i ~/ 320 : i ~/ 320) - offset - y;
                  final expected =
                      localX >= 0 &&
                      localX < width &&
                      localY >= 0 &&
                      localY < height;
                  final dark = ((paper.argb[i] >> 8) & 255) < 128;
                  if (dark != expected)
                    fail('dot ${i % 320},${i ~/ 320}, expected ink=$expected');
                }
                // Rendering an off-paper primitive here tests the clipping of the
                // preview only. Only the exactly fitting rectangles must be encodable.
                if (excess != 0) return;
                final output = renderer.render(doc);
                final wire = String.fromCharCodes(
                  output.chunks.expand((c) => c),
                );
                final command = switch (protocol) {
                  KoiCommandProtocol.zpl =>
                    '^FO$x,$y^GB$width,$height,${vertical ? 1 : 3},B,0^FS',
                  KoiCommandProtocol.cpcl =>
                    vertical
                        ? 'LINE 319 303 319 319 0'
                        : 'LINE 303 317 319 317 2',
                  KoiCommandProtocol.tspl => 'BAR $x,$y,$width,$height',
                  _ => throw StateError('label only'),
                };
                expect(
                  wire,
                  contains(command),
                  reason: output.diagnostics.toString(),
                );
              },
            );
          }
        }
      }
    }
  }
}
