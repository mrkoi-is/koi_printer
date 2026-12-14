"""Reconcile independently extracted source rows against the historic command index.

Import uses the reviewed PDFKit output. Offline CI validates the locked inventory
and the original rows, without downloading, caching or distributing manuals.
"""
from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[2]
DOCS = ROOT / 'docs/reviews/protocol-conformance'
HISTORY = ROOT / 'docs/remediation/0.3.0/public-command-index.json'
MANIFEST = DOCS / 'manuals.json'
REVISIONS = {
    'escPos': 'Online command table, 2026-12-13 (normalized row digest only)',
    'tspl': 'TSPL/TSPL2 3.0, revision history 2026-04-30',
    'cpcl': 'P1073699-001 Rev A',
    'zpl': 'P1134473-11EN Rev A',
}
EXTRA = {
    'cpcl': [[125, 'ENDML'], [125, 'ENDMULTILINE'], [183, '<LF>'], [184, '<CR>'],
             [237, '<FF>'], [291, '<BEL>'], [292, '<BS>']],
    'zpl': [[306, '~JK']],
}


def digest(obj):
    return sha256(json.dumps(obj, ensure_ascii=False, sort_keys=True,
                             separators=(',', ':')).encode()).hexdigest()


def pages(path, start=1):
    pieces = re.split(r'(?m)^--- PAGE (\d+) ---\n', path.read_text())
    numbers = list(map(int, pieces[1::2]))
    if not numbers or numbers != list(range(start, start + len(numbers))):
        raise ValueError(f'Invalid page sequence: {path}')
    return dict(zip(numbers, pieces[2::2]))


def tspl(p):
    sections = {'Commands for Windows Driver', 'BASIC Commands and Functions',
                'Printer Global Variables', 'Message Translation Protocols', 'Revision History'}
    for page in range(4, 12):
        for title, number in re.findall(r'(?m)^(.+?)\.{3,}\s*(\d+) *$', p[page]):
            title = title.strip()
            if (title not in sections and not title.endswith(' Commands')
                    and not title.startswith('APPLICATOR I/O INTERFACE')):
                yield [number, title]


def cpcl(p, columns):
    fixes = {'END (File Session Comm': 'END (File Session Command)',
             'PRINT (File Session Co': 'PRINT (File Session Command)',
             'FORM (Utilities Comman': 'FORM (Utilities Command)',
             'REVERSE (Utilities Com': 'REVERSE (Utilities Command)'}
    for page, content in columns.items():
        section = content.split('Command\n', 1)[1].split('CPCL FOR', 1)[0]
        for line in section.strip().splitlines():
            yield [page, fixes.get(line.strip(), line.strip())]
    for page in (38, 22, 23, 24):
        for name in re.findall(r'(?m)^!(?: [A-Z0-9-]+)?', p[page]):
            if name != '! UTILTIES' and not (page == 23 and name == '! U1'):
                yield [page, name]
    for page in (44, 51, 58, 69, 73, 78):
        section = p[page][p[page].index('\nBARCODE '):]
        for name in dict.fromkeys(re.findall(
                r'(?m)^(V?BARCODE [A-Z0-9-]+|END[A-Z]+) *(?=\[X\]|<CR>)', section)):
            yield [page, name]
    # Adjacent columns run into one another in the text layer.
    seen = set()
    for page in (40, 41):
        codes = re.findall(r'\b(?:128[ABCE]?|39C?|93|CODABAR(?:16)?|EAN(?:13|8)[25]?|'
                           r'F39C?|FIM|I2OF5[CG]?|INDUST2OF5C?|MSI(?:10(?:10)?|1110)?|'
                           r'NW7(?:HEX)?|PLESSEY|PLUS[25]|POSTNET|UCCEAN128E?|UPC[AE][25]?)\b', p[page])
        for code in dict.fromkeys(codes):
            if code not in seen:
                seen.add(code)
                yield [page, 'BARCODE type ' + code]


