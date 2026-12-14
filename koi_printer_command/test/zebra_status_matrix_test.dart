import 'package:koi_printer_command/koi_printer_command.dart';
import 'package:test/test.dart';

// P1134473-11EN Rev A. The four columns come directly from Tables 8/9
// (pp. 226–228) and 25/26 (pp. 1097–1099). Positions count from the right.
// Assemble wire nibbles independently of the expected decimal bit totals.
typedef _Flag = (String name, int nibble, int digit, int expected);

const _errors = <_Flag>[
  ('media out', 1, 1, 1),
  ('ribbon out', 1, 2, 2),
  ('head open', 1, 4, 4),
  ('cutter fault', 1, 8, 8),
  ('printhead over temperature', 2, 1, 16),
  ('motor over temperature', 2, 2, 32),
  ('bad printhead element', 2, 4, 64),
  ('printhead detection error', 2, 8, 128),
  ('invalid firmware configuration', 3, 1, 256),
  ('printhead thermistor open', 3, 2, 512),
  // No defined flags use 0x400 or 0x800. Seven KR403-specific bits follow.
  ('paper jam during retract', 4, 1, 4096),
  ('presenter not running', 4, 2, 8192),
  ('paper feed error', 4, 4, 16384),
  ('clear paper path failed', 4, 8, 32768),
  ('retract timed out', 5, 2, 131072),
  ('black mark calibration error', 5, 4, 262144),
  ('black mark not found', 5, 8, 524288),
  // Paused is footnoted KR403-only in Table 25, but not in Table 8.
  ('paused error bit', 5, 1, 65536),
];

const _warnings = <_Flag>[
  ('calibrate media', 1, 1, 1),
  ('clean printhead', 1, 2, 2),
  ('replace printhead', 1, 4, 4),
  // KR403-specific warnings in both tables.
  ('paper near end', 1, 8, 8),
  ('paper before head', 2, 1, 16),
  ('black mark', 2, 2, 32),
  ('paper after head', 2, 4, 64),
  ('loop ready', 2, 8, 128),
  ('presenter', 3, 1, 256),
  ('retract ready', 3, 2, 512),
  ('in retract', 3, 4, 1024),
  ('at bin', 3, 8, 2048),
];

typedef _Mask = ({String wire, int expected});
const _Mask _zero = (wire: '00000000', expected: 0);

_Mask _mask(List<_Flag> flags, int subset) {
  final digits = List<int>.filled(8, 0);
  var expected = 0;
  for (var i = 0; i < flags.length; i++) {
    if (subset & (1 << i) == 0) continue;
    final (_, nibble, digit, value) = flags[i];
    digits[8 - nibble] |= digit;
    expected += value;
  }
  const hex = '0123456789ABCDEF';
  return (wire: digits.map((v) => hex[v]).join(), expected: expected);
}

String _hq(String ef, String e2, String e1, String wf, String w2, String w1) =>
    '\x02PRINTER STATUS\r\nERRORS: $ef $e2 $e1\r\nWARNINGS: $wf $w2 $w1\x03';

String _sgd(String fields, bool separate) =>
    separate ? '"${fields.replaceAll(',', '","')}"' : '"$fields"';

void _match(Object? actual, Object? expected, String frame) {
  // A matcher or test case per frame is too expensive for a complete matrix.
  if (actual != expected) {
    throw StateError('Frame $frame expected $expected, got $actual');
  }
}

void _check(_Mask error, _Mask warning) {
  final e = error.expected;
  final w = warning.expected;
  final ef = e == 0 ? '0' : '1';
  final wf = w == 0 ? '0' : '1';
  final hq = _hq(ef, '00000000', error.wire, wf, '00000000', warning.wire);
  _match(KoiZplStatusQuery.parse(hq.codeUnits), (
    errors: (0, e),
    warnings: (0, w),
  ), hq);
  // The first SGD flag is independent on the wire. Preserve both values
  // even for synthetic combinations that a specific model may never emit.
  for (final paused in [false, true]) {
    final fields =
        '${paused ? 1 : 0},$ef,00000000,${error.wire},'
        '$wf,00000000,${warning.wire}';
    for (final separate in [false, true]) {
      final sgd = _sgd(fields, separate);
      _match(KoiZplStatusQuery.parseSgd(sgd.codeUnits), (
        paused: paused,
        errors: (0, e),
        warnings: (0, w),
      ), sgd);
    }
  }
}

void _rejectGroups(
  String ef,
  String e2,
  String e1,
  String wf,
  String w2,
  String w1,
) {
  final hq = _hq(ef, e2, e1, wf, w2, w1);
  _match(KoiZplStatusQuery.parse(hq.codeUnits), null, hq);
  for (final separate in [false, true]) {
    final sgd = _sgd('0,$ef,$e2,$e1,$wf,$w2,$w1', separate);
    _match(KoiZplStatusQuery.parseSgd(sgd.codeUnits), null, sgd);
  }
}

