import 'dart:convert';

import '../constants.dart';
import '../models/boya_payload.dart';
import '../utils/boya_content_type.dart';
import '../utils/boya_text_utils.dart';
import 'boya_redaction_config.dart';

const Set<String> _defaultNormalizedKeys = {
  'authorization',
  'cookie',
  'setcookie',
  'xapikey',
  'apikey',
  'proxyauthorization',
  'password',
  'token',
  'accesstoken',
  'refreshtoken',
  'idtoken',
  'secret',
  'clientsecret',
  'creditcard',
  'cardnumber',
  'cvv',
  'ssn',
};

const int _regexOverlapBufferBytes = 256;

final RegExp _keyStripPattern = RegExp(r'[-_]');

final RegExp _bearerHeaderPattern = RegExp(
  r'(^|[^A-Za-z0-9_-])([A-Za-z0-9_-]+)(["\x27]?\s*[:=]\s*["\x27]?)(Bearer|Basic|Digest|Token)([ \t]+)([^\s,"\x27)&;\]}]+)',
  caseSensitive: false,
);

final RegExp _doubleQuotedKeyValuePattern = RegExp(
  r'(^|[^A-Za-z0-9_-])([A-Za-z0-9_-]+)(["\x27]?\s*[:=]\s*")((?:\\.|[^"\\])*)("|$)',
);

final RegExp _singleQuotedKeyValuePattern = RegExp(
  r'(^|[^A-Za-z0-9_-])([A-Za-z0-9_-]+)(["\x27]?\s*[:=]\s*\x27)((?:\\.|[^\x27\\])*)(\x27|$)',
);

final RegExp _unquotedKeyValuePattern = RegExp(
  r'(^|[^A-Za-z0-9_-])([A-Za-z0-9_-]+)(["\x27]?\s*[:=]\s*)([^\s,"\x27)&;\]}]+)',
);

final RegExp _authSchemeTokenPattern = RegExp(
  r'^(?:Bearer|Basic|Digest|Token)$',
  caseSensitive: false,
);

final RegExp _followingAuthValuePattern = RegExp(r'[ \t]+\S');

String _normalizeKey(String key) {
  return key.toLowerCase().replaceAll(_keyStripPattern, '');
}

bool _looksLikeJsonContainer(String input) {
  for (var i = 0; i < input.length; i++) {
    final code = input.codeUnitAt(i);
    // Skip JSON whitespace (space, tab, LF, CR).
    if (code == 0x20 || code == 0x09 || code == 0x0A || code == 0x0D) {
      continue;
    }
    return code == 0x7B /* { */ || code == 0x5B /* [ */;
  }
  return false;
}

/// Pre-storage redaction pipeline protecting sensitive values in memory.
///
/// Uses normalized exact key matching (lowercased with `-` and `_` removed)
/// for structured payloads, headers, URLs, metadata, and route arguments, plus
/// linear anti-ReDoS regex fallback for non-JSON, invalid JSON, over-ceiling
/// payloads, and non-HTTP text fields.
final class BoyaRedactor {
  /// Creates a redactor configured by [config].
  const BoyaRedactor([this.config = const BoyaRedactionConfig()]);

  /// Active redaction rules and depth guard settings.
  final BoyaRedactionConfig config;

  /// Returns `true` when [key] matches a configured sensitive key after
  /// lowercasing and stripping `-` and `_`.
  bool isSensitiveKey(String key) {
    final normalized = _normalizeKey(key);
    if (config.includeDefaults && _defaultNormalizedKeys.contains(normalized)) {
      return true;
    }
    for (final extra in config.additionalKeys) {
      if (_normalizeKey(extra) == normalized) {
        return true;
      }
    }
    return false;
  }

  /// Redacts sensitive HTTP header entries while preserving `List` shapes.
  Map<String, dynamic> redactHeaders(Map<String, dynamic> headers) {
    final result = <String, dynamic>{};
    headers.forEach((key, value) {
      if (isSensitiveKey(key)) {
        result[key] = _redactSensitiveValue(
          key,
          value,
          preserveListShape: value is List,
        );
      } else if (value is List) {
        result[key] = List<dynamic>.from(value);
      } else {
        result[key] = value;
      }
    });
    return result;
  }

  /// Redacts userinfo and sensitive query parameter values on [uri].
  Uri redactUri(Uri uri) {
    final hasUserInfo = uri.userInfo.isNotEmpty;
    final hasQuery = uri.hasQuery;
    if (!hasUserInfo && !hasQuery) {
      return uri;
    }

    Map<String, List<String>>? nextQuery;
    var queryChanged = false;
    if (hasQuery) {
      nextQuery = <String, List<String>>{};
      uri.queryParametersAll.forEach((key, values) {
        if (isSensitiveKey(key)) {
          queryChanged = true;
          nextQuery![key] = [
            for (final value in values) _redactToString(key, value),
          ];
        } else {
          nextQuery![key] = List<String>.from(values);
        }
      });
    }

    if (!hasUserInfo && !queryChanged) {
      return uri;
    }

    return uri.replace(
      userInfo:
          hasUserInfo ? Uri.encodeComponent(BoyaConstants.redactedValue) : null,
      queryParameters: hasQuery ? nextQuery : null,
    );
  }

