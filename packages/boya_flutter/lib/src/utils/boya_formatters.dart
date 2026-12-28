import 'package:boya_core/boya_core.dart';

final RegExp _encodedRedactedPattern = RegExp(
  '%5BREDACTED%5D',
  caseSensitive: false,
);

/// Formats a UTC [DateTime] into local `HH:mm:ss.SSS` wall-clock text.
String formatTimestamp(DateTime utc) {
  final local = utc.toLocal();
  final hh = local.hour.toString().padLeft(2, '0');
  final mm = local.minute.toString().padLeft(2, '0');
  final ss = local.second.toString().padLeft(2, '0');
  final ms = local.millisecond.toString().padLeft(3, '0');
  return '$hh:$mm:$ss.$ms';
}

/// Formats an elapsed duration in milliseconds, or `'—'` when unavailable.
String formatDuration(int? ms) {
  if (ms == null) {
    return '—';
  }
  return '$ms ms';
}

/// Formats a byte count using binary IEC units (`B`, `KiB`, `MiB`, `GiB`).
String formatBytes(int? bytes) {
  if (bytes == null) {
    return '—';
  }
  const kib = 1024;
  const mib = 1024 * kib;
  const gib = 1024 * mib;
  if (bytes < kib) {
    return '$bytes B';
  }
  if (bytes < mib) {
    return '${(bytes / kib).toStringAsFixed(1)} KiB';
  }
  if (bytes < gib) {
    return '${(bytes / mib).toStringAsFixed(1)} MiB';
  }
  return '${(bytes / gib).toStringAsFixed(1)} GiB';
}

/// Decodes percent-encoded `[REDACTED]` markers in URL query strings/values.
String decodeRedactedQueryValue(String value) {
  return value.replaceAll(_encodedRedactedPattern, BoyaConstants.redactedValue);
}

/// Returns a concise display label for a [BoyaBodyStatus] value.
String bodyStatusLabel(BoyaBodyStatus status) {
  return switch (status) {
    BoyaBodyStatus.pending => 'Pending',
    BoyaBodyStatus.captured => 'Captured',
    BoyaBodyStatus.skippedBinary => 'Skipped (binary)',
    BoyaBodyStatus.failed => 'Failed',
  };
}
