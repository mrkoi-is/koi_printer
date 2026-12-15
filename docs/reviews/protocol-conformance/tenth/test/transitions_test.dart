import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer/koi_printer.dart';

typedef _Step = (String, List<String>);
Iterable<List<_Step>> _triples(List<_Step> choices) sync* {
  for (final a in choices) {
    for (final b in choices) {
      for (final c in choices) {
        yield [a, b, c];
      }
    }
  }
}

List<String> _replay(KoiNativeProgram p) {
  final imported = KoiNativeProgram.fromJson(
    jsonDecode(jsonEncode(p.toJson())),
  );
  expect(imported.bytes, p.bytes);
  final trace = KoiPreviewRenderer.nativeTrace(imported);
  expect(trace, hasLength(3));
  return trace;
}

void main() {
  for (final protocol in [KoiCommandProtocol.cpcl, KoiCommandProtocol.zpl]) {
    for (final framing in KoiSgdFraming.values) {
      test('P4 ${protocol.name} ${framing.name} pause triples', () {
        const choices = <_Step>[
          ('do device.pause', []),
          ('setvar device.pause', []),
          ('do device.unpause', []),
          ('getvar device.languages', []),
          ('do device.reset', []),
        ];
        final values = ['暂停', '暂停', '解除暂停', null, '未知'];
        var count = 0;
        for (final steps in _triples(choices)) {
          final trace = _replay(
            KoiNativeProgram(
              protocol: protocol,
              framing: framing,
              instructions: steps,
            ),
          );
          String? state;
          for (final (i, step) in steps.indexed) {
            final next = values[choices.indexOf(step)];
            final prev = state;
            if (next != '未知' || prev != null) state = next ?? prev;
            if (state == null) {
              expect(trace[i], isNot(contains('暂停状态')));
            } else {
              expect(trace[i], endsWith('暂停状态 ${prev ?? "未知"} → $state'));
            }
          }
          count++;
        }
        expect(count, 125);
      });
    }
  }
  test('P8 requested speed triples across pause, reload and reset', () {
    const choices = <_Step>[
      ('^PR', ['E', 'C', 'B']),
      ('^PR', ['2']),
      ('~PP', []),
      ('~PS', []),
      ('^JU', ['R']),
      ('~JR', []),
      ('^FS', []),
    ];
    var count = 0;
    for (final steps in _triples(choices)) {
      final trace = _replay(
        KoiNativeProgram(protocol: KoiCommandProtocol.zpl, instructions: steps),
      );
      String? rates;
      for (final (i, step) in steps.indexed) {
        rates = switch (choices.indexOf(step)) {
          0 => '打印 8 · 走纸 4 · 回退 3',
          1 => '打印 2 · 走纸 6 · 回退 2',
          4 || 5 => null,
          _ => rates,
        };
        if (rates == null) {
          expect(trace[i], isNot(contains('请求速度')));
        } else {
          expect(trace[i], contains(rates));
        }
      }
      count++;
    }
    expect(count, 343);
  });
}
