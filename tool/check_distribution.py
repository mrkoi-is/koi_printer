#!/usr/bin/env python3
"""Validate without publishing, then smoke-test copied pub payloads locally.

The local path/override smoke is intentionally distinct from hosted resolution.
"""
import hashlib
import json
import os
import re
import shutil
import subprocess
import tempfile
import time
from pathlib import Path

root = Path(__file__).resolve().parent.parent
output = root / 'docs/remediation/0.3.0/distribution'
output.mkdir(parents=True, exist_ok=True)
env = dict(os.environ, PUB_HOSTED_URL='https://pub.dev')
packages = ['koi_printer_command', 'koi_printer_connection', 'koi_printer', 'koi_printer_editor']
records = []


def run(name, command, cwd):
    start = time.time()
    log = output / (name + '.log')
    with log.open('w') as stream:
        result = subprocess.run(command, cwd=cwd, env=env, stdout=stream, stderr=subprocess.STDOUT)
    record = {'name': name, 'command': command, 'cwd': str(cwd), 'exitCode': result.returncode,
              'elapsedSeconds': round(time.time() - start, 3), 'log': str(log.relative_to(root))}
    records.append(record)
    (output / 'checks.json').write_text(json.dumps(records, indent=2) + '\n')
    print(name + ': exit=' + str(result.returncode), flush=True)
    return result.returncode, log.read_text()


def payload(log):
    stack, result = [], []
    for line in log.splitlines():
        match = re.fullmatch(r'((?:│   |    )*)[├└]── (.+?)(?: \((?:[<>]\s*)?\d+(?:\.\d+)? [KMGT]?B\))?', line)
        if not match:
            continue
        depth = len(match[1]) // 4
        name = match[2]
        # Pub appends a formatted size only for regular files.
        is_file = bool(re.search(r' \((?:[<>]\s*)?\d+(?:\.\d+)? [KMGT]?B\)$', line))
        if is_file:
            result.append('/'.join(stack[:depth] + [name]))
        else:
            stack = stack[:depth] + [name]
    return result


staging = Path(tempfile.mkdtemp(prefix='koi-distribution-'))
manifests = {}
for package in packages:
    _, log = run(package + '-dry-run', ['dart' if package == packages[0] else 'flutter', 'pub', 'publish', '--dry-run'], root / package)
    files = payload(log)
    if 'pubspec.yaml' not in files or 'LICENSE' not in files or not any(f.startswith('lib/') for f in files):
        raise SystemExit('Could not determine actual Pub payload for ' + package)
    hashes = {}
    for name in files:
        source = root / package / name
        if not source.is_file():
            raise SystemExit('Pub payload source missing: ' + str(source))
        hashes[name] = hashlib.sha256(source.read_bytes()).hexdigest()
        target = staging / 'packages' / package / name
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)
    manifests[package] = hashes
(output / 'payload-sha256.json').write_text(json.dumps(manifests, indent=2) + '\n')

hosted = staging / 'hosted_consumer'
hosted.mkdir()
(hosted / 'pubspec.yaml').write_text('''name: koi_hosted_distribution_probe
publish_to: none
environment:
  sdk: ^3.13.2
dependencies:
  flutter:
    sdk: flutter
  koi_printer_editor: 0.3.0
''')
hosted_exit, _ = run('hosted-consumer-resolution', ['flutter', 'pub', 'get'], hosted)

consumer = staging / 'local_payload_consumer'
(consumer / 'test').mkdir(parents=True)
(consumer / 'pubspec.yaml').write_text('''name: koi_local_payload_consumer
publish_to: none
environment:
  sdk: ^3.13.2
dependencies:
  flutter:
    sdk: flutter
''' + ''.join(f'  {p}:\n    path: ../packages/{p}\n' for p in packages) + '''dev_dependencies:
  flutter_test:
    sdk: flutter
dependency_overrides:
''' + ''.join(f'  {p}:\n    path: ../packages/{p}\n' for p in packages))
(consumer / 'test/public_api_test.dart').write_text('''import 'package:flutter_test/flutter_test.dart';
import 'package:koi_printer_command/koi_printer_command.dart' as command;
import 'package:koi_printer_connection/koi_printer_connection.dart' as connection;
import 'package:koi_printer/koi_printer.dart' as sdk;
import 'package:koi_printer_editor/koi_printer_editor.dart' as editor;

void main() {
  test('copied public packages preserve template-to-transport pipeline', () async {
    final manifest = sdk.KoiTemplateManifest(id: 'consumer', name: 'Consumer',
      document: const command.KoiTicketDocument(elements: [command.KoiTextElement(text: 'Hello {{name}}')]),
      schema: const [sdk.KoiTemplateField(key: 'name', label: 'Name')], mockData: const {'name': 'Alice'});
    final restored = sdk.KoiTemplateManifest.fromJsonString(manifest.toJsonString());
    final state = editor.EditorState()..loadManifest(restored);
    expect(state.manifest.document.toJson(), restored.document.toJson());
    final expanded = const sdk.KoiTemplateEngine().expand(restored.document, restored.mockData)..throwIfInvalid();
    final rendered = const command.KoiEscPosRenderer().render(expanded.document)..throwIfInvalid();
    expect(rendered.chunks, isNotEmpty);
    final adapter = MemoryAdapter();
    final queue = sdk.KoiPrintJobQueue(adapter: adapter);
    final result = await queue.submit(sdk.KoiPrintRequest(documents: [restored.document], data: restored.mockData));
    expect(result.status, 'transferred');
    expect(result.bytesSent, adapter.bytes.length);
    expect(adapter.bytes.join(','), contains('72,101,108,108,111,32,65,108,105,99,101'));
    await queue.close();
    state.dispose();
  });
}
class MemoryAdapter implements connection.KoiPrinterAdapter {
  final bytes = <int>[];
  @override int get sessionId => 1;
  @override bool get isReady => true;
  @override connection.KoiConnectionState get state => connection.KoiConnectionState.ready;
  @override connection.KoiConnectionType get connectionType => connection.KoiConnectionType.network;
  @override connection.KoiConnectionConfig? get config => null;
  @override connection.KoiConnectionPolicy get policy => const connection.KoiConnectionPolicy();
  @override Stream<connection.KoiConnectionState> get stateStream => const Stream.empty();
  @override Stream<connection.KoiPrinterHardwareState> get hardwareStateStream => const Stream.empty();
  @override Future<void> connect(connection.KoiConnectionConfig config) async {}
  @override Future<void> disconnect() async {}
  @override Future<void> dispose() async {}
  @override Future<void> sendChunks(List<List<int>> chunks) async {bytes.addAll(chunks.expand((c) => c));}
  @override Future<List<int>> sendAndReceive(List<int> bytes, {Duration timeout = const Duration(seconds: 2)}) async => [];
  @override Future<connection.KoiPrinterHardwareState> queryHardwareState() async => connection.KoiPrinterHardwareState.unsupported;
}
''')
local_exit, _ = run('local-payload-consumer-resolution', ['flutter', 'pub', 'get'], consumer)
if local_exit == 0:
    local_exit, _ = run('local-payload-consumer-test', ['flutter', 'test', '--reporter=expanded'], consumer)
summary = {'stagingDirectory': str(staging), 'hostedResolutionExit': hosted_exit,
           'localPayloadSmokeExit': local_exit,
           'scope': 'Exact files listed by Pub dry-run, copied outside repository; local path overrides are NOT hosted distribution validation.'}
(output / 'summary.json').write_text(json.dumps(summary, indent=2) + '\n')
if local_exit:
    raise SystemExit(local_exit)
