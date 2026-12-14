"""Rebuild the independent Zebra SGD operation table from the pinned PDF text.

Use PDFKit page.string in page order with a "--- PAGE n ---" line per page.
Do not read SDK source or derive expectations from the registered commands.
"""
import argparse
import hashlib
import html
import json
from pathlib import Path
import re

GUIDE_SHA256 = 'b1f83b0822f176bb20b7cfe14a37ea33fb552c3d6bcf05da1b4c2704ad3aaa0c'
WEB_NAMES_SHA256 = 'fd3b4ed4d2a18717a542e325cbc7ca7e79cc313703010d1f513d07b34e957435'
FIRST, LAST = 613, 1564
OUTPUT = Path(__file__).resolve().parents[1] / 'docs/reviews/protocol-conformance/sgd-operations.json'

# Wire names from the syntax paragraphs that differ from the corresponding
# heading. Keep these overrides local to the page to catch future guide drift.
WIRE = {
    634: 'alerts.tracked_settings.zbi_notified',
    646: 'capture.count',
    721: 'device.job_log.total_jobs',
    734: 'device.mcu_io_expand.rev',
    778: 'device.serial_numbers.ethernet_option_board_date',
    902: 'mqtt.conn[1|2].retry_intreval_random_max',
    1000: 'sensor.front_bar.paper_out_threshold',
    1006: 'sensor.front_gap.paper_out_threshold',
    1061: 'usb.mirror.success_time.fm',
    1107: 'device.allow_non_display_numeric_comparison',
    1167: 'interface.network.server_address',
    1359: 'weblink.ip.conn[1|2].test.location',
    1362: 'weblink.ip.conn[1|2].retry_interval_random_max',
    1363: 'weblink.ip.conn[1|2].test.test_on',
    1416: 'wlan.encryption_key[1|2|3|4]',
    1509: 'wlan.transition_disable_clear',
}
READ_ALIAS = {1094: 'relative_darkness', 1521: 'wep.key_format'}
# The target of the printed command is different from the heading. Do not
# synthesize a write to a different setting on the basis of the title alone.
CONFLICTS = {
    791: ('setvar', 'device.pause'),
    1058: ('setvar', 'usb.mirror.appl_path'),
    1486: ('getvar', 'wlan.country_code'),
    1527: ('getvar', 'rfid.adaptive_sweep'),
}
# These sections have a truncated prefix or the wrong verb in the sample.
# Keep them visible for review even though the section specifies the action.
REVIEW = {624, 633, 634, 672, 791, 822, 903, 1045, 1151, 1210, 1265, 1367,
          1393, 1395, 1407, 1552, 1553, 1558, 1559}


def headings(pages):
    for page in range(FIRST, LAST + 1):
        lines = pages[page]
        index = 0
        while index < len(lines):
            start = index
            # PDFKit often splits underscores and indexed placeholders.
            while index < len(lines) and re.fullmatch(r'[a-z0-9_.|\[\]-]+', lines[index]):
                index += 1
            name = ''.join(lines[start:index])
            if (re.fullmatch(r'[a-z][a-z0-9_]*\.[a-z0-9_.|\[\]-]+', name)
                    and not name.endswith(('.', '_'))
                    and not (start and name in {'privkey.nrd', 'bluetooth.bluetooth'})):
                yield page, name, start, index
            index += 1


def sections(text):
    parts = re.split(r'(?m)^--- PAGE (\d+) ---\n', text)
    pages = {int(key): value.splitlines()[1:-1] for key, value in zip(parts[1::2], parts[2::2])}
    found = list(headings(pages))
    if len(found) != 901 or len({h[1] for h in found}) != len(found):
        raise ValueError('Unexpected PDF headings, inspect the extraction')
    end = [(LAST + 1, '', 0, 0)]
    for (page, name, _, start), (stop, _, finish, _) in zip(found, found[1:] + end):
        lines = []
        for key in range(page, min(LAST, stop) + 1):
            lines.extend(pages[key][start if key == page else 0:finish if key == stop else None])
        yield page, name, '\n'.join(lines)


def expand(name):
    group = re.search(r'\[([0-9|]+)\]', name)
    if not group:
        return [name]
    return [name.replace(group[0], choice) for choice in group[1].split('|')]


# A command with no quoted argument and a command with "" differ on the wire.
NO_ARGUMENT = {
    (744, 'do'), (823, 'setvar'), (893, 'do'), (896, 'setvar'),
    (1055, 'do'), (1110, 'do'), (1550, 'setvar'), (1557, 'setvar'),
}
# Hand-derived values for placeholders, unquoted defaults, model-specific
# choices, and examples that intentionally show an invalid input.
VECTORS = {
    618: ['printer.example', 'printer.example user pass'],
    621: ['printer.example'],
    626: ['http://printer.example:3128/'],
    628: ['TCP,192.0.2.1,9100'],
    630: ['', 'media.speed,print.tone'],
    634: ['', 'media.speed,print.tone'],
    685: ['^MN', '^PR', '~HI', 'comm.baud', 'device.reset'],
    686: [''],
    791: ['now'],  # Zebra support 000034877 supersedes the device.pause example.
    795: ['my_var:CHOICES:a,b,c,d,e'],
    811: ['Z:INDEX.WML'],
    865: ['on', 'off', 'enabled', 'disabled'],
    895: ['0', '10000'],
    903: ['mqtts://broker.example:65412', 'mqtts://192.0.2.1/topic'],
    1045: ['fill', 'up', 'down'],
    1078: ['abc123'],
    1089: ['5E'],
    1119: ['1', '2', '3'],
    1173: ['test'],
    1259: ['Printer123'],
    1262: ['printer.example'],
    1264: ['printer.example'],
    1265: ['https://printer.example/proxy'],
    1298: ['ftp', 'sftp'],
    1371: ['printer.example user pass'],
    1374: ['on', 'off'],
    1407: ['none', '5', '2.4'],
    1416: ['0123456789', '0123456789abcdef0123456789'],
    1520: ['0' * 64],
}
# Invalid placeholders or return-only values in the Default/Values blocks.
READ_ONLY_VALUES = {
    668: 'disabled', 720: 'network_card', 793: '', 794: '',
    839: 'Please Run Test', 1047: 'on', 1076: 'none', 1094: '', 1313: ' ', 1378: '',
}
PLACEHOLDER = re.compile(
    r'value[s0-9]*|parameter|command|n|filename|file\.ext|path|data|address|ip_address|'
    r'setting|x+|xxxx\.ext|format|url|name:type:.*|time|language|.*<.*>.*|\[.*\].*', re.I)
