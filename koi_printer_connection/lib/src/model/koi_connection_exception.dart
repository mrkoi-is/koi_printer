/// Stable error categories exposed by the connection package.
enum KoiConnectionErrorCode {
  /// The caller supplied a malformed or incomplete configuration.
  invalidConfiguration,

  /// The platform denied a required permission.
  permissionDenied,

  /// Bluetooth is disabled or unavailable.
  bluetoothOff,

  /// The requested device could not be found.
  notFound,

  /// A Classic Bluetooth device has not been paired.
  notPaired,

  /// The requested service is unavailable.
  serviceNotFound,

  /// The requested characteristic is unavailable.
  characteristicNotFound,

  /// The operation exceeded its deadline.
  timeout,

  /// The link was closed while the operation was running.
  disconnected,

  /// The current platform or device cannot provide the capability.
  unsupported,

  /// A caller-initiated cancellation.
  cancelled,

  /// A transport-specific failure without a more precise category.
  transport,

  /// An unexpected failure.
  unknown,
}

/// Error thrown by a Koi connection adapter.
class KoiConnectionException implements Exception {
  /// Creates a typed connection error.
  const KoiConnectionException({
    required this.code,
    required this.operation,
    required this.message,
    this.retryable = false,
    this.cause,
    this.stackTrace,
  });

  /// Converts an arbitrary platform error to the stable Koi taxonomy.
  ///
  /// Adapters pass plugin errors through this helper so callers never need to
  /// depend on a transport plugin's exception classes.
  factory KoiConnectionException.from(
    Object error, {
    required String operation,
    KoiConnectionErrorCode fallbackCode = KoiConnectionErrorCode.transport,
    bool retryable = false,
    StackTrace? stackTrace,
  }) {
    if (error is KoiConnectionException) return error;

    final text = error.toString().toLowerCase();
    final code = _inferCode(text, fallbackCode);
    final inferredRetryable =
        retryable ||
        switch (code) {
          KoiConnectionErrorCode.timeout ||
          KoiConnectionErrorCode.notFound ||
          KoiConnectionErrorCode.disconnected ||
          KoiConnectionErrorCode.transport => true,
          _ => false,
        };

    return KoiConnectionException(
      code: code,
      operation: operation,
      message: error.toString(),
      retryable: inferredRetryable,
      cause: error,
      stackTrace: stackTrace,
    );
  }

  /// Stable category suitable for UI and retry decisions.
  final KoiConnectionErrorCode code;

  /// Operation that failed, such as `connect` or `write`.
  final String operation;

  /// Human-readable description of the failure.
  final String message;

  /// Whether retrying the same operation may succeed without user action.
  final bool retryable;

  /// Original plugin/platform exception, when available.
  final Object? cause;

  /// Original stack trace, when available.
  final StackTrace? stackTrace;

  @override
  String toString() {
    final suffix = cause == null ? '' : ' (cause: $cause)';
    return 'KoiConnectionException['
        '${code.name}] $operation: $message$suffix';
  }

  static KoiConnectionErrorCode _inferCode(
    String text,
    KoiConnectionErrorCode fallback,
  ) {
    if (text.contains('permission') ||
        text.contains('unauthorized') ||
        text.contains('notallowed') ||
        text.contains('not_allowed')) {
      return KoiConnectionErrorCode.permissionDenied;
    }
    if (text.contains('bluetoothnotenabled') ||
        text.contains('bluetooth_not_enabled') ||
        text.contains('bluetooth disabled') ||
        text.contains('bluetooth is turned off') ||
        text.contains('adapter is disabled') ||
        text.contains('adapteroff') ||
        text.contains('adapter_off')) {
      return KoiConnectionErrorCode.bluetoothOff;
    }
    if (text.contains('invalid') &&
        (text.contains('address') ||
            text.contains('uuid') ||
            text.contains('config') ||
            text.contains('argument'))) {
      return KoiConnectionErrorCode.invalidConfiguration;
    }
    if (text.contains('not paired') || text.contains('notpaired')) {
      return KoiConnectionErrorCode.notPaired;
    }
    if (text.contains('characteristic') && text.contains('not')) {
      return KoiConnectionErrorCode.characteristicNotFound;
    }
    if (text.contains('service') && text.contains('not')) {
      return KoiConnectionErrorCode.serviceNotFound;
    }
    if (text.contains('unsupported') ||
        text.contains('not supported') ||
        text.contains('notsupported')) {
      return KoiConnectionErrorCode.unsupported;
    }
    if (text.contains('cancel')) {
      return KoiConnectionErrorCode.cancelled;
    }
    if (text.contains('timeout') || text.contains('timed out')) {
      return KoiConnectionErrorCode.timeout;
    }
    if (text.contains('disconnected') || text.contains('closed')) {
      return KoiConnectionErrorCode.disconnected;
    }
    if (text.contains('not found') || text.contains('device_not_found')) {
      return KoiConnectionErrorCode.notFound;
    }
    return fallback;
  }
}
