#!/usr/bin/env python3
"""Offline independent protocol checks. The snapshot command is opt-in."""
import argparse
from collections import Counter
from datetime import datetime, timezone
from hashlib import sha256
import json
from pathlib import Path
import re
import subprocess
import sys

if __package__:
    from .conformance import manuals, vectors
else:
    from conformance import manuals, vectors

ROOT = manuals.ROOT
LOCK = manuals.DOCS / 'evidence-lock.json'
SGD = manuals.DOCS / 'sgd-operations.json'


def valid_bytes(data):
    return isinstance(data, list) and all(type(b) is int and 0 <= b <= 255 for b in data)


def valid_source(case, pages, epson):
    source = case['source']
    if not isinstance(source, str):
        return False
    if case['protocol'] == 'escPos':
        return source in epson and (case['command'] == source or
                                     (source, case['command']) == ('GS k', 'GS k <m=73>'))
    limit = pages.get(case['protocol'], 0)
    for part in source.split(','):
        match = re.fullmatch(r'(\d+)(?:–(\d+))?', part)
        if not match or not 1 <= int(match[1]) <= int(match[2] or match[1]) <= limit:
            return False
    return True


def inventory(cases):
    manual = json.loads(manuals.MANIFEST.read_text())['protocols']
    pages = {k: v['pages'] for k, v in manual.items() if k != 'escPos'}
    pages['tspl'] -= 18
    epson = {row[1] for row in json.loads(manuals.HISTORY.read_text())['protocols']['escPos']['rows']}
    ids = set()
    counts = Counter()
    for case in cases:
        if not case['id'] or case['id'] in ids:
            raise ValueError(f'Duplicate or empty case {case["id"]}')
        ids.add(case['id'])
        expected = case['expected']
        if (not isinstance(expected, dict) or not expected or not case['command']
                or not valid_source(case, pages, epson)
                or (('args' in case) == ('frame' in case))):
            raise ValueError(f'Missing assertion or source for {case["id"]}')
        if 'frame' in case:
            if ((case['protocol'], case['command']) not in {('tspl', '<ESC>!S'), ('zpl', '~HB')}
                    or not valid_bytes(case['frame'])):
                raise ValueError(f'Invalid parser input {case["id"]}')
            if 'error' in expected:
                ok = expected == {'error': 'frame'}
            elif case['protocol'] == 'tspl':
                ok = set(expected) == {'activity', 'flags'} and len(expected['flags']) == 3
            else:
                ok = set(expected) == {'volts', 'temperature'} and len(expected['volts']) == 2
        elif not isinstance(case['args'], list) or not all(isinstance(a, str) for a in case['args']):
            raise ValueError(f'Invalid arguments {case["id"]}')
        elif 'error' in expected:
            ok = expected == {'error': 'argument'}
        else:
            ok = (set(expected) == {'bytes', 'reply'} and expected['bytes']
                  and valid_bytes(expected['bytes'])
                  and expected['reply'] in (None, 'escPosPolledStatus', 'singleByteStatus',
                                             'tsplExtendedStatus', 'zplBattery', 'tsplDecimal',
                                             'tsplRtc', 'tsplFiles', 'tsplCodePage', 'responseWindow'))
        if not ok:
            raise ValueError(f'Invalid expectation {case["id"]}')
        counts[case['protocol']] += 1
    if set(counts) != set(manuals.REVISIONS):
        raise ValueError('Missing protocol cases')
    return {'counts': dict(counts), 'casesSha256': manuals.digest(cases),
            'manualsSha256': sha256(manuals.MANIFEST.read_bytes()).hexdigest(),
            'sgdSha256': sha256(SGD.read_bytes()).hexdigest()}


