import 'dart:js_interop';

@JS('navigator.locks')
external _LockManager? get _locks;

extension type _LockManager(JSObject _) implements JSObject {
  external JSPromise<JSAny?> request(String name, JSFunction callback);
}

/// Serialize pending-job storage across tabs on the same origin.
Future<T> withRemotePrintLock<T>(Future<T> Function() action) async {
  final locks = _locks;
  // Plain HTTP on a LAN may lack Web Locks. Still refresh the cached ID.
  if (locks == null) return action();

  late Future<T> result;
  JSPromise<JSAny?> run(JSObject _) {
    result = action();
    // Hold the lock until storage settles. Return the original Dart future
    // below so callers see the original error instead of a wrapped JS error.
    return result.then<JSAny?>((_) => null, onError: (Object _) => null).toJS;
  }

  await locks.request('koi_v2_pending_remote_job', run.toJS).toDart;
  return result;
}
