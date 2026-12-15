import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

typedef Step = (String, List<String>);
KoiNativeProgram program(List<Step> steps) =>
    KoiNativeProgram(protocol: KoiCommandProtocol.escPos, instructions: steps);
void main() {
  const forms = {
    'ESC L': [27, 76],
    'ESC S': [27, 83],
    'ESC FF': [27, 12],
    'CAN': [24],
    'FF': [12],
    'FF (in Page mode)': [12],
    'FF (in Standard mode)': [12],
    'ESC T': [27, 84],
    'ESC a': [27, 97],
    'ESC V': [27, 86],
    'ESC {': [27, 123],
  };
  for (final id in forms.keys) {
    test('all page operands $id', () {
      final limit = switch (id) {
        'ESC T' => 4,
        'ESC a' || 'ESC V' => 3,
        'ESC {' => 256,
        _ => 0,
      };
      for (var i = -1; i <= 256; i++) {
        final args = [if (i >= 0) '$i'];
        final allowed = limit == 0
            ? i == -1
            : i >= 0 && (i < limit || limit < 256 && i >= 48 && i < 48 + limit);
        if (!allowed) {
          expect(
            () => program([(id, args)]),
            throwsFormatException,
            reason: '$id $i',
          );
          continue;
        }
        final p = program([(id, args)]);
        expect(p.bytes, [...forms[id]!, if (i >= 0) i]);
        final trace = KoiPreviewRenderer.nativeTrace(p).single;
        final text = switch (id) {
          'ESC T' => ['从左向右', '从下向上', '从右向左', '从上向下'][i % 16],
          'ESC a' => ['左对齐', '居中', '右对齐'][i % 16],
          'ESC V' => ['旋转 关', '旋转 90°', '间距依机型'][i % 16],
          'ESC {' => i % 2 == 0 ? '倒置关' : '倒置开',
          'ESC L' => '请求页模式',
          'ESC S' => '标准模式',
          'ESC FF' => '打印并保留页缓冲',
          'CAN' => '清除当前区域',
          _ => '换页效果取决于设备模式',
        };
        expect(trace, contains(text));
      }
      for (final args in [
        ['-1'],
        ['bad'],
        ['0', '0'],
      ]) {
        expect(() => program([(id, args)]), throwsFormatException);
      }
    });
  }
  test('page and standard transitions, aliases and reset', () {
    for (final alias in [
      'FF',
      'FF (in Page mode)',
      'FF (in Standard mode)',
      'ESC S',
    ]) {
      for (final event in ['CAN', 'ESC FF']) {
        for (final entry in ['ESC V', 'ESC a', 'ESC {']) {
          final p = program([
            ('ESC @', []),
            ('ESC L', []),
            (entry, ['1']),
            ('ESC T', ['51']),
            (event, []),
            (alias, []),
            (event, []),
            ('ESC @', []),
            ('ESC E', ['1']),
          ]);
          final t = KoiPreviewRenderer.nativeTrace(p);
          expect(t[2], contains('标准模式设置暂不生效'));
          expect(t[4], contains('页方向 从上向下'));
          expect(t[4], contains(event == 'CAN' ? '清除当前区域' : '打印并保留页缓冲'));
          expect(t[5], contains(alias == 'ESC S' ? '退出页模式' : '打印页缓冲并返回标准模式'));
          expect(t[6], contains('标准模式不执行页操作'));
          expect(t[8], isNot(contains('页方向')));
        }
      }
    }
  });
}
