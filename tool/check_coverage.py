#!/usr/bin/env python3
"""Fail on stale LCOV, omissions, unauthorized ignores and coverage below 90%."""
import argparse
import json
import re
from pathlib import Path
from coverage_start import source_hashes

parser = argparse.ArgumentParser()
parser.add_argument('package')
parser.add_argument('--minimum', type=float, default=90)
parser.add_argument('--require-branches', action='store_true')
args = parser.parse_args()
root = Path(args.package).resolve()
lcov = root / 'coverage/lcov.info'
stamp = root / 'coverage/source-manifest.json'
if not lcov.is_file():
    raise SystemExit('Missing current LCOV report')
if not stamp.is_file() or json.loads(stamp.read_text()) != source_hashes(root):
    raise SystemExit('Missing or stale coverage source manifest; run coverage_start.py before tests')
if lcov.stat().st_mtime_ns < stamp.stat().st_mtime_ns:
    raise SystemExit('LCOV predates the current run')
policy = json.loads((Path(__file__).parent / 'coverage_policy.json').read_text())
allowed = set(policy['nativeBridges']) | set(policy['declarationsOnly'])
records = {}
branch_records = {}
for block in lcov.read_text().split('end_of_record'):
    lines = block.strip().splitlines()
    sf = next((line[3:] for line in lines if line.startswith('SF:')), None)
    if sf is None:
        continue
    source = Path(sf)
    source = source if source.is_absolute() else root / source
    data = [(int(m[1]), int(m[2])) for line in lines
            if (m := re.fullmatch(r'DA:(\d+),(\d+)(?:,.*)?', line))]
    if source.resolve() in records:
        raise SystemExit('Duplicate LCOV source: ' + str(source))
    source = source.resolve()
    records[source] = data
    branches = [
        (int(match[1]), match[2] != '-' and int(match[2]) > 0)
        for line in lines
        if (match := re.fullmatch(r'BRDA:(\d+),\d+,\d+,(\d+|-)', line))
    ]
    if branches and source.is_relative_to(root / 'lib'):
        branch_records[str(source.relative_to(root))] = branches
missing, empty, excluded, unauthorized = [], [], [], []
for source in sorted((root / 'lib').rglob('*.dart')):
    content = source.read_text()
    key = str(Path(root.name) / source.relative_to(root))
    for line in content.splitlines():
        if 'coverage:ignore' not in line:
            continue
        if 'coverage:ignore-file' in line and key in policy['nativeBridges']:
            continue
        if ('coverage:ignore-line' in line and 'const ' in line and '._();' in line
                and key in policy['privateConstructors']):
            continue
        unauthorized.append(key)
    text = re.sub(r'/\*.*?\*/|//[^\n]*', '', content, flags=re.S)
    if not re.search(r'\b(class|mixin|extension|enum)\b|\)\s*(?:=>|\{)', text):
        continue  # Data-only and export-only libraries have no executable lines.
    if source.resolve() not in records:
        (excluded if key in allowed else missing).append(key)
    elif not records[source.resolve()]:
        empty.append(key)
rows = [row for source, data in records.items() if source.is_relative_to(root / 'lib') for row in data]
hit = sum(count > 0 for _, count in rows)
total = len(rows)
report = {
    'package': root.name, 'hit': hit, 'total': total,
    'percent': hit / total * 100 if total else 0,
    'missing': missing, 'empty': empty, 'unauthorizedIgnores': unauthorized,
    'declaredExclusions': excluded,
    'files': {str(source.relative_to(root)): {'hit': sum(count > 0 for _, count in data), 'total': len(data)}
              for source, data in records.items() if source.is_relative_to(root / 'lib')},
}
branch_total = sum(len(branches) for branches in branch_records.values())
if branch_total:
    branch_hit = sum(covered for branches in branch_records.values() for _, covered in branches)
    report['branchCoverage'] = {
        'hit': branch_hit,
        'total': branch_total,
        'percent': branch_hit / branch_total * 100,
        'files': {
            filename: {
                'hit': sum(covered for _, covered in branches),
                'total': len(branches),
                'uncoveredLines': sorted({line for line, covered in branches if not covered}),
            }
            for filename, branches in branch_records.items()
        },
    }
elif args.require_branches:
    raise SystemExit('Missing LCOV branch coverage for library sources')
(root / 'coverage/summary.txt').write_text(json.dumps(report, indent=2) + '\n')
print(json.dumps(report, indent=2))
if missing or empty or unauthorized or not total or hit / total * 100 < max(args.minimum, 90):
    raise SystemExit(1)
