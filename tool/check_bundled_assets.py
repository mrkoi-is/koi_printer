#!/usr/bin/env python3
"""Verify the inspected font in real Pub/Web outputs and measure its footprint.

Run after tool/check_distribution.py and the editor Web build. This does not
measure browser first paint or infer which CanvasKit variant a browser fetches.
"""
import gzip
import hashlib
import json
import re
import struct
from pathlib import Path

root = Path(__file__).resolve().parent.parent
package = root / 'koi_printer_editor'
fonts = package / 'assets/fonts'
output = root / 'docs/remediation/0.3.0/font-review'
web = package / 'build/web'
proof = json.loads((fonts / 'PROVENANCE.json').read_text())
font = fonts / proof['font']
data = font.read_bytes()
assert hashlib.sha256(data).hexdigest() == proof['sha256']
assert len(data) == proof['bytes']
license_bytes = (fonts / 'OFL.txt').read_bytes()
assert hashlib.sha256(license_bytes).hexdigest() == proof['licenseSha256']
notice = b'Sarasa Mono SC\n\n' + license_bytes
assert (fonts / 'NOTICES').read_bytes() == notice

tables = {}
for index in range(struct.unpack_from('>H', data, 4)[0]):
    tag, _, offset, length = struct.unpack_from('>4sIII', data, 12 + 16 * index)
    tables[tag.decode()] = (offset, length)
offset, _ = tables['name']
_, count, strings = struct.unpack_from('>HHH', data, offset)
names = []
for index in range(count):
    platform, encoding, language, name_id, length, start = struct.unpack_from(
        '>HHHHHH', data, offset + 6 + 12 * index)
    value = data[offset + strings + start:offset + strings + start + length]
    names.append({'id': name_id, 'platform': platform, 'encoding': encoding,
                  'language': language,
                  'value': value.decode('utf-16-be' if platform in [0, 3] else 'mac_roman')})
assert any(n['id'] == 1 and n['value'] == proof['family'] for n in names)
assert any(n['id'] == 5 and n['value'].startswith('Version ' + proof['version'] + ';') for n in names)

distribution = root / 'docs/remediation/0.3.0/distribution'
payload = json.loads((distribution / 'payload-sha256.json').read_text())['koi_printer_editor']
for relative in ['assets/fonts/' + proof['font'], 'assets/fonts/OFL.txt',
                 'assets/fonts/NOTICES', 'assets/fonts/PROVENANCE.json']:
    assert relative in payload, 'Missing from actual Pub file list: ' + relative
    assert hashlib.sha256((package / relative).read_bytes()).hexdigest() == payload[relative]
payload_bytes = sum((package / p).stat().st_size for p in payload)
pub_log = (distribution / 'koi_printer_editor-dry-run.log').read_text()
compressed_pub = re.search(r'Total compressed archive size: (.+)\.', pub_log).group(1)

web_files = [p for p in web.rglob('*') if p.is_file()]
web_fonts = [p for p in web_files if p.name == proof['font']]
assert len(web_fonts) == 1, 'Unexpected duplicate or missing font in Web output'
assert web_fonts[0].read_bytes() == data
web_ofl = [p for p in web_files if p.name == 'OFL.txt']
assert len(web_ofl) == 1 and web_ofl[0].read_bytes() == license_bytes
notices = (web / 'assets/NOTICES').read_bytes()
if notices[:2] == b'\x1f\x8b':
    notices = gzip.decompress(notices)
assert notice in notices, 'Font component heading and full OFL missing from Web NOTICES'
font_manifest = json.loads((web / 'assets/FontManifest.json').read_text())
cupertino = next(f for f in font_manifest if f['family'] == 'packages/cupertino_icons/CupertinoIcons')
cupertino_files = [web / 'assets' / f['asset'] for f in cupertino['fonts']]
assert all(p.is_file() and p.stat().st_size > 0 for p in cupertino_files)
build_log = (root / 'docs/remediation/0.3.0/evidence/editor-web-build.log').read_text()
assert 'Expected to find fonts' not in build_log, 'Web build still has unresolved font resources'
assert 'Built build/web' in build_log

gzip_bytes = len(gzip.compress(data, compresslevel=9, mtime=0))
web_bytes = sum(p.stat().st_size for p in web_files)
metadata = {'fontSha256': proof['sha256'], 'names': names,
            'glyphCount': struct.unpack_from('>H', data, tables['maxp'][0] + 4)[0],
            'os2FsType': struct.unpack_from('>H', data, tables['OS/2'][0] + 8)[0],
            'embeddedLicenseNameIds': [n['id'] for n in names if n['id'] in [13, 14]]}
result = {
    'fontBytes': len(data), 'fontMiB': round(len(data) / 1024**2, 4),
    'fontGzipLevel9Bytes': gzip_bytes,
    'pubPayloadUncompressedBytes': payload_bytes,
    'fontPercentOfUncompressedPubPayload': round(100 * len(data) / payload_bytes, 4),
    'pubDryRunCompressedArchiveRounded': compressed_pub,
    'webDirectoryBytesAllVariants': web_bytes,
    'fontPercentOfEntireWebDirectory': round(100 * len(data) / web_bytes, 4),
    'webFontCopies': len(web_fonts), 'webFullOflAndAttributionVerified': True,
    'cupertinoWebFonts': {str(p.relative_to(web)): p.stat().st_size for p in cupertino_files},
    'webMissingFontWarning': False, 'browserVisualVerification': 'not performed',
    'transferSecondsFontOnlyIdeal': {
        str(mbps) + 'Mbps': {'raw': round(len(data) * 8 / (mbps * 10**6), 3),
                            'gzipLevel9IfServed': round(gzip_bytes * 8 / (mbps * 10**6), 3)}
        for mbps in [10, 50, 100]},
    'measurementLimits': 'Pub payload is exact uncompressed files; Pub compressed size is rounded tool output. '
                         'Web total includes alternative engines, not a startup request budget. '
                         'Gzip is an offline estimate, not a server configuration. Transfer estimates exclude '
                         'connection overhead, cache, JS/Wasm, font parsing and first-frame latency.',
}
output.mkdir(exist_ok=True)
(output / 'metadata.json').write_text(json.dumps(metadata, ensure_ascii=False, indent=2) + '\n')
(output / 'footprint.json').write_text(json.dumps(result, ensure_ascii=False, indent=2) + '\n')
(output / 'web-sha256.json').write_text(json.dumps({str(p.relative_to(web)): hashlib.sha256(p.read_bytes()).hexdigest()
                                                 for p in sorted(web_files)}, indent=2) + '\n')
print(json.dumps(result, ensure_ascii=False, indent=2))