def catalog_report(observed, cases):
    """Certificate of inventory and explicit links, never a conformance score."""
    delta = json.loads((manuals.DOCS / 'catalog-delta.json').read_text())['catalogs']
    legacy = json.loads(manuals.HISTORY.read_text())['protocols']
    actual = observed['catalogs']
    if set(delta) != set(actual) or set(observed['bindings']) != set(legacy):
        raise ValueError('Missing catalog or protocol')
    for key, change in delta.items():
        forms = actual[key]
        names = set(forms)
        additions = set(change['added'])
        prior = (names - additions) | set(change['removed'])
        for values, version in ((forms, 'current'), (prior, 'previous')):
            if (len(names) != len(forms) or not additions <= names or change['removed']
                    or change[version] != {'count': len(values), 'idsSha256': manuals.digest(sorted(values))}):
                raise ValueError(f'Unreviewed form changes: {key} / {version}')
    mapping = {}
    counts = Counter((t['protocol'], t['command']) for t in cases)
    for key, rows in observed['bindings'].items():
        entries = legacy[key]['rows'] + manuals.EXTRA.get(key, [])
        if [[r['locator'], r['id']] for r in rows] != [[str(loc), name] for loc, name in entries]:
            raise ValueError(f'Unmatched manual entries: {key}')
        for row in rows:
            if not row['forms'] or set(row['forms']) - set(actual[key]):
                raise ValueError(f'Unmatched form: {row}')
            label = f"{key}/{row['locator']}/{row['id']}"
            mapping[label] = row['forms']
    samples = {}
    for key, forms in actual.items():
        if key.endswith('.sgd'):
            continue
        samples[key] = {name: counts[key, name] for name in forms}
        if sum(samples[key].values()) != sum(1 for c in cases if c['protocol'] == key):
            raise ValueError(f'Unknown sample form: {key}')
    candidates = {}
    for page, verb, name, status, inputs in json.loads(SGD.read_text()):
        operation = f'{verb} {name}'
        if operation in candidates:
            raise ValueError(f'Duplicate SGD operation: {operation}')
        candidates[operation] = {
            'page': page, 'sourceStatus': status, 'inputs': len(inputs),
            'registered': {entry: operation in actual[entry + '.sgd'] for entry in ('cpcl', 'zpl')}}
        if status != 'conflict' and (not inputs or not all(candidates[operation]['registered'].values())):
            raise ValueError(f'Missing SGD input or endpoint: {operation}')
    return {'manualToForms': mapping, 'vectorsByForm': samples, 'sgd': candidates,
            'scope': 'Inventory only. Native grammar, model, editor and preview require separate evidence.'}


def verify(cases, actual):
    expected = {row['id']: row['expected'] for row in cases}
    seen = set()
    errors = {}
    for row in actual:
        key = row['id']
        if key not in expected or key in seen:
            raise ValueError(f'Unknown or duplicate observation {key}')
        seen.add(key)
        if set(row) != {'id', 'actual'} or manuals.digest(row['actual']) != manuals.digest(expected[key]):
            errors[key] = {'expected': expected[key], 'observation': row}
    missing = set(expected) - seen
    if missing:
        raise ValueError(f'Missing observations ({len(missing)}): {sorted(missing)[0]}')
    if errors:
        first = next(iter(errors))
        raise ValueError(f'{len(errors)} mismatches, first {first}: {errors[first]}')


def observe(cases):
    inputs = [{k: value for k, value in row.items() if k != 'expected'} for row in cases]
    result = subprocess.run(['dart', 'tool/conformance/observe.dart'], cwd=ROOT,
                            input=json.dumps(inputs), text=True, stdout=subprocess.PIPE, check=True)
    return json.loads(result.stdout)


def write(path, data):
    path.write_text(json.dumps(data, indent=2, ensure_ascii=False) + '\n')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--catalog', type=Path, help='check current form IDs and manual bindings')
    parser.add_argument('--snapshot', type=Path, help='verify extracted manual sources against lock')
    parser.add_argument('--output', type=Path, help='directory for recorded observations')
    args = parser.parse_args()
    if args.output:
        args.output.mkdir(exist_ok=True, parents=True)
        # Only a fully validated run may leave a completion marker.
        (args.output / 'vectors.json').unlink(missing_ok=True)
    manual = json.loads(manuals.MANIFEST.read_text())
    manuals.validate(manual)
    if args.snapshot:
        imported = manuals.snapshot(args.snapshot)
        manuals.validate(imported)
        if imported != manual:
            raise ValueError('Imported source does not match reviewed manifest')
    cases = vectors.cases()
    lock = inventory(cases)
    if lock != json.loads(LOCK.read_text()):
        raise ValueError(f'Unreviewed source or assertion changes: {lock}')
    if args.catalog:
        trace = catalog_report(json.loads(args.catalog.read_text()), cases)
        if args.output:
            write(args.output / 'manual-to-forms.json', trace)
    rows = observe(cases)
    if args.output:
        with (args.output / 'observations.jsonl').open('w') as stream:
            for item in rows:
                print(json.dumps(item, separators=(',', ':')), file=stream)
        with (args.output / 'cases.jsonl').open('w') as stream:
            for item in cases:
                print(json.dumps(item, separators=(',', ':')), file=stream)
    verify(cases, rows)
    result = {**lock, 'checkedUtc': datetime.now(timezone.utc).isoformat(),
              'scope': 'Enumerated wire and parser vectors only', 'passed': len(cases)}
    if args.output:
        tmp = args.output / 'vectors.json.tmp'
        write(tmp, result)
        tmp.replace(args.output / 'vectors.json')
    print(json.dumps(result))


if __name__ == '__main__':
    try:
        main()
    except ValueError as error:
        sys.exit(str(error))
