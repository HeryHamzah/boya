import 'dart:convert';

import '../models/boya_event.dart';
import '../models/boya_payload.dart';
import '../redaction/boya_redaction_config.dart';
import '../redaction/boya_redactor.dart';

const JsonEncoder _prettyEncoder = JsonEncoder.withIndent('  ');

/// Synchronously redacts and bounds an HTTP body using [redactionConfig].
BoyaPayload processBodySync({
  required Object? rawBody,
  required String? contentType,
  required BoyaRedactionConfig redactionConfig,
  required int maxBodyBytes,
  required int jsonCeilingBytes,
}) {
  return BoyaRedactor(redactionConfig).redactBody(
    rawBody,
    contentType: contentType,
    maxBodyBytes: maxBodyBytes,
    jsonCeilingBytes: jsonCeilingBytes,
  );
}

/// Decodes `%5BREDACTED%5D` back to `[REDACTED]` for human-readable output.
String decodeRedactedMarkers(String value) {
  return value
      .replaceAll('%5BREDACTED%5D', '[REDACTED]')
      .replaceAll('%5bREDACTED%5d', '[REDACTED]');
}

String _shellEscape(String value) => "'${value.replaceAll("'", r"'\''")}'";

/// Returns `true` when [event] matches lowercase [needle].
bool matchesEventQuery(BoyaEvent event, String needle) {
  return switch (event) {
    HttpBoyaEvent() => _matchesAny(
        needle,
        [
          event.method,
          event.url.toString(),
          decodeRedactedMarkers(event.url.toString()),
          event.statusCode?.toString(),
          event.errorMessage,
          event.requestHeaders.toString(),
          event.responseHeaders.toString(),
          event.requestBody?.data?.toString(),
          event.responseBody?.data?.toString(),
        ],
      ),
    ErrorBoyaEvent() => _matchesAny(
        needle,
        [event.error, event.stackTrace, event.source.name],
      ),
    RouteBoyaEvent() => _matchesAny(
        needle,
        [
          event.action.name,
          event.routeType.name,
          event.navigatorScope,
          event.routeName,
          event.previousRouteName,
          event.arguments,
        ],
      ),
    StateBoyaEvent() => _matchesAny(
        needle,
        [
          event.observerType.name,
          event.targetName,
          event.eventName,
          event.previousState,
          event.nextState,
        ],
      ),
    LogBoyaEvent() => _matchesAny(
        needle,
        [
          event.message,
          event.tag,
          event.level.name,
          event.metadata?.toString(),
        ],
      ),
  };
}

bool _matchesAny(String needle, List<String?> candidates) {
  for (final candidate in candidates) {
    if (candidate != null && candidate.toLowerCase().contains(needle)) {
      return true;
    }
  }
  return false;
}

/// Synchronously pretty-prints JSON-compatible [data] with 2-space indentation.
String buildPrettyJsonSync(Object? data) {
  if (data == null) return 'null';
  if (data is String) {
    try {
      return _prettyEncoder.convert(jsonDecode(data));
    } on FormatException {
      return data;
    }
  }
  try {
    return _prettyEncoder.convert(data);
  } on Object {
    return data.toString();
  }
}

/// Synchronously builds a redacted `cURL` command for [event].
String buildCurlCommandSync(HttpBoyaEvent event) {
  final notes = <String>[];
  String? bodyArg;

  final requestBody = event.requestBody;
  if (requestBody != null) {
    switch (requestBody.status) {
      case BoyaBodyStatus.pending:
        notes.add('# NOTE: Request body is still being redacted (pending).');
      case BoyaBodyStatus.skippedBinary:
        final mime = requestBody.contentType ?? 'unknown';
        final length = requestBody.originalByteLength?.toString() ?? 'unknown';
        notes.add(
          '# NOTE: Request body skipped (binary/stream, mime: $mime, '
          'length: $length).',
        );
      case BoyaBodyStatus.failed:
        final reason = requestBody.errorReason ?? 'unknown error';
        notes.add('# NOTE: Request body capture failed ($reason).');
      case BoyaBodyStatus.captured:
        if (requestBody.isTruncated) {
          notes.add(
            '# WARNING: Request body truncated '
            '(${requestBody.capturedByteLength} of '
            '${requestBody.originalByteLength ?? 'unknown'} bytes).',
          );
        }
        final data = requestBody.data;
        if (data != null) {
          final encoded = (data is Map || data is List)
              ? jsonEncode(data)
              : data.toString();
          bodyArg = '-d ${_shellEscape(encoded)}';
        }
    }
  }

  final parts = <String>[
    'curl -X ${event.method.toUpperCase()}',
    _shellEscape(decodeRedactedMarkers(event.url.toString())),
  ];

  event.requestHeaders.forEach((key, value) {
    if (value is List) {
      for (final item in value) {
        parts.add('-H ${_shellEscape('$key: $item')}');
      }
    } else {
      parts.add('-H ${_shellEscape('$key: $value')}');
    }
  });

  if (bodyArg != null) {
    parts.add(bodyArg);
  }

  final command = parts.join(' ');
  if (notes.isEmpty) {
    return command;
  }
  return '${notes.join('\n')}\n$command';
}

/// Synchronously formats a single [event] as a summary line.
String formatEventSummaryLine(BoyaEvent event) {
  final timestamp = event.timestampUtc.toIso8601String();
  final level = event.level.name.toUpperCase();
  final details = switch (event) {
    HttpBoyaEvent() => '${event.method} ${event.statusCode ?? 'PENDING'} '
        '${decodeRedactedMarkers(event.url.toString())}'
        '${event.errorMessage == null ? '' : ' (${event.errorMessage})'}',
    ErrorBoyaEvent() => 'Error (${event.source.name}): ${event.error}',
    RouteBoyaEvent() => 'Route ${event.action.name} (${event.routeType.name}): '
        '${event.routeName ?? 'unnamed'}',
    StateBoyaEvent() => 'State ${event.observerType.name} ${event.targetName}'
        '${event.eventName == null ? '' : ' [${event.eventName}]'}'
        ' -> ${event.nextState ?? 'null'}',
    LogBoyaEvent() =>
      'Log${event.tag == null ? '' : ' [${event.tag}]'}: ${event.message}',
  };
  return '- [$timestamp] [$level] $details';
}

/// Synchronously formats a concise text/Markdown summary for [events].
String buildTextSummarySync(List<BoyaEvent> events) {
  final buffer = StringBuffer()
    ..writeln('# Boya Event Summary (${events.length} events)');
  for (final event in events) {
    buffer.writeln(formatEventSummaryLine(event));
  }
  return buffer.toString().trimRight();
}