COMMAND = re.compile(r'^(?:!\s*)?U1\s+(?:setvar|do)\s+"([^"]+)"\s*"([^"\r\n]*)"\s*$', re.I | re.M)
SAMPLE = re.compile(r'^(?:Default|Values)\n(?:• )?"([^"\r\n]*)"', re.I | re.M)
VALUE_BLOCK = re.compile(
    r'^Values\n(.*?)(?=^(?:Default|Setvar|Do|Getvar|Example)\b|\Z)', re.I | re.M | re.S)


def samples(page, verb, name, body):
    if verb == 'getvar' or (page, verb) in NO_ARGUMENT:
        return [None]
    if name == 'ip.hostname':
        return ['test-printer']
    if page in VECTORS:
        return VECTORS[page]
    body = body.replace('“', '"').replace('”', '"')
    values = [value for target, value in COMMAND.findall(body)
              if target == name and not PLACEHOLDER.fullmatch(value)]
    values.extend(SAMPLE.findall(body))
    if page != 839:  # The quoted list there contains test results, not arguments.
        for block in VALUE_BLOCK.findall(body):
            values.extend(re.findall(r'^• "([^"\r\n]*)"', block, re.M))
    unique = [v for v in dict.fromkeys(values)
              if v != READ_ONLY_VALUES.get(page)]
    if not unique:
        raise ValueError(f'No independent input for page {page} {verb} {name}')
    return unique


def inventory(text):
    for page, name, body in sections(text):
        verbs = set(re.findall(r'(?im)^(getvar|setvar|do)$', body.lower()))
        if page == 631:  # A second wire syntax without a separate Do heading.
            if '! U1 do "alerts.tracked_settings.max_log_entries"' not in body:
                raise ValueError('Missing explicit Do syntax on page 631')
            verbs.add('do')
        if not verbs:
            raise ValueError(f'No operations on page {page} {name}')
        for verb in ('getvar', 'setvar', 'do'):
            if verb not in verbs:
                continue
            wire = WIRE.get(page, name)
            if verb == 'getvar':
                wire = READ_ALIAS.get(page, wire)
            status = 'review' if page in REVIEW else 'syntax'
            if page in CONFLICTS and CONFLICTS[page][0] == verb:
                target = CONFLICTS[page][1]
                if f'{verb} "{target}"' not in body.lower():
                    raise ValueError(f'Conflict on page {page} must be rechecked')
                status = 'conflict'
            for variable in expand(wire):
                inputs = [] if status == 'conflict' else samples(page, verb, variable, body)
                yield page, verb, variable, status, inputs


def check_web(text, page):
    # Hash normalized names only. The HTML shell contains volatile timestamps.
    parents = {'c-sgd-printer-commands', 'r-sgd-wireless-sgd-wireless-commands',
               'c-sgd-rfid-commands-'}
    links = re.findall(r'<li><a href="([^"]+)">([^<]+)</a>', html.unescape(page))
    web_names = {title.strip() for url, title in links
                 if '/' in url and url.rsplit('/', 2)[-2] in parents
                 and re.fullmatch(r'[a-z][a-z0-9_]*\.[a-z0-9_.|\[\]-]+', title.strip())}
    digest = hashlib.sha256(('\n'.join(sorted(web_names)) + '\n').encode()).hexdigest()
    if digest != WEB_NAMES_SHA256:
        raise ValueError('Online directory changed. Reconcile the named sections first.')
    pdf_names = {name for _, name, _ in sections(text)}
    print('Web only:', sorted(web_names - pdf_names))
    print('PDF only:', sorted(pdf_names - web_names))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('pdf', type=Path)
    parser.add_argument('text', type=Path)
    parser.add_argument('--html', type=Path, help='Also compare the Zebra HTML directory')
    parser.add_argument('--write', action='store_true')
    args = parser.parse_args()
    if hashlib.sha256(args.pdf.read_bytes()).hexdigest() != GUIDE_SHA256:
        raise ValueError('Guide changed. Review version, page range, overrides and syntax first.')
    text = args.text.read_text()
    if args.html:
        check_web(text, args.html.read_text())
    rows = list(inventory(text))
    if len({(v, n) for _, v, n, _, _ in rows}) != len(rows):
        raise ValueError('Duplicate expanded operation')
    result = '[\n  ' + ',\n  '.join(json.dumps(row) for row in rows) + '\n]\n'
    if args.write:
        OUTPUT.write_text(result)
    elif OUTPUT.read_text() != result:
        raise ValueError('Operation inventory differs from the frozen guide')
    print(f'{len(rows)} operations, {sum(r[3]=="conflict" for r in rows)} conflicting targets')


if __name__ == '__main__':
    main()
