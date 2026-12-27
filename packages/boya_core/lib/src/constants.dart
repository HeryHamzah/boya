/// Shared default limits and redaction markers for Boya MVP `v0.1.0`.
abstract final class BoyaConstants {
  /// Default maximum number of events retained in memory.
  static const int maxCapacity = 500;

  /// Default global estimated memory budget across stored events (16 MiB).
  static const int maxTotalBytes = 16 * 1024 * 1024;

  /// Default maximum captured byte length per HTTP request or response body (1 MiB).
  static const int maxBodyBytes = 1024 * 1024;

  /// Threshold above which body parsing and redaction are offloaded (50 KiB).
  static const int isolateThresholdBytes = 50 * 1024;

  /// Maximum raw JSON size parsed structurally before regex fallback (5 MiB).
  static const int maxJsonParseCeilingBytes = 5 * 1024 * 1024;

  /// Default maximum UTF-8 byte length for non-HTTP text fields (32 KiB).
  static const int maxNonHttpTextBytes = 32 * 1024;

  /// Default maximum recursion depth allowed during structural redaction.
  static const int maxRedactionDepth = 20;

  /// Replacement marker substituted for redacted sensitive values.
  static const String redactedValue = '[REDACTED]';

  /// Replacement marker substituted when a circular reference is encountered.
  static const String circularRedactedValue = '[CIRCULAR_REDACTED]';

  /// Replacement marker substituted when recursion exceeds the depth limit.
  static const String maxDepthRedactedValue = '[MAX_DEPTH_REDACTED]';

  /// Default threshold after which completed HTTP requests are flagged slow.
  static const Duration defaultSlowRequestThreshold = Duration(seconds: 2);
}
