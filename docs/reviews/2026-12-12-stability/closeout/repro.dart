import 'dart:io';
import 'dart:isolate';

void main() async {
  final done = ReceivePort();
  final file = File('/dev/null');
  final worker = await Isolate.spawn(
    (int _) async {
      while (true) {
        final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        for (var i = 0; i < 100; i++) {
          file.openSync().closeSync();
        }
        await s.close();
      }
    },
    0,
    onExit: done.sendPort,
  );
  int ok = 0, errors = 0;
  final clock = Stopwatch()..start();
  while (clock.elapsed.inSeconds < 6) {
    try {
      Directory('/dev/fd').listSync(followLinks: false);
      ok++;
    } on FileSystemException catch (e) {
      if (errors++ == 0) print(e);
    }
  }
  worker.kill(priority: Isolate.immediate);
  await done.first;
  done.close();
  print('success=$ok errors=$errors');
}
