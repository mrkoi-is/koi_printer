// Native dialogs already share the isolate's RemotePrintHistory queue.
Future<T> withRemotePrintLock<T>(Future<T> Function() action) => action();