def zpl(p):
    for page in range(3, 11):
        for title, number in re.findall(r'(?m)^([~^].+?)\.{3,}\s*(\d+) *$', p[page]):
            if title.startswith(('^B3 Code 39 Barcode', '^IS and image save and image')):
                continue
            match = re.fullmatch(r'([~^][A-Z0-9@]{1,2})(?: (?:or )?([~^][A-Z0-9@]{1,2})| - .*)?', title.strip())
            if not match:
                raise ValueError(title)
            for name in filter(None, match.groups()):
                yield [page, name, int(number)]


def compare(rows, previous):
    new = Counter(map(tuple, rows))
    old = Counter(map(tuple, previous))
    return {'added': sorted((new - old).elements()), 'missing': sorted((old - new).elements())}


def snapshot(directory):
    historical = json.loads(HISTORY.read_text())
    manual = {'retrieved': '2026-12-13', 'historicalSha256': sha256(HISTORY.read_bytes()).hexdigest(),
              'protocols': {}, 'conflicts': []}
    for key, revision in REVISIONS.items():
        section = historical['protocols'][key]
        facts = {'revision': revision, 'url': section['source'], 'locator': section['locator']}
        if key == 'escPos':
            rows = json.loads((directory / 'escPos.json').read_text())
        else:
            facts['pdfSha256'] = sha256((directory / (key + '.pdf')).read_bytes()).hexdigest()
            p = pages(directory / (key + '.txt'))
            facts['pages'] = len(p)
            if key == 'tspl':
                rows = list(tspl(p))
            elif key == 'cpcl':
                rows = list(cpcl(p, pages(directory / 'cpcl.columns', 29)))
            else:
                toc = list(zpl(p))
                for _, name, target in toc:
                    if name not in p.get(target, ''):
                        raise ValueError(f'{name} missing from ZPL body page {target}')
                rows = [entry[:2] for entry in toc]
                facts['bodyPages'] = {name: page for _, name, page in toc}
                for page in range(60, 442):
                    for name in re.findall(r'(?m)^Format: *([~^][A-Z0-9][A-Z0-9@]?)', p[page]):
                        if name not in facts['bodyPages']:
                            manual['conflicts'].append([key, page, name, 'format vs heading/example'])
            for page, name in EXTRA.get(key, []):
                if name not in p[page]:
                    raise ValueError(f'{key} {name} missing at {page}')
        facts['indexRows'] = len(rows)
        facts['rowsSha256'] = digest(sorted(rows))
        facts['indexDelta'] = compare(rows, section['rows'])
        facts['additionalBodyRows'] = EXTRA.get(key, [])
        manual['protocols'][key] = facts
    return manual


def validate(manual):
    legacy = json.loads(HISTORY.read_text())
    if manual['historicalSha256'] != sha256(HISTORY.read_bytes()).hexdigest():
        raise ValueError('Historical index has changed')
    if set(manual['protocols']) != set(REVISIONS):
        raise ValueError('Missing protocol')
    for key, item in manual['protocols'].items():
        old = legacy['protocols'][key]
        if (item['indexDelta'] != {'added': [], 'missing': []}
                or item['indexRows'] != len(old['rows'])
                or item['rowsSha256'] != digest(sorted(old['rows']))
                or item['url'] != old['source']
                or item.get('pdfSha256') != old.get('sourceSha256')
                or item['revision'] != REVISIONS[key]
                or item['additionalBodyRows'] != EXTRA.get(key, [])):
            raise ValueError(f'Unreviewed {key} changes: {item["indexDelta"]}')
    if set(manual['protocols']['zpl']['bodyPages']) != {r[1] for r in legacy['protocols']['zpl']['rows']}:
        raise ValueError('Unmatched ZPL body references')
    if [r[:3] for r in manual['conflicts']] != [['zpl', 181, '~DV'], ['zpl', 318, '^PL']]:
        raise ValueError('Review changes to conflicting formats')