  /// Recursively redacts sensitive keys inside JSON-like [value] structures.
  ///
  /// Protects against circular references with an identity set and halts
  /// recursion beyond [BoyaRedactionConfig.maxDepth].
  Object? redactJsonValue(Object? value) {
    final visited = Set<Object>.identity();
    return _redactStructured(value, visited, 0);
  }

  /// Recursively redacts sensitive keys inside log [metadata], if non-null.
  Map<String, dynamic>? redactMetadata(Map<String, dynamic>? metadata) {
    if (metadata == null) return null;
    final redacted = redactJsonValue(metadata);
    return redacted is Map<String, dynamic> ? redacted : <String, dynamic>{};
  }

  /// Redacts sensitive patterns inside free-form [input] text and truncates to
  /// at most [maxBytes] UTF-8 bytes without splitting multi-byte code points.
  String redactText(
    String input, {
    int maxBytes = BoyaConstants.maxNonHttpTextBytes,
  }) {
    final result = _redactRawText(input, maxBytes);
    return result.text;
  }

  /// Redacts route [arguments] and returns a string capped at [maxBytes].
  ///
  /// Maps are redacted structurally before stringification; all other non-null
  /// values are stringified and passed through [redactText].
  String? redactRouteArguments(
    Object? arguments, {
    int maxBytes = BoyaConstants.maxNonHttpTextBytes,
  }) {
    if (arguments == null) return null;
    if (arguments is Map) {
      final redacted = redactJsonValue(arguments);
      return truncateUtf8(redacted.toString(), maxBytes).text;
    }
    return redactText(arguments.toString(), maxBytes: maxBytes);
  }

  /// Redacts sensitive field values from multipart `FormData` text fields.
  Map<String, String> redactFormDataFields(Map<String, String> fields) {
    final result = <String, String>{};
    fields.forEach((key, value) {
      result[key] = isSensitiveKey(key) ? _redactToString(key, value) : value;
    });
    return result;
  }

  /// Redacts and bounds an HTTP request or response [rawBody] into a
  /// [BoyaPayload].
  ///
  /// Valid JSON payloads up to [jsonCeilingBytes] are parsed and redacted
  /// structurally before UTF-8-safe truncation to [maxBodyBytes]. Larger JSON,
  /// malformed JSON, `application/x-www-form-urlencoded`, and raw text bodies
  /// are sliced with an overlap buffer, redacted via linear regex fallback, and
  /// truncated back to [maxBodyBytes] so secrets straddling the cut boundary
  /// cannot leak.
  BoyaPayload redactBody(
    Object? rawBody, {
    String? contentType,
    int maxBodyBytes = BoyaConstants.maxBodyBytes,
    int jsonCeilingBytes = BoyaConstants.maxJsonParseCeilingBytes,
  }) {
    if (rawBody == null) {
      return BoyaPayload.captured(
        data: null,
        capturedByteLength: 0,
        originalByteLength: 0,
        contentType: contentType,
      );
    }

    if (rawBody is Map || rawBody is List) {
      return _redactStructuredBody(
        rawBody,
        contentType: contentType,
        maxBodyBytes: maxBodyBytes,
      );
    }

    final rawText = rawBody is String ? rawBody : rawBody.toString();
    final originalByteLength = utf8ByteLength(rawText);
    final mime = normalizeContentType(contentType);

    if (mime != 'application/x-www-form-urlencoded' &&
        originalByteLength <= jsonCeilingBytes &&
        _looksLikeJsonContainer(rawText)) {
      try {
        final decoded = jsonDecode(rawText);
        if (decoded is Map || decoded is List) {
          return _redactStructuredBody(
            decoded,
            contentType: contentType,
            maxBodyBytes: maxBodyBytes,
            reportedOriginalByteLength: originalByteLength,
          );
        }
      } on FormatException {
        // Fall through to overlap-buffered regex fallback below.
      }
    }

    final truncated = _redactRawText(
      rawText,
      maxBodyBytes,
      knownOriginalByteLength: originalByteLength,
    );
    return BoyaPayload.captured(
      data: truncated.text,
      capturedByteLength: truncated.capturedByteLength,
      originalByteLength: originalByteLength,
      isTruncated: originalByteLength > maxBodyBytes || truncated.isTruncated,
      contentType: contentType,
    );
  }

  BoyaPayload _redactStructuredBody(
    Object? value, {
    required String? contentType,
    required int maxBodyBytes,
    int? reportedOriginalByteLength,
  }) {
    final redacted = redactJsonValue(value);
    String encoded;
    try {
      encoded = jsonEncode(redacted);
    } on Object {
      final fallback = _redactRawText(redacted.toString(), maxBodyBytes);
      return BoyaPayload.captured(
        data: fallback.text,
        capturedByteLength: fallback.capturedByteLength,
        originalByteLength:
            reportedOriginalByteLength ?? fallback.originalByteLength,
        isTruncated: fallback.isTruncated,
        contentType: contentType,
      );
    }

    final encodedBytes = utf8ByteLength(encoded);
    final originalBytes = reportedOriginalByteLength ?? encodedBytes;
    if (encodedBytes <= maxBodyBytes) {
      return BoyaPayload.captured(
        data: redacted,
        capturedByteLength: encodedBytes,
        originalByteLength: originalBytes,
        isTruncated: false,
        contentType: contentType,
      );
    }

    final truncated = truncateUtf8(encoded, maxBodyBytes);
    return BoyaPayload.captured(
      data: truncated.text,
      capturedByteLength: truncated.capturedByteLength,
      originalByteLength: originalBytes,
      isTruncated: true,
      contentType: contentType,
    );
  }

