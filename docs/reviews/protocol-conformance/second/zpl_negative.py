"""Run independent ZPL negative witnesses for parameterised positive-only forms."""
import csv
import json
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[3]))
from tool import check_second as gate

from tool.conformance.second.zpl_negative import FIXED, cases


def main():
    base = gate.generate('zpl')
    missing = {r['command'] for r in base} - {
        r['command'] for r in base if 'error' in r['expected']}
    negatives = gate.prepare('zpl', cases())
    forms = {r['command'] for r in negatives}
    if missing != FIXED | forms or FIXED & forms:
        raise ValueError((missing ^ (FIXED | forms), FIXED & forms))
    fixed = [next(r for r in base if r['command'] == name and not r['args']
                  and not r.get('state')) for name in sorted(FIXED)]
    rows = sorted(negatives + fixed, key=lambda r: r['id'])
    direct, program = gate.observe(rows)
    fails = [{r['id'] for r in gate.verify(rows, result)} for result in (direct, program)]
    def encode(x):
        return json.dumps(x, ensure_ascii=False, separators=(',', ':'), sort_keys=True)
    with (HERE/'zpl-negative.tsv').open('w', encoding='utf-8', newline='') as dst:
        writer = csv.writer(dst, delimiter='\t', lineterminator='\n')
        writer.writerow('protocol locator form class id args rule expected direct program result'.split())
        for case, a, b in zip(rows, direct, program):
            kind = 'fixed-replay' if case['command'] in FIXED else 'negative'
            status = 'FAIL' if any(case['id'] in fail for fail in fails) else 'PASS'
            writer.writerow(['zpl', case['source'], case['command'], kind, case['id'],
                             encode(case['args']), case['rule'], encode(case['expected']),
                             encode(a['actual']), encode(b['actual']), status])
            if status == 'FAIL':
                print(case['command'], case['args'], a['actual'], b['actual'])
    print('fixed', len(fixed), 'parameterised', len(forms), 'negatives', len(negatives),
          'failures per route', *[len(fail) for fail in fails])
    return int(any(fails))


if __name__ == '__main__':
    sys.exit(main())
