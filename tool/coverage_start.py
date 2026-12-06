#!/usr/bin/env python3
"""Clean coverage and bind the next report to the current business sources."""
import argparse
import hashlib
import json
import shutil
from pathlib import Path


def source_hashes(package):
    return {str(p.relative_to(package)): hashlib.sha256(p.read_bytes()).hexdigest()
            for p in sorted((package / 'lib').rglob('*.dart'))}


def start(package):
    coverage = package / 'coverage'
    if coverage.exists():
        shutil.rmtree(coverage)
    coverage.mkdir()
    (coverage / 'source-manifest.json').write_text(json.dumps(source_hashes(package), indent=2) + '\n')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('package')
    start(Path(parser.parse_args().package).resolve())
