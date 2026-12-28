const Set<String> _exactBinaryContentTypes = {
  'application/octet-stream',
  'application/pdf',
  'application/zip',
  'text/event-stream',
};

const List<String> _binaryContentTypePrefixes = [
  'video/',
  'audio/',
  'image/',
  'font/',
];

/// Normalizes a MIME `Content-Type` header by lowercasing and stripping params.
///
/// Returns `null` when [raw] is `null`, blank, or contains no media type before
/// the first `;`.
String? normalizeContentType(String? raw) {
  if (raw == null) return null;
  final semicolonIndex = raw.indexOf(';');
  final mediaType =
      (semicolonIndex == -1 ? raw : raw.substring(0, semicolonIndex))
          .trim()
          .toLowerCase();
  return mediaType.isEmpty ? null : mediaType;
}

/// Returns `true` when [raw] matches Boya's MVP binary or stream bypass list.
bool isBinaryOrStreamContentType(String? raw) {
  final mime = normalizeContentType(raw);
  if (mime == null) return false;
  if (_exactBinaryContentTypes.contains(mime)) return true;
  for (final prefix in _binaryContentTypePrefixes) {
    if (mime.startsWith(prefix)) return true;
  }
  return false;
}

/// Returns `true` when a raw byte response with [raw] should be decoded as text.
bool isTextContentTypeForBytes(String? raw) {
  final mime = normalizeContentType(raw);
  if (mime == null || mime == 'text/event-stream') return false;
  return mime.startsWith('text/') ||
      mime == 'application/json' ||
      mime.endsWith('+json') ||
      mime == 'application/xml' ||
      mime.endsWith('+xml') ||
      mime == 'application/x-www-form-urlencoded';
}
