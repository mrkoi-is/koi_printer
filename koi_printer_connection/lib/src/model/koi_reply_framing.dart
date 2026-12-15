/// State of the reply accumulated for one device command.
enum KoiReplyProgress {
  /// More bytes are needed.
  incomplete,

  /// The accumulated bytes form one complete reply.
  complete,

  /// The bytes cannot belong to this reply.
  invalid,
}

/// Specifies how the connection assembles a native command response.
///
/// The inspector receives an ephemeral, read-only view of the bytes buffered
/// for this request. It must classify the whole reply, including any trailing
/// bytes already received, and must not retain the view.
final class KoiReplyFraming {
  /// Configures a framing rule for a device command.
  KoiReplyFraming({
    required this.maxBytes,
    required this.inspect,
    this.waitForDeadline = false,
    this.verifiesIntegrity = true,
    bool? supportsSingleRead,
  }) : supportsSingleRead = supportsSingleRead ?? !waitForDeadline {
    if (maxBytes < 1) {
      throw ArgumentError.value(maxBytes, 'maxBytes', 'Must be positive');
    }
  }

  /// Creates a rule for replies of exactly [bytes] bytes.
  factory KoiReplyFraming.fixedLength(int bytes) => KoiReplyFraming(
    maxBytes: bytes,
    inspect: (reply) => reply.length > bytes
        ? KoiReplyProgress.invalid
        : reply.length == bytes
        ? KoiReplyProgress.complete
        : KoiReplyProgress.incomplete,
  );

  /// Collects raw reply bytes for the entire response timeout.
  ///
  /// Use this for firmware replies that have no terminal marker. The caller
  /// controls the response window and is responsible for interpreting the data.
  factory KoiReplyFraming.responseWindow({required int maxBytes}) =>
      KoiReplyFraming(
        maxBytes: maxBytes,
        verifiesIntegrity: false,
        waitForDeadline: true,
        inspect: (reply) => reply.isEmpty
            ? KoiReplyProgress.incomplete
            : KoiReplyProgress.complete,
      );

  /// False for a time window or ambiguous binary terminator.
  final bool verifiesIntegrity;

  /// Maximum bytes accepted for one response.
  final int maxBytes;

  /// Evaluates the current reply or prefix.
  final KoiReplyProgress Function(List<int>) inspect;

  /// Waits for the full timeout before interpreting the collected data.
  final bool waitForDeadline;

  /// Whether a complete response can be validated in one BLE characteristic
  /// read. Fixed-size status frames can do this even when stream transports
  /// wait for the deadline to catch trailing bytes.
  final bool supportsSingleRead;
}
