import 'dart:convert';
import 'dart:typed_data';

import 'package:boya_core/boya_core.dart';
import 'package:dio/dio.dart';

/// Outcome of classifying and normalizing an HTTP body before capture.
sealed class NormalizedBodyResult {
  const NormalizedBodyResult();
}

/// Immediate capture result that does not require asynchronous compute offload.
final class NormalizedImmediate extends NormalizedBodyResult {
  /// Creates an immediate normalized result wrapping [payload].
  const NormalizedImmediate(this.payload);

  /// Classified, skipped, failed, or synchronously redacted payload.
  final BoyaPayload payload;
}

/// Isolate-sendable payload ready to be processed via [BoyaCompute.processBody].
final class NormalizedPendingCompute extends NormalizedBodyResult {
  /// Creates a pending compute descriptor containing strictly sendable data.
  const NormalizedPendingCompute({
    required this.sendableData,
    required this.contentType,
    required this.originalByteLength,
    this.decodeBytesAsUtf8 = false,
  });

  /// Normalized primitive, `String`, `Uint8List`, `List`, or `Map` data.
  final Object? sendableData;

  /// Raw or normalized `Content-Type` header associated with the body.
  final String? contentType;

  /// Original byte length when already known without scanning the full payload.
  final int? originalByteLength;

  /// Whether [sendableData] is raw UTF-8 bytes to decode off the main thread.
  final bool decodeBytesAsUtf8;
}

final class _NormalizationException implements Exception {
  const _NormalizationException(this.reason);

  final String reason;
}

/// Normalizes Dio request and response bodies into isolate-sendable values or
/// immediate [BoyaPayload] classifications without consuming streams.
final class BoyaDioNormalizer {
  const BoyaDioNormalizer._();

  /// Classifies and normalizes a Dio [RequestOptions] body.
  static NormalizedBodyResult normalizeRequestBody(
    RequestOptions options, {
    required BoyaRedactor redactor,
    required int isolateThresholdBytes,
    required int maxBodyBytes,
    required int jsonCeilingBytes,
    int maxErrorReasonBytes = BoyaConstants.maxNonHttpTextBytes,
  }) {
    final contentType =
        _extractHeaderValue(options.headers, Headers.contentTypeHeader) ??
            options.contentType;
    final contentLength = int.tryParse(
      _extractHeaderValue(options.headers, Headers.contentLengthHeader) ?? '',
    );
    final Object? data = options.data;

    if (data == null) {
      return NormalizedImmediate(
        BoyaPayload.captured(
          data: null,
          capturedByteLength: 0,
          originalByteLength: 0,
          contentType: contentType,
        ),
      );
    }

    if (data is Stream) {
      return NormalizedImmediate(
        BoyaPayload.skippedBinary(
          contentType: contentType,
          originalByteLength: contentLength,
        ),
      );
    }

    if (data is FormData) {
      return _normalizeFormData(
        data,
        contentType: contentType ?? Headers.multipartFormDataContentType,
        contentLength: contentLength,
        redactor: redactor,
        isolateThresholdBytes: isolateThresholdBytes,
        maxBodyBytes: maxBodyBytes,
      );
    }

    if (isBinaryOrStreamContentType(contentType)) {
      return NormalizedImmediate(
        BoyaPayload.skippedBinary(
          contentType: contentType,
          originalByteLength: data is List<int> ? data.length : contentLength,
        ),
      );
    }

    if (data is Uint8List) {
      if (!isTextContentTypeForBytes(contentType)) {
        return NormalizedImmediate(
          BoyaPayload.skippedBinary(
            contentType: contentType,
            originalByteLength: data.length,
          ),
        );
      }
      return _finalizeTextBytes(
        data,
        contentType: contentType,
        redactor: redactor,
        isolateThresholdBytes: isolateThresholdBytes,
        maxBodyBytes: maxBodyBytes,
        jsonCeilingBytes: jsonCeilingBytes,
      );
    }

    return _normalizeValue(
      data,
      contentType: contentType,
      contentLength: contentLength,
      redactor: redactor,
      isolateThresholdBytes: isolateThresholdBytes,
      maxBodyBytes: maxBodyBytes,
      jsonCeilingBytes: jsonCeilingBytes,
      maxErrorReasonBytes: maxErrorReasonBytes,
    );
  }

