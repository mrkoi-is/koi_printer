"""Join the independent observations to current native form IDs without guessing equivalence."""
import csv
from hashlib import sha256
import json
import sys
from collections import Counter, defaultdict
from pathlib import Path

BASE = Path(__file__).resolve().parent


def read_rows(name):
    with (BASE / name).open(encoding='utf-8', newline='') as f:
        yield from csv.DictReader(f, delimiter='\t')


def verify(protocol):
    refs = json.loads((protocol / 'manual-to-forms.json').read_text())
    binding = defaultdict(list)
    vectors = refs['vectorsByForm']
    for key, names in refs['manualToForms'].items():
        language, page, _ = key.split('/', 2)
        for form in names:
            binding[language, form].append(page)
    observed = Counter()
    cases = [json.loads(line) for line in (protocol / 'cases.jsonl').read_text().splitlines()]
    summary = json.loads((protocol / 'vectors.json').read_text())
    lock = json.loads((BASE.parent / 'evidence-lock.json').read_text())
    def digest(obj):
        encoded = json.dumps(obj, ensure_ascii=False, sort_keys=True, separators=(',', ':'))
        return sha256(encoded.encode()).hexdigest()
    if digest(cases) != lock['casesSha256'] or any(summary[k] != v for k, v in lock.items()):
        raise ValueError('unrecognized evidence batch')
    actual = {}
    for line in (protocol / 'observations.jsonl').read_text().splitlines():
        row = json.loads(line)
        if row['id'] in actual:
            raise ValueError('duplicate observation')
        actual[row['id']] = row['actual']
    if len(cases) != summary['passed'] or len(actual) != len(cases):
        raise ValueError('incomplete observations')
    for case in cases:
        if digest(actual.pop(case['id'])) != digest(case['expected']):
            raise ValueError('observation mismatch: ' + case['id'])
        observed[case['protocol'], case['command']] += 1
    if observed != Counter({(p, f): n for p, forms in vectors.items() for f, n in forms.items()}):
        raise ValueError('sample count mismatch')
    extra = Counter()
    locators = defaultdict(list)
    for file in ['literals.tsv', 'escpos_extra.tsv', 'tspl_extra.tsv', 'cpcl_extra.tsv', 'zpl_extra.tsv']:
        for row in read_rows(file):
            key = row['protocol'], row['form']
            if key[1] not in vectors[key[0]] or not row['expectedHex']:
                raise ValueError(f'{file}: unknown ID or missing expectation {key}')
            if row['expectedHex'] != row['observedHex'] or row.get('verdict', 'PASS') != 'PASS':
                raise ValueError(f'{file}: mismatched value {key}')
            extra[key] += 1
            locators[key].append(row['locator'])
    yield ['协议', '原生表单', '目录或正文定位', '定位方式', 'Python 样本', '独立 Dart 脚本样本', '脚本另查表行或页码', '后续核查']
    for language, forms in vectors.items():
        direct = {name for lang, name in binding if lang == language}
        for name, count in sorted(forms.items()):
            key = language, name
            links = binding.get(key, [])
            reason = '手册绑定'
            if not links and locators[key]:
                reason = '补充样本定位'
                if key == ('escPos', 'TEXT'):
                    reason = 'SDK 文字别名，按 ASCII 验证'
            elif not links:
                # A form name can start with a command that has a different
                # meaning. Never credit such candidates as direct bindings.
                label = name.removeprefix('! U1 ') if language == 'cpcl' else name
                candidates = [s for s in direct if label == s or label.startswith(s + ' ')]
                if candidates:
                    base = max(candidates, key=len)
                    links = binding[language, base]
                    reason = f'名称候选 {base}，待核'
                else:
                    reason = '待定位'
            note = '核参数与跨层等价' if count or extra[key] else '另查包内测试，补独立样本'
            yield [language, name, ','.join(dict.fromkeys(links)), reason, count,
                   extra[key], ','.join(dict.fromkeys(locators[key])), note]


if __name__ == '__main__':
    writer = csv.writer(sys.stdout, delimiter='\t', lineterminator='\n')
    writer.writerows(verify(Path(sys.argv[1])))
