"""Rebuild traceable, conservative joins. A product name never grants a verb."""
from collections import Counter
import csv
from datetime import date
from itertools import product
from pathlib import Path
from urllib.parse import urlparse

HERE = Path(__file__).resolve().parent
C = HERE.parent


def rows(source):
    with source.open(newline='') as stream:
        yield from csv.DictReader(stream, delimiter='\t')


def require(value, why):
    if not value:
        raise ValueError(why)


def tsc():
    manuals = {}
    for r in rows(C/'third/tsc.tsv'):
        for model in r['机型'].split(','):
            manuals.setdefault(model.strip(), []).append((r['PDF页'], r['行'], r['固件族']))
    old = {(r['model'], r['version'], r['listingDate']) for r in rows(C/'eighth/tsc-downloads.tsv')}
    listings = list(rows(HERE/'tsc.tsv'))
    require(len(listings) == len({r['listing'] for r in listings}) == 41, 'listings')
    yield ['listing', 'model', 'firmware', 'relation', 'manual', 'prior', 'menulock', 'export', 'response']
    for r in listings:
        name, build = r['listing'], r['version']
        sites = r['sources'].split('|')
        require(len(sites) == len(set(sites)) and all(
            urlparse(u).hostname.endswith('.tscprinters.com') for u in sites), name)
        require(date.fromisoformat(r['date']) <= date(2026, 12, 14), name)
        for model in r['related'].split(', '):
            match = manuals.get(model, [])
            where = ','.join(':'.join(item) for item in match)
            if name == 'TDP-244CE':
                relation = 'conflict'
            elif name == 'TTP-244M Pro':
                relation = 'alias?'
            elif 'module)' in name:
                relation = 'option'
            elif not match:
                relation = 'unmatched'
            elif len(match) != 1 or build[0] != match[0][-1]:
                relation = 'family?'
            elif model == name or model in name.split('/'):
                relation = 'exact'
            else:
                relation = 'related'
            previous = (model, build, r['date']) in old
            unknown, blocked = 'unknownFirmware', 'unsupportedFirmware'
            # The following are checkTarget expectations for a supplied
            # binding only. They do not assert installation on this SKU.
            verified = build == 'A2.17_EZD' and name == 'MB240 Series'
            if verified:
                require(where == '17:11:A' and model in {'MB240','MB240T','MB340','MB340T'}, model)
            if verified or build == 'A2.18 EZD':
                menu = 'ok'
                export = blocked if verified else 'ok'
            elif build in {'A2.11 EZD', 'A2.12 EZD'}:
                menu = export = blocked
            elif build == 'A1.87 EZ':
                # p.50 specifies A2.18 without EZD. p.321 requires EZD explicitly.
                menu, export = unknown, blocked
            else:
                menu = export = unknown
            yield [name, model, build, relation, where or '-', str(int(previous)),
                   menu, export, blocked if build == 'V7.08 EZ' else unknown]


def zebra():
    known = {(r['型号'], r['固件']) for r in rows(C/'third/link-os.tsv')}
    candidates = list(rows(HERE/'link-os.tsv'))
    require(Counter(r['release'] for r in candidates) == {'7.4':25,'7.6':30}, 'Link-OS')
    require(len({(r['model'],r['build']) for r in candidates}) == 55, 'duplicates')
    yield ['model','build','release','olderBranch','protocol','framing','setvar device.unpause']
    for r in candidates:
        model, build = r['model'], r['build']
        branch = build.split('.')[0]
        require((model, build) not in known, model)
        suffix, host = {'7.4':('.21.39Z','manuals.plus'),'7.6':('.21.47Z','pulse.soti.net')}[r['release']]
        require(build.endswith(suffix) and urlparse(r['source']).hostname == host, r)
        older = any(m==model and v.split('.')[0]==branch for m,v in known)
        for p,f in product(['zpl','cpcl'], ['crLf','space','batch']):
            yield [model,build,r['release'],str(int(older)),p,f,'unverified']


def render(out):
    for filename, source in [('targets',tsc()),('disputes',zebra())]:
        header, *data = source
        with (out/(filename+'.tsv')).open('w', newline='') as stream:
            csv.writer(stream, delimiter='\t', lineterminator='\n').writerows([header,*data])
        print(filename,len(data),dict(Counter(r[3] for r in data)))
        if filename == 'targets':
            print('overlap',sum(int(r[5]) for r in data),'related SKUs',len({r[1] for r in data}))


if __name__ == '__main__':
    import sys
    render(Path(sys.argv[1]))
