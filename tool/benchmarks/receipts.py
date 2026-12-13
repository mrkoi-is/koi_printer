"""Time the frozen JSON store and the current SDK sequentially, on one host."""

import argparse
import hashlib
import json
import math
from pathlib import Path
import platform
from statistics import median
import subprocess
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[2]
SDK = ROOT / 'koi_printer'
BASELINE = ROOT / 'docs/reviews/2026-12-12/receipts/json_store.dart.txt'
BASELINE_SHA = 'd88c654b340ac4d20ecd89b83c0755eed06b2da3146553839278fee46868bbe1'
DRIVER = SDK / 'tool/receipt_benchmark.dart'
STORE = SDK / 'lib/src/service/koi_remote_file_receipt_store.dart'
SIZES = (16, 1024, 4096, 8192)
REQUIRED = ('hit', 'progress', 'terminal')
AUXILIARY = ('miss', 'reserve', 'open', 'contended')


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def measure(output):
    if sha(BASELINE) != BASELINE_SHA:
        raise ValueError('Frozen JSON baseline has changed')
    output.mkdir(parents=True, exist_ok=False)
    metadata = {
        'platform': platform.platform(), 'arch': platform.machine(),
        'dart': subprocess.check_output(['dart', '--version'], text=True).strip(),
        'sha256': {str(p.relative_to(ROOT)): sha(p) for p in
                   (BASELINE, STORE, DRIVER, ROOT / 'pubspec.lock')},
        'active': 128, 'warmup': 8, 'unit': 'microseconds',
    }
    (output / 'environment.json').write_text(json.dumps(metadata, indent=2) + '\n')
    # Both executables resolve the very same SDK, VM, lockfile and receipt type.
    # The original journal had no close() and the driver skips close in JSON mode.
    build = SDK / 'build'
    build.mkdir(exist_ok=True)
    with TemporaryDirectory(dir=build, prefix='receipt-comparison-') as scratch:
        old = Path(scratch) / 'json_store.dart'
        old.write_bytes(BASELINE.read_bytes())
        driver = Path(scratch) / 'benchmark.dart'
        legacy = DRIVER.read_text().replace(
            'package:koi_printer/src/service/koi_remote_file_receipt_store.dart',
            old.name,
        )
        if legacy == DRIVER.read_text():
            raise ValueError('Missing benchmark import')
        driver.write_text(legacy + '\nextension on KoiRemoteFileReceiptStore { Future<void> close() async {} }\n')
        for engine, script in [('json', driver), ('sqlite', DRIVER)]:
            subprocess.run(['dart', 'run', str(script), engine,
                            str(output / f'{engine}.jsonl')], cwd=SDK, check=True)
    for name, digest in metadata['sha256'].items():
        if sha(ROOT / name) != digest:
            raise ValueError(f'Changed during measurement: {name}')


def summarize(output):
    values = {}
    for engine in ['json', 'sqlite']:
        for line in (output / f'{engine}.jsonl').read_text().splitlines():
            row = json.loads(line)
            key = engine, row['count'], row['op'], row['round']
            times = sorted(row['us'])
            if (key in values or row['engine'] != engine or row['errors'] or
                    len(times) < (100 if row['op'] in REQUIRED else 5)):
                raise ValueError(f'Duplicate, failed or incomplete sample: {key}')
            values[key] = median(times), times[math.ceil(len(times) * .95) - 1]
    report = []
    for count in SIZES:
        for op in REQUIRED + AUXILIARY:
            result = {'historical': count, 'operation': op, 'failures': 0}
            for engine in ['json', 'sqlite']:
                rounds = [values[engine, count, op, r] for r in (1, 2, 3)]
                result[engine] = dict(zip(('p50_us', 'p95_us'), map(median, zip(*rounds))))
            old, new = (result[engine]['p95_us'] for engine in ('json', 'sqlite'))
            result['reduction_pct'] = round(100 * (1 - new / old), 3)
            if count == 8192 and op in REQUIRED:
                result['pass'] = new * 5 <= old
                print(f'{op}: {old} -> {new} us ({result["reduction_pct"]}% reduction)')
            report.append(result)
    (output / 'summary.json').write_text(json.dumps(report, indent=2) + '\n')
    if not all(item.get('pass', True) for item in report):
        raise SystemExit('At least one 8192-record P95 missed the 80% target')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('output', type=Path)
    parser.add_argument('--summarize-only', action='store_true')
    args = parser.parse_args()
    if not args.summarize_only:
        measure(args.output.resolve())
    summarize(args.output.resolve())
