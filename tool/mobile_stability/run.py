"""Build one native example in a clean source copy; verify it in a disposable simulator."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[2]
SDK = (ROOT / '.fvm/flutter_sdk').resolve()
FLUTTER = SDK / 'bin/flutter'
ANDROID = Path(os.environ.get('ANDROID_HOME', Path.home() / 'Library/Android/sdk'))
TARGET = 'tool/mobile_receiver.dart'
EXAMPLE = Path('koi_printer/example')


def snapshot(work, out):
    files = subprocess.check_output([
        'git', 'ls-files', '-z', '-co', '--exclude-standard', '--',
        '.fvmrc', 'pubspec.yaml', 'pubspec.lock', 'koi_printer*/pubspec.yaml',
        'koi_printer*/lib/*', 'koi_printer*/assets/*',
        'koi_printer/example/android/*', 'koi_printer/example/ios/*',
        'koi_printer/example/analysis_options.yaml', 'koi_printer/example/tool/*', 'tool/mobile_stability/*'
    ], cwd=ROOT).decode().strip('\0').split('\0')
    for extra in ('gradlew', 'gradle/wrapper/gradle-wrapper.jar'):
        path = EXAMPLE / 'android' / extra
        files.append(str(path))
    hashes = {}
    for name in sorted(set(files)):
        src = ROOT / name
        if not src.is_file():
            if Path(name).name not in ('gradlew', 'gradle-wrapper.jar'):
                continue
            src = SDK / 'bin/cache/artifacts/gradle_wrapper' / Path(name).relative_to(EXAMPLE / 'android')
        dest = work / name
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, dest)
        hashes[name] = hashlib.sha256(dest.read_bytes()).hexdigest()
    (out / 'sources.json').write_text(json.dumps(hashes, indent=2) + '\n')
    shutil.copy2(SDK / 'bin/cache/flutter.version.json', out / 'flutter.json')
    for name, args in [('revision', ['rev-parse', 'HEAD']), ('status', ['status', '--short'])]:
        (out / f'{name}.txt').write_bytes(subprocess.check_output(['git', *args], cwd=ROOT))


class Runner:
    def __init__(self, work, out):
        self.work = work
        self.example = work / EXAMPLE
        self.out = out
        # Xcode build phases may echo inherited environment variables.
        inherited = {
            'HOME', 'USER', 'LOGNAME', 'LANG', 'LC_ALL', 'TMPDIR', 'SHELL',
            'JAVA_HOME', 'PUB_CACHE', 'GRADLE_USER_HOME', 'ANDROID_HOME',
            'ANDROID_SDK_ROOT', 'DEVELOPER_DIR', 'FLUTTER_ROOT',
        }
        self.env = {k: os.environ[k] for k in inherited if k in os.environ}
        self.env.update(FLUTTER_NO_ANALYTICS='true', CI='true',
                        PATH=f"{SDK / 'bin'}:{ANDROID / 'platform-tools'}:{os.environ['PATH']}")

    def run(self, log, *cmd, cwd=None, stdin=None, timeout=600, check=True):
        cmd = list(map(str, cmd))
        with (self.out / f'{log}.log').open('ab') as dest:
            dest.write(('$ ' + ' '.join(cmd) + '\n').encode())
            dest.flush()
            result = subprocess.run(cmd, cwd=cwd or self.example, env=self.env, timeout=timeout,
                                    input=stdin, stdout=dest, stderr=subprocess.STDOUT)
            dest.write(f'\nexit={result.returncode}\n'.encode())
        if check:
            result.check_returncode()
        return result.returncode

    def build(self, platform):
        snapshot(self.work, self.out)
        self.run('pub', FLUTTER, 'pub', 'get', '--offline', '--enforce-lockfile')
        # The sqlite3 build hook verifies the full SHA-256 before reusing any
        # binary. A new work directory otherwise triggers another download.
        cache = Path(os.environ.get('KOI_MOBILE_SQLITE_CACHE', self.out.parent / '.native-cache'))
        native = self.work / '.dart_tool/hooks_runner/shared/sqlite3/build'
        for lib in cache.glob('download-*/libsqlite3.*'):
            digest = hashlib.sha256(lib.read_bytes()).hexdigest()
            if lib.parent.name == 'download-' + digest[:8]:
                dest = native / lib.parent.name / lib.name
                dest.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(lib, dest)
                with (self.out / 'cached-inputs.sha256').open('a') as inputs:
                    print(digest, lib.name, file=inputs)
        self.run('analysis', SDK / 'bin/dart', 'analyze', TARGET)
        if platform == 'android':
            project = self.example / 'android'
            (project / 'local.properties').write_text(
                f'sdk.dir={ANDROID}\nflutter.sdk={SDK}\nflutter.buildMode=debug\n'
                'flutter.versionName=1.0.0\nflutter.versionCode=1\n')
            self.run('build', './gradlew', '--offline', '--max-workers=1', '--no-daemon',
                     '-Dorg.gradle.jvmargs=-Xmx1536m -XX:MaxMetaspaceSize=640m -XX:ActiveProcessorCount=2',
                     '-Pkotlin.compiler.execution.strategy=in-process', '-Ptarget-platform=android-arm64',
                     f'-Ptarget={self.example / TARGET}',
                     f'-Pandroid.aapt2FromMavenOverride={ANDROID}/build-tools/37.0.0/aapt2',
                     'app:assembleDebug', cwd=project)
            return self.example / 'build/app/outputs/flutter-apk/app-debug.apk'
        self.run('configure', 'xcrun', 'xcodebuild', '-version')
        self.run('configure', FLUTTER, 'build', 'ios', '--simulator', '--debug',
                 '--config-only', '--no-pub', '--target', TARGET)
        self.run('build', 'xcrun', 'xcodebuild', '-workspace', 'Runner.xcworkspace',
                 '-scheme', 'Runner', '-configuration', 'Debug', '-sdk', 'iphonesimulator', '-hideShellScriptEnvironment',
                 '-destination', 'generic/platform=iOS Simulator', '-jobs', '1',
                 '-derivedDataPath', self.work / 'DerivedData',
                 'ARCHS=arm64', 'SWIFT_COMPILATION_MODE=singlefile', 'CODE_SIGNING_ALLOWED=NO',
                 'build', cwd=self.example / 'ios')
        return self.work / 'DerivedData/Build/Products/Debug-iphonesimulator/Runner.app'

    def verify(self, platform, device):
        driver = self.work / 'tool/mobile_stability/verify.mjs'
        (self.out / 'driver.sha256').write_text(hashlib.sha256(driver.read_bytes()).hexdigest() + '\n')
        self.run('runtime', 'node', '--version')
        self.run('runtime', 'node', driver, platform, device, self.out, timeout=480)

    def android(self, apk):
        import socket
        import zipfile
        with zipfile.ZipFile(apk) as app:
            library = app.read('lib/arm64-v8a/libsqlite3.so')
            manifest = json.loads(app.read('assets/flutter_assets/NativeAssetsManifest.json'))
        (self.out / 'binary.json').write_text(json.dumps({
            'apk': hashlib.sha256(apk.read_bytes()).hexdigest(),
            'artifacts': json.loads((apk.parents[1] / 'apk/debug/output-metadata.json').read_text()),
            'nativeAssets': manifest,
            'lib/arm64-v8a/libsqlite3.so': hashlib.sha256(library).hexdigest(),
        }, indent=2) + '\n')
        self.run('avd', ANDROID / 'emulator/emulator', '-version')
        with tempfile.TemporaryDirectory(prefix='koi-avd-', dir='/tmp') as home:
            self.env['ANDROID_AVD_HOME'] = home
            name = 'koi_receipts_' + str(os.getpid())
            self.run('avd', ANDROID / 'cmdline-tools/latest/bin/avdmanager',
                     'create', 'avd', '-n', name, '-p', Path(home) / 'device',
                     '-k', 'system-images;android-35;google_apis;arm64-v8a', stdin=b'no\n')
            for port in range(5582, 5553, -2):
                try:
                    with socket.socket() as a, socket.socket() as b:
                        a.bind(('127.0.0.1', port))
                        b.bind(('127.0.0.1', port + 1))
                    break
                except OSError:
                    continue
            else:
                raise RuntimeError('No free emulator port pair')
            serial = f'emulator-{port}'
            adb = ['adb', '-s', serial]
            with (self.out / 'emulator.log').open('w') as log:
                command = [
                    ANDROID / 'emulator/emulator', '-avd', name, '-port', str(port),
                    '-no-window', '-no-audio', '-no-boot-anim', '-no-snapshot',
                    '-memory', '1536', '-cores', '2', '-gpu', 'swiftshader_indirect',
                ]
                print('$', *command, file=log, flush=True)
                emulator = subprocess.Popen(command, stdout=log, stderr=subprocess.STDOUT, env=self.env)
                ours = False
                try:
                    for _ in range(180):
                        if emulator.poll() is not None:
                            raise RuntimeError('Emulator stopped before boot')
                        ready = subprocess.run([*adb, 'shell', 'getprop', 'sys.boot_completed'],
                                               capture_output=True, env=self.env, timeout=15)
                        if ready.stdout.strip() == b'1':
                            break
                        time.sleep(2)
                    else:
                        raise RuntimeError('Emulator did not boot')
                    ours = subprocess.check_output([*adb, 'emu', 'avd', 'name'],
                                                   env=self.env, timeout=10).decode().splitlines()[0] == name
                    if not ours:
                        raise RuntimeError('Unexpected emulator')
                    self.run('install', *adb, 'shell', 'getprop', 'ro.build.fingerprint')
                    self.run('install', *adb, 'install', apk)
                    self.verify('android', serial)
                finally:
                    if ours and emulator.poll() is None:
                        try:
                            self.run('logcat', *adb, 'logcat', '-d', '-t', '1200', check=False, timeout=15)
                            self.run('shutdown', *adb, 'emu', 'kill', check=False, timeout=10)
                        except subprocess.TimeoutExpired:
                            emulator.terminate()
                    if not ours:
                        emulator.terminate()
                    try:
                        emulator.wait(timeout=20)
                    except subprocess.TimeoutExpired:
                        emulator.kill()
                        emulator.wait(timeout=10)

    def ios(self, app):
        import plistlib
        info = plistlib.loads((app / 'Info.plist').read_bytes())
        binary = {key: info[key] for key in ('CFBundleIdentifier', 'CFBundleShortVersionString', 'CFBundleVersion')}
        assets = app / 'Frameworks/App.framework/flutter_assets/NativeAssetsManifest.json'
        binary['nativeAssets'] = json.loads(assets.read_bytes())
        for name in ('Runner', 'Frameworks/sqlite3.framework/sqlite3'):
            binary[name] = hashlib.sha256((app / name).read_bytes()).hexdigest()
        (self.out / 'binary.json').write_text(json.dumps(binary, indent=2) + '\n')
        sim = ['xcrun', 'simctl']
        device = subprocess.check_output([*sim, 'create', 'KoiReceipts-' + str(os.getpid()),
                                          'com.apple.CoreSimulator.SimDeviceType.iPhone-17e',
                                          'com.apple.CoreSimulator.SimRuntime.iOS-26-5'], env=self.env,
                                         timeout=60).decode().strip()
        try:
            self.run('install', *sim, 'bootstatus', device, '-b', timeout=240)
            self.run('install', *sim, 'install', device, app)
            self.verify('ios', device)
        finally:
            try:
                self.run('shutdown', *sim, 'shutdown', device, check=False, timeout=60)
            finally:
                self.run('shutdown', *sim, 'delete', device, timeout=60)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('platform', choices=['android', 'ios'])
    parser.add_argument('output', type=Path, help='new evidence directory')
    args = parser.parse_args()
    out = args.output.resolve()
    out.mkdir(parents=True)
    with tempfile.TemporaryDirectory(prefix='koi-mobile-', dir='/tmp') as work:
        runner = Runner(Path(work).resolve(), out)
        app = runner.build(args.platform)
        if args.platform == 'android':
            runner.android(app)
        else:
            runner.ios(app)


if __name__ == '__main__':
    main()