  /// Classifies and normalizes a Dio response or error response body.
  static NormalizedBodyResult normalizeResponseBody({
    required Object? data,
    required ResponseType responseType,
    required Headers headers,
    required BoyaRedactor redactor,
    required int isolateThresholdBytes,
    required int maxBodyBytes,
    required int jsonCeilingBytes,
    int maxErrorReasonBytes = BoyaConstants.maxNonHttpTextBytes,
  }) {
    final contentType =
        _extractHeaderValue(headers.map, Headers.contentTypeHeader);
    final contentLength = int.tryParse(
      _extractHeaderValue(headers.map, Headers.contentLengthHeader) ?? '',
    );

    if (responseType == ResponseType.stream || data is Stream) {
      return NormalizedImmediate(
        BoyaPayload.skippedBinary(
          contentType: contentType,
          originalByteLength: contentLength,
        ),
      );
    }

    if (data == null) {
      return NormalizedImmediate(
        BoyaPayload.captured(
          data: null,
          capturedByteLength: 0,
          originalByteLength: 0,
          contentType: contentType,
        ),
      );
    }

    if (responseType == ResponseType.bytes) {
      if (!isTextContentTypeForBytes(contentType)) {
        return NormalizedImmediate(
          BoyaPayload.skippedBinary(
            contentType: contentType,
            originalByteLength: data is List<int> ? data.length : contentLength,
          ),
        );
      }
      if (data is List<int>) {
        return _finalizeTextBytes(
          data,
          contentType: contentType,
          redactor: redactor,
          isolateThresholdBytes: isolateThresholdBytes,
          maxBodyBytes: maxBodyBytes,
          jsonCeilingBytes: jsonCeilingBytes,
        );
      }
      return _normalizeValue(
        data,
        contentType: contentType,
        contentLength: contentLength,
        redactor: redactor,
        isolateThresholdBytes: isolateThresholdBytes,
        maxBodyBytes: maxBodyBytes,
        jsonCeilingBytes: jsonCeilingBytes,
        maxErrorReasonBytes: maxErrorReasonBytes,
      );
    }

    if (isBinaryOrStreamContentType(contentType)) {
      return NormalizedImmediate(
        BoyaPayload.skippedBinary(
          contentType: contentType,
          originalByteLength: data is List<int> ? data.length : contentLength,
        ),
      );
    }

    if (data is Uint8List) {
      if (!isTextContentTypeForBytes(contentType)) {
        return NormalizedImmediate(
          BoyaPayload.skippedBinary(
            contentType: contentType,
            originalByteLength: data.length,
          ),
        );
      }
      return _finalizeTextBytes(
        data,
        contentType: contentType,
        redactor: redactor,
        isolateThresholdBytes: isolateThresholdBytes,
        maxBodyBytes: maxBodyBytes,
        jsonCeilingBytes: jsonCeilingBytes,
      );
    }

    return _normalizeValue(
      data,
      contentType: contentType,
      contentLength: contentLength,
      redactor: redactor,
      isolateThresholdBytes: isolateThresholdBytes,
      maxBodyBytes: maxBodyBytes,
      jsonCeilingBytes: jsonCeilingBytes,
      maxErrorReasonBytes: maxErrorReasonBytes,
    );
  }

