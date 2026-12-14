import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

void main() {
  test('ESC B preview uses the transmitted count and 50 ms steps', () {
    const ticket = KoiTicketDocument(
      elements: [
        KoiBeepElement(count: 12, durationMs: 75),
        KoiBeepElement(count: 0, durationMs: 0),
      ],
    );
    final wire = const KoiEscPosRenderer().render(ticket)..throwIfInvalid();
    final bytes = wire.chunks.expand((part) => part).toList();
    expect(String.fromCharCodes(bytes), contains('\x1bB\x09\x02\x1bB\x01\x01'));
    expect(KoiPreviewRenderer.deviceActions(ticket), [
      '蜂鸣 9 次，每次 100 ms（已按设备步长和范围调整）',
      '蜂鸣 1 次，每次 50 ms（已按设备步长和范围调整）',
    ]);
  });
  test(
    'ordered operations stay outside paper and do not rewrite the document',
    () {
      const label = KoiLabelDocument(
        elements: [
          KoiLabelSetupElement(
            widthMm: 50,
            heightMm: 25,
            cpclSensor: KoiCpclSensor.bar,
            cpclSensorThreshold: 0,
          ),
          KoiLabelBeepElement(interval: 240),
          KoiLabelFeedElement(dots: 34),
          KoiLabelPrintElement(),
        ],
      );
      List<int> wire() {
        final result = const KoiCpclRenderer().render(label)..throwIfInvalid();
        return result.chunks.expand((chunk) => chunk).toList();
      }

      final before = wire();
      for (var i = 0; i < 2; i++) {
        expect(
          KoiPreviewRenderer.deviceActions(
            label,
            labelProtocol: KoiCommandProtocol.cpcl,
          ),
          [
            '切换到黑标传感器，阈值 0（影响后续标签）',
            '蜂鸣 250 ms',
            '走纸 34 点',
          ],
        );
        expect(wire(), before);
      }
      expect(
        KoiPreviewRenderer.deviceActions(
          const KoiTicketDocument(
            elements: [
              KoiBeepElement(),
              KoiCashDrawerElement(),
              KoiCutElement(mode: KoiCutMode.partial),
            ],
          ),
        ),
        ['蜂鸣 3 次，每次 100 ms', '打开钱箱（引脚 2）', '走纸 6 行后半切'],
      );
      expect(
        KoiPreviewRenderer.deviceActions(
          const KoiLabelDocument(
            elements: [
              KoiLabelBeepElement(),
              KoiLabelCutElement(),
            ],
          ),
        ),
        ['蜂鸣（SOUND 0,100）', '切纸'],
      );
    },
  );
}
