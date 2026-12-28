import '../constants.dart';
import '../redaction/boya_redaction_config.dart';

/// Runtime configuration controlling capture limits, thresholds, and redaction.
final class BoyaConfig {
  /// Creates a Boya configuration using MVP default limits.
  const BoyaConfig({
    this.enabled = true,
    this.maxCapacity = BoyaConstants.maxCapacity,
    this.maxTotalBytes = BoyaConstants.maxTotalBytes,
    this.maxBodyBytes = BoyaConstants.maxBodyBytes,
    this.isolateThresholdBytes = BoyaConstants.isolateThresholdBytes,
    this.maxJsonParseCeilingBytes = BoyaConstants.maxJsonParseCeilingBytes,
    this.maxNonHttpTextBytes = BoyaConstants.maxNonHttpTextBytes,
    this.slowRequestThreshold = BoyaConstants.defaultSlowRequestThreshold,
    this.redaction = const BoyaRedactionConfig(),
  });

  /// Enables capture when `true`; selects a no-op controller when `false`.
  final bool enabled;

  /// Maximum number of events retained in memory storage.
  final int maxCapacity;

  /// Maximum estimated total memory usage across stored events in bytes.
  final int maxTotalBytes;

  /// Maximum captured UTF-8 byte length per request or response body.
  final int maxBodyBytes;

  /// Threshold in bytes above which payload processing is offloaded.
  final int isolateThresholdBytes;

  /// Maximum raw JSON byte size parsed structurally before regex fallback.
  final int maxJsonParseCeilingBytes;

  /// Maximum UTF-8 byte length retained for non-HTTP text fields.
  final int maxNonHttpTextBytes;

  /// Duration threshold above which HTTP requests are marked slow.
  final Duration slowRequestThreshold;

  /// Redaction rules applied before events enter storage.
  final BoyaRedactionConfig redaction;
}