  static NormalizedBodyResult _normalizeFormData(
    FormData formData, {
    required String contentType,
    required int? contentLength,
    required BoyaRedactor redactor,
    required int isolateThresholdBytes,
    required int maxBodyBytes,
  }) {
    final rawFields = <String, dynamic>{};
    for (final entry in formData.fields) {
      final existing = rawFields[entry.key];
      if (existing == null) {
        rawFields[entry.key] = entry.value;
      } else if (existing is List<String>) {
        existing.add(entry.value);
      } else {
        rawFields[entry.key] = <String>[existing as String, entry.value];
      }
    }

    final files = <Map<String, dynamic>>[
      for (final entry in formData.files)
        <String, dynamic>{
          'field': entry.key,
          'filename': entry.value.filename,
          'contentType': entry.value.contentType?.toString(),
          'length': entry.value.length,
        },
    ];

    final rawMetadata = <String, dynamic>{
      'fields': rawFields,
      'files': files,
    };

    if (_exceedsThreshold(rawMetadata, isolateThresholdBytes)) {
      return NormalizedPendingCompute(
        sendableData: rawMetadata,
        contentType: contentType,
        originalByteLength: contentLength,
      );
    }

    final redactedFields = <String, dynamic>{};
    for (final entry in formData.fields) {
      final single = redactor.redactFormDataFields({entry.key: entry.value});
      final redactedValue = single[entry.key]!;
      final existing = redactedFields[entry.key];
      if (existing == null) {
        redactedFields[entry.key] = redactedValue;
      } else if (existing is List<String>) {
        existing.add(redactedValue);
      } else {
        redactedFields[entry.key] = <String>[existing as String, redactedValue];
      }
    }

    final metadata = <String, dynamic>{
      'fields': redactedFields,
      'files': files,
    };

    final encoded = jsonEncode(metadata);
    final originalBytes = utf8ByteLength(encoded);
    if (originalBytes <= maxBodyBytes) {
      return NormalizedImmediate(
        BoyaPayload.captured(
          data: metadata,
          capturedByteLength: originalBytes,
          originalByteLength: originalBytes,
          isTruncated: false,
          contentType: contentType,
        ),
      );
    }

    final truncated = truncateUtf8(encoded, maxBodyBytes);
    return NormalizedImmediate(
      BoyaPayload.captured(
        data: truncated.text,
        capturedByteLength: truncated.capturedByteLength,
        originalByteLength: originalBytes,
        isTruncated: true,
        contentType: contentType,
      ),
    );
  }

  static NormalizedBodyResult _normalizeValue(
    Object data, {
    required String? contentType,
    required int? contentLength,
    required BoyaRedactor redactor,
    required int isolateThresholdBytes,
    required int maxBodyBytes,
    required int jsonCeilingBytes,
    required int maxErrorReasonBytes,
  }) {
    if (data is String) {
      return _finalizeString(
        data,
        contentType: contentType,
        knownOriginalByteLength: contentLength,
        redactor: redactor,
        isolateThresholdBytes: isolateThresholdBytes,
        maxBodyBytes: maxBodyBytes,
        jsonCeilingBytes: jsonCeilingBytes,
      );
    }

    final Object? normalized;
    try {
      normalized = _toSendable(
        data,
        visited: Set<Object>.identity(),
        depth: 0,
      );
    } on _NormalizationException catch (error) {
      return NormalizedImmediate(
        BoyaPayload.failed(
          errorReason: redactor.redactText(
            error.reason,
            maxBytes: maxErrorReasonBytes,
          ),
          contentType: contentType,
          originalByteLength: contentLength,
        ),
      );
    }

    if (normalized is Uint8List) {
      if (!isTextContentTypeForBytes(contentType)) {
        return NormalizedImmediate(
          BoyaPayload.skippedBinary(
            contentType: contentType,
            originalByteLength: normalized.length,
          ),
        );
      }
      return _finalizeTextBytes(
        normalized,
        contentType: contentType,
        redactor: redactor,
        isolateThresholdBytes: isolateThresholdBytes,
        maxBodyBytes: maxBodyBytes,
        jsonCeilingBytes: jsonCeilingBytes,
      );
    }

    if (normalized is String) {
      return _finalizeString(
        normalized,
        contentType: contentType,
        knownOriginalByteLength: contentLength,
        redactor: redactor,
        isolateThresholdBytes: isolateThresholdBytes,
        maxBodyBytes: maxBodyBytes,
        jsonCeilingBytes: jsonCeilingBytes,
      );
    }

    if ((normalized is Map || normalized is List) &&
        _exceedsThreshold(normalized, isolateThresholdBytes)) {
      return NormalizedPendingCompute(
        sendableData: normalized,
        contentType: contentType,
        originalByteLength: contentLength,
      );
    }

    return NormalizedImmediate(
      redactor.redactBody(
        normalized,
        contentType: contentType,
        maxBodyBytes: maxBodyBytes,
        jsonCeilingBytes: jsonCeilingBytes,
      ),
    );
  }