void main() {
  test('Tables 8/25 and 9/26 independently pin all assigned positions', () {
    for (final (flags, count, union) in [
      (_errors, 18, '000FF3FF'),
      (_warnings, 12, '00000FFF'),
    ]) {
      expect(flags, hasLength(count));
      expect(flags.map((f) => f.$1).toSet(), hasLength(count));
      expect(flags.map((f) => (f.$2, f.$3)).toSet(), hasLength(count));
      expect(_mask(flags, (1 << count) - 1).wire, union);
      for (final flag in flags) {
        expect(flag.$3, isIn([1, 2, 4, 8]), reason: flag.$1);
        expect(flag.$3 << (4 * (flag.$2 - 1)), flag.$4, reason: flag.$1);
      }
    }
  });
  test('manual examples preserve a separate pause and the full fault mask', () {
    const hq =
        '\x02PRINTER STATUS\r\nERRORS: 1 00000000 00000005\r\n'
        'WARNINGS: 1 00000000 00000002\x03';
    // Check both constructors against the literal printed examples, then
    // exercise the resulting wire formats on all three parser paths.
    expect(_hq('1', '00000000', '00000005', '1', '00000000', '00000002'), hq);
    _check((wire: '00000005', expected: 5), (wire: '00000002', expected: 2));
    const sgd = '"1,1,00000000,00000004,0,00000000,00000000"';
    // The 4/0 example is decoded in the first error subset block below.
    expect(_sgd('1,1,00000000,00000004,0,00000000,00000000', false), sgd);
    expect(
      _sgd('0,0,00000000,00000000,0,00000000,00000000', true),
      '"0","0","00000000","00000000","0","00000000","00000000"',
    );
    _check(
      (wire: '000FF3FF', expected: 1045503),
      (wire: '00000FFF', expected: 4095),
    );
  });

  // Sixteen bounded tests keep per-test runtime small, including under
  // coverage. The ranges partition all 2^18 error subsets without gaps.
  const block = 16384;
  for (var first = 0; first < 262144; first += block) {
    test(
      'error subsets $first through ${first + block - 1}, all wire layouts',
      () {
        for (var s = first; s < first + block; s++) {
          _check(_mask(_errors, s), _zero);
        }
      },
    );
  }
  test('all nonempty warning subsets, all wire layouts', () {
    // The empty pair was already checked in the error loop.
    for (var s = 1; s < 4096; s++) {
      _check(_zero, _mask(_warnings, s));
    }
  });
  test('all 18 x 12 single-error/single-warning pairs, all wire layouts', () {
    var pairs = 0;
    for (var e = 0; e < 18; e++) {
      for (var w = 0; w < 12; w++) {
        _check(_mask(_errors, 1 << e), _mask(_warnings, 1 << w));
        pairs++;
      }
    }
    expect(pairs, 216);
  });
  test('contradictory and malformed summary flags never signal readiness', () {
    const none = '00000000';
    for (final (index, _) in _errors.indexed) {
      _rejectGroups(
        '0',
        none,
        _mask(_errors, 1 << index).wire,
        '0',
        none,
        none,
      );
    }
    for (final (index, _) in _warnings.indexed) {
      _rejectGroups(
        '0',
        none,
        none,
        '0',
        none,
        _mask(_warnings, 1 << index).wire,
      );
    }
    for (final flag in ['1', '2', '-1', '01', '']) {
      _rejectGroups(flag, none, none, '0', none, none);
      _rejectGroups('0', none, none, flag, none, none);
    }
    // Group 2 is not assigned in these tables. Synthetic nonzero values
    // verify field order and the summary flag contract only.
    _rejectGroups('0', '80000000', none, '0', none, none);
    _rejectGroups('0', none, none, '0', '80000000', none);
    for (final separate in [false, true]) {
      for (final flag in ['2', '-1', '01', '']) {
        final invalid = _sgd('$flag,0,$none,$none,0,$none,$none', separate);
        _match(KoiZplStatusQuery.parseSgd(invalid.codeUnits), null, invalid);
      }
    }
  });
  test('preserves unsigned group 2 values independently in both parsers', () {
    final hq = _hq('1', '80000000', '00000001', '1', 'FFFFFFFF', '00000002');
    const errors = (2147483648, 1);
    const warnings = (4294967295, 2);
    expect(KoiZplStatusQuery.parse(hq.codeUnits), (
      errors: errors,
      warnings: warnings,
    ));
    for (final separate in [false, true]) {
      final sgd = _sgd('1,1,80000000,00000001,1,FFFFFFFF,00000002', separate);
      expect(KoiZplStatusQuery.parseSgd(sgd.codeUnits), (
        paused: true,
        errors: errors,
        warnings: warnings,
      ));
    }
  });
}
