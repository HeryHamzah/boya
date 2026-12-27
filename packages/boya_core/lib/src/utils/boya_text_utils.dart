/// Result of truncating a string on a valid UTF-8 code-point boundary.
final class BoyaTruncateResult {
  /// Creates a truncation result containing byte counts and truncation state.
  const BoyaTruncateResult({
    required this.text,
    required this.originalByteLength,
    required this.capturedByteLength,
    required this.isTruncated,
  });

  /// Resulting text that fits within the requested UTF-8 byte limit.
  final String text;

  /// Total UTF-8 byte length of the original input string.
  final int originalByteLength;

  /// UTF-8 byte length of [text].
  final int capturedByteLength;

  /// Whether [text] was shortened to stay within the byte limit.
  final bool isTruncated;
}

int _utf8RuneByteLength(int rune) {
  if (rune <= 0x7F) return 1;
  if (rune <= 0x7FF) return 2;
  if (rune <= 0xFFFF) return 3;
  return 4;
}

/// Returns the UTF-8 encoded byte length of [input] without allocating bytes.
int utf8ByteLength(String input) {
  var bytes = 0;
  for (final rune in input.runes) {
    bytes += _utf8RuneByteLength(rune);
  }
  return bytes;
}

/// Truncates [input] to at most [maxBytes] UTF-8 bytes without splitting runes.
BoyaTruncateResult truncateUtf8(String input, int maxBytes) {
  if (maxBytes <= 0) {
    return BoyaTruncateResult(
      text: '',
      originalByteLength: utf8ByteLength(input),
      capturedByteLength: 0,
      isTruncated: input.isNotEmpty,
    );
  }

  var totalBytes = 0;
  var codeUnits = 0;
  var cutCodeUnits = 0;
  var capturedBytes = 0;
  var isTruncated = false;

  for (final rune in input.runes) {
    final runeBytes = _utf8RuneByteLength(rune);
    final runeUnits = rune > 0xFFFF ? 2 : 1;

    if (!isTruncated) {
      if (totalBytes + runeBytes <= maxBytes) {
        capturedBytes = totalBytes + runeBytes;
        cutCodeUnits = codeUnits + runeUnits;
      } else {
        isTruncated = true;
      }
    }

    totalBytes += runeBytes;
    codeUnits += runeUnits;
  }

  return BoyaTruncateResult(
    text: isTruncated ? input.substring(0, cutCodeUnits) : input,
    originalByteLength: totalBytes,
    capturedByteLength: capturedBytes,
    isTruncated: isTruncated,
  );
}

/// Returns the longest prefix of [input] fitting within [maxBytes] UTF-8 bytes.
///
/// Stops scanning as soon as the next rune would exceed [maxBytes]. Useful for
/// taking a bounded slice plus overlap buffer prior to regex redaction.
String sliceUtf8Prefix(String input, int maxBytes) {
  if (maxBytes <= 0 || input.isEmpty) {
    return '';
  }

  var bytes = 0;
  var codeUnits = 0;

  for (final rune in input.runes) {
    final runeBytes = _utf8RuneByteLength(rune);
    if (bytes + runeBytes > maxBytes) {
      return input.substring(0, codeUnits);
    }
    bytes += runeBytes;
    codeUnits += rune > 0xFFFF ? 2 : 1;
  }

  return input;
}