  static NormalizedBodyResult _finalizeTextBytes(
    List<int> bytes, {
    required String? contentType,
    required BoyaRedactor redactor,
    required int isolateThresholdBytes,
    required int maxBodyBytes,
    required int jsonCeilingBytes,
  }) {
    if (bytes.length > isolateThresholdBytes) {
      return NormalizedPendingCompute(
        sendableData: bytes is Uint8List ? bytes : Uint8List.fromList(bytes),
        contentType: contentType,
        originalByteLength: bytes.length,
        decodeBytesAsUtf8: true,
      );
    }

    final decoded = utf8.decode(bytes, allowMalformed: true);
    return _finalizeString(
      decoded,
      contentType: contentType,
      knownOriginalByteLength: bytes.length,
      redactor: redactor,
      isolateThresholdBytes: isolateThresholdBytes,
      maxBodyBytes: maxBodyBytes,
      jsonCeilingBytes: jsonCeilingBytes,
    );
  }

  static NormalizedBodyResult _finalizeString(
    String raw, {
    required String? contentType,
    required int? knownOriginalByteLength,
    required BoyaRedactor redactor,
    required int isolateThresholdBytes,
    required int maxBodyBytes,
    required int jsonCeilingBytes,
  }) {
    if (raw.length > isolateThresholdBytes) {
      return NormalizedPendingCompute(
        sendableData: raw,
        contentType: contentType,
        originalByteLength: knownOriginalByteLength,
      );
    }

    final byteLength = utf8ByteLength(raw);
    if (byteLength > isolateThresholdBytes) {
      return NormalizedPendingCompute(
        sendableData: raw,
        contentType: contentType,
        originalByteLength: knownOriginalByteLength ?? byteLength,
      );
    }

    return NormalizedImmediate(
      redactor.redactBody(
        raw,
        contentType: contentType,
        maxBodyBytes: maxBodyBytes,
        jsonCeilingBytes: jsonCeilingBytes,
      ),
    );
  }

  static Object? _toSendable(
    Object? node, {
    required Set<Object> visited,
    required int depth,
  }) {
    if (node == null ||
        node is bool ||
        node is num ||
        node is String ||
        node is Uint8List) {
      return node;
    }

    if (depth >= BoyaConstants.maxRedactionDepth) {
      return BoyaConstants.maxDepthRedactedValue;
    }

    if (!visited.add(node)) {
      throw const _NormalizationException('Circular reference detected.');
    }

    try {
      if (node is Map) {
        final result = <String, dynamic>{};
        node.forEach((rawKey, rawValue) {
          result[rawKey.toString()] = _toSendable(
            rawValue,
            visited: visited,
            depth: depth + 1,
          );
        });
        return result;
      }

      if (node is List) {
        return <dynamic>[
          for (final item in node)
            _toSendable(item, visited: visited, depth: depth + 1),
        ];
      }

      final Object? jsonValue;
      try {
        jsonValue = (node as dynamic).toJson();
      } on Object catch (error) {
        throw _NormalizationException(
          'Payload is not serializable (${node.runtimeType}): $error',
        );
      }

      return _toSendable(jsonValue, visited: visited, depth: depth + 1);
    } finally {
      visited.remove(node);
    }
  }

  static bool _exceedsThreshold(Object? node, int thresholdBytes) {
    var total = 0;
    bool walk(Object? value) {
      if (value == null) {
        total += 4;
      } else if (value is bool) {
        total += 5;
      } else if (value is num) {
        total += 8;
      } else if (value is Uint8List) {
        total += value.length;
      } else if (value is String) {
        if (total + value.length > thresholdBytes) {
          return true;
        }
        total += utf8ByteLength(value);
      } else if (value is Map) {
        total += 2;
        if (total > thresholdBytes) return true;
        for (final entry in value.entries) {
          final key = entry.key.toString();
          total += 3;
          if (total + key.length > thresholdBytes) return true;
          total += utf8ByteLength(key);
          if (total > thresholdBytes) return true;
          if (walk(entry.value)) return true;
        }
      } else if (value is List) {
        total += 2;
        if (total > thresholdBytes) return true;
        for (final item in value) {
          total += 1;
          if (total > thresholdBytes) return true;
          if (walk(item)) return true;
        }
      }
      return total > thresholdBytes;
    }

    return walk(node);
  }

  static String? _extractHeaderValue(
    Map<String, dynamic> headers,
    String targetName,
  ) {
    final lowerTarget = targetName.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() != lowerTarget) continue;
      final value = entry.value;
      if (value == null) return null;
      if (value is String) return value;
      if (value is List) {
        return value.isEmpty ? null : value.first?.toString();
      }
      return value.toString();
    }
    return null;
  }
}