  Object? _redactStructured(
    Object? node,
    Set<Object> visited,
    int depth,
  ) {
    if (node == null || (node is! Map && node is! List)) {
      return node;
    }

    if (depth >= config.maxDepth) {
      return BoyaConstants.maxDepthRedactedValue;
    }

    if (!visited.add(node)) {
      return BoyaConstants.circularRedactedValue;
    }

    try {
      if (node is Map) {
        final result = <String, dynamic>{};
        node.forEach((rawKey, rawValue) {
          final key = rawKey.toString();
          if (isSensitiveKey(key)) {
            result[key] = _redactSensitiveValue(key, rawValue);
          } else {
            result[key] = _redactStructured(rawValue, visited, depth + 1);
          }
        });
        return result;
      }

      final list = node as List;
      return <dynamic>[
        for (final item in list) _redactStructured(item, visited, depth + 1),
      ];
    } finally {
      visited.remove(node);
    }
  }

  BoyaTruncateResult _redactRawText(
    String input,
    int maxBytes, {
    int? knownOriginalByteLength,
  }) {
    if (maxBytes <= 0) {
      final original = knownOriginalByteLength ?? utf8ByteLength(input);
      return BoyaTruncateResult(
        text: '',
        originalByteLength: original,
        capturedByteLength: 0,
        isTruncated: input.isNotEmpty,
      );
    }

    final originalByteLength = knownOriginalByteLength ?? utf8ByteLength(input);
    final window = originalByteLength > maxBytes + _regexOverlapBufferBytes
        ? sliceUtf8Prefix(input, maxBytes + _regexOverlapBufferBytes)
        : input;
    final redacted = _applyFallbackRegex(window);
    final truncated = truncateUtf8(redacted, maxBytes);

    return BoyaTruncateResult(
      text: truncated.text,
      originalByteLength: originalByteLength,
      capturedByteLength: truncated.capturedByteLength,
      isTruncated: originalByteLength > maxBytes || truncated.isTruncated,
    );
  }

  String _applyFallbackRegex(String input) {
    var output = input.replaceAllMapped(_bearerHeaderPattern, (match) {
      final key = match.group(2)!;
      if (!isSensitiveKey(key)) return match.group(0)!;
      final token = match.group(6)!;
      final replacement = _redactToString(key, token);
      return '${match.group(1)}$key${match.group(3)}${match.group(4)}${match.group(5)}$replacement';
    });

    output = output.replaceAllMapped(_doubleQuotedKeyValuePattern, (match) {
      final key = match.group(2)!;
      if (!isSensitiveKey(key)) return match.group(0)!;
      final value = match.group(4)!;
      final replacement = _redactToString(key, value);
      return '${match.group(1)}$key${match.group(3)}$replacement${match.group(5)}';
    });

    output = output.replaceAllMapped(_singleQuotedKeyValuePattern, (match) {
      final key = match.group(2)!;
      if (!isSensitiveKey(key)) return match.group(0)!;
      final value = match.group(4)!;
      final replacement = _redactToString(key, value);
      return '${match.group(1)}$key${match.group(3)}$replacement${match.group(5)}';
    });

    output = output.replaceAllMapped(_unquotedKeyValuePattern, (match) {
      final key = match.group(2)!;
      if (!isSensitiveKey(key)) return match.group(0)!;
      final value = match.group(4)!;
      if (_authSchemeTokenPattern.hasMatch(value) &&
          _followingAuthValuePattern.matchAsPrefix(output, match.end) != null) {
        return match.group(0)!;
      }
      final replacement = _redactToString(key, value);
      return '${match.group(1)}$key${match.group(3)}$replacement';
    });

    for (final rule in config.regexRules) {
      output = output.replaceAll(rule.pattern, rule.replacement);
    }

    return output;
  }

  Object? _redactSensitiveValue(
    String key,
    Object? value, {
    bool preserveListShape = false,
  }) {
    final transform = config.valueTransform;
    if (transform != null) {
      try {
        return transform(key, value);
      } on Object {
        // Fall through to safe default replacement marker.
      }
    }
    return preserveListShape
        ? <String>[BoyaConstants.redactedValue]
        : BoyaConstants.redactedValue;
  }

  String _redactToString(String key, Object? value) {
    final transform = config.valueTransform;
    if (transform != null) {
      try {
        final transformed = transform(key, value);
        return transformed?.toString() ?? BoyaConstants.redactedValue;
      } on Object {
        return BoyaConstants.redactedValue;
      }
    }
    return BoyaConstants.redactedValue;
  }
}
