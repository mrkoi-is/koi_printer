"""Reject missing suites, filtered, skipped or failed Dart and Flutter runs."""
from collections import Counter
import json
from pathlib import Path
import sys


def check_events(events, directory, required):
    paths = {}
    started = {}
    finished = set()
    passed = Counter()
    done = False
    for event in events:
        kind = event['type']
        if done:
            raise ValueError('Unexpected data after final result')
        if kind == 'suite':
            suite = event['suite']
            path = (directory / suite['path']).resolve().relative_to(directory).as_posix()
            if suite['id'] in paths:
                raise ValueError(f'Duplicate suite ID for {path}')
            paths[suite['id']] = path
        elif kind == 'testStart':
            test = event['test']
            if test['id'] in started or test['metadata']['skip']:
                raise ValueError(f'Duplicate or skipped test {test["name"]}')
            started[test['id']] = (paths[test['suiteID']], test['name'])
        elif kind == 'testDone':
            key = event['testID']
            path, name = started[key]
            if key in finished or event['result'] != 'success' or event['skipped'] is not False:
                raise ValueError(f'Invalid result for {path}: {name}')
            finished.add(key)
            if event['hidden'] is False:
                passed[path] += 1
        elif kind == 'done':
            done = event['success'] is True
        elif kind == 'error':
            raise ValueError(event['error'])
    if not done or finished != set(started) or not passed:
        raise ValueError('Incomplete test run')
    missing = set(required) - set(passed)
    if missing:
        raise ValueError(f'Missing test suites: {sorted(missing)}')
    return {'suites': len(passed), 'passed': sum(passed.values()), 'testsByFile': dict(sorted(passed.items()))}


def main():
    directory, report, summary = map(Path, sys.argv[1:])
    required = {path.relative_to(directory).as_posix() for path in (directory / 'test').rglob('*_test.dart')}
    with report.open() as lines:
        result = check_events((json.loads(line) for line in lines), directory, required)
    summary.write_text(json.dumps(result, indent=2) + '\n')
    print(f'{result["passed"]} tests in {result["suites"]} suites, no skips')


if __name__ == '__main__':
    main()
