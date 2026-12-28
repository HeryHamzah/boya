/// Capture state of an HTTP request or response body.
///
/// A `null` body on an HTTP event represents a request or response with no
/// body; there is intentionally no `none` enum value.
enum BoyaBodyStatus {
  /// Metadata has been recorded while a large body is processed asynchronously.
  pending,

  /// The body was captured and redacted (possibly truncated to the body limit).
  captured,

  /// The body was bypassed because it is binary or streaming content.
  skippedBinary,

  /// The body could not be normalized or processed for capture.
  failed,
}

/// Immutable representation of a captured, pending, skipped, or failed HTTP body.
final class BoyaPayload {
  const BoyaPayload._({
    required this.status,
    required this.capturedByteLength,
    this.data,
    this.contentType,
    this.originalByteLength,
    this.isTruncated = false,
    this.errorReason,
  });

  /// Creates a placeholder payload while body redaction runs asynchronously.
  const BoyaPayload.pending({
    String? contentType,
    int? originalByteLength,
  }) : this._(
          status: BoyaBodyStatus.pending,
          capturedByteLength: 0,
          contentType: contentType,
          originalByteLength: originalByteLength,
        );

  /// Creates a captured and redacted payload.
  const BoyaPayload.captured({
    required Object? data,
    required int capturedByteLength,
    required int originalByteLength,
    bool isTruncated = false,
    String? contentType,
  }) : this._(
          status: BoyaBodyStatus.captured,
          data: data,
          capturedByteLength: capturedByteLength,
          originalByteLength: originalByteLength,
          isTruncated: isTruncated,
          contentType: contentType,
        );

  /// Creates a marker payload for bypassed binary or streaming bodies.
  const BoyaPayload.skippedBinary({
    String? contentType,
    int? originalByteLength,
  }) : this._(
          status: BoyaBodyStatus.skippedBinary,
          capturedByteLength: 0,
          contentType: contentType,
          originalByteLength: originalByteLength,
        );

  /// Creates a marker payload when body normalization or processing fails.
  const BoyaPayload.failed({
    required String errorReason,
    String? contentType,
    int? originalByteLength,
  }) : this._(
          status: BoyaBodyStatus.failed,
          capturedByteLength: 0,
          errorReason: errorReason,
          contentType: contentType,
          originalByteLength: originalByteLength,
        );

  /// Current capture lifecycle status of the body.
  final BoyaBodyStatus status;

  /// Redacted captured body content, or `null` when unavailable.
  final Object? data;

  /// Normalized or reported MIME content type, if known.
  final String? contentType;

  /// Byte length stored in [data] after UTF-8-safe truncation.
  final int capturedByteLength;

  /// Byte length of the original body before truncation, if known.
  final int? originalByteLength;

  /// Whether [data] was truncated to stay within the configured body limit.
  final bool isTruncated;

  /// Short diagnostic message explaining why [status] is [BoyaBodyStatus.failed].
  final String? errorReason;
}
