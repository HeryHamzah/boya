import 'dart:isolate';

import '../models/boya_event.dart';
import '../models/boya_payload.dart';
import '../redaction/boya_redaction_config.dart';
import 'boya_compute_shared.dart';

/// Executes [callback] with [message] inside a short-lived background isolate.
Future<R> runCompute<M, R>(R Function(M message) callback, M message) {
  return Isolate.run(() => callback(message));
}

/// Redacts and bounds an HTTP body inside a background isolate.
Future<BoyaPayload> processBodyCompute({
  required Object? rawBody,
  required String? contentType,
  required BoyaRedactionConfig redactionConfig,
  required int maxBodyBytes,
  required int jsonCeilingBytes,
}) {
  return Isolate.run(
    () => processBodySync(
      rawBody: rawBody,
      contentType: contentType,
      redactionConfig: redactionConfig,
      maxBodyBytes: maxBodyBytes,
      jsonCeilingBytes: jsonCeilingBytes,
    ),
  );
}

/// Searches [events] case-insensitively inside a background isolate.
Future<List<BoyaEvent>> searchEventsCompute(
  List<BoyaEvent> events,
  String query,
) {
  return Isolate.run(() {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) {
      return List<BoyaEvent>.from(events);
    }
    return <BoyaEvent>[
      for (final event in events)
        if (matchesEventQuery(event, needle)) event,
    ];
  });
}

/// Pretty-prints JSON [data] inside a background isolate.
Future<String> buildPrettyJsonCompute(Object? data) {
  return Isolate.run(() => buildPrettyJsonSync(data));
}

/// Builds a redacted `cURL` command inside a background isolate.
Future<String> buildCurlCommandCompute(HttpBoyaEvent event) {
  return Isolate.run(() => buildCurlCommandSync(event));
}

/// Builds a redacted text summary inside a background isolate.
Future<String> buildTextSummaryCompute(List<BoyaEvent> events) {
  return Isolate.run(() => buildTextSummarySync(events));
}
