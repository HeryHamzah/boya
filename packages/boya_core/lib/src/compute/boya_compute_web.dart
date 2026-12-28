import 'dart:async';

import '../models/boya_event.dart';
import '../models/boya_payload.dart';
import '../redaction/boya_redaction_config.dart';
import 'boya_compute_shared.dart';

const int _yieldChunkSize = 64;

Future<void> _yieldToEventLoop() => Future<void>.delayed(Duration.zero);

/// Executes [callback] after a cooperative event-loop yield on Web/Wasm.
Future<R> runCompute<M, R>(R Function(M message) callback, M message) async {
  await _yieldToEventLoop();
  final result = callback(message);
  await _yieldToEventLoop();
  return result;
}

/// Redacts and bounds an HTTP body with cooperative yields on Web/Wasm.
Future<BoyaPayload> processBodyCompute({
  required Object? rawBody,
  required String? contentType,
  required BoyaRedactionConfig redactionConfig,
  required int maxBodyBytes,
  required int jsonCeilingBytes,
}) async {
  await _yieldToEventLoop();
  final result = processBodySync(
    rawBody: rawBody,
    contentType: contentType,
    redactionConfig: redactionConfig,
    maxBodyBytes: maxBodyBytes,
    jsonCeilingBytes: jsonCeilingBytes,
  );
  await _yieldToEventLoop();
  return result;
}

/// Searches [events] case-insensitively with chunked cooperative yields.
Future<List<BoyaEvent>> searchEventsCompute(
  List<BoyaEvent> events,
  String query,
) async {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) {
    return List<BoyaEvent>.from(events);
  }

  final matches = <BoyaEvent>[];
  for (var i = 0; i < events.length; i++) {
    if (i > 0 && i % _yieldChunkSize == 0) {
      await _yieldToEventLoop();
    }
    final event = events[i];
    if (matchesEventQuery(event, needle)) {
      matches.add(event);
    }
  }
  return matches;
}

/// Pretty-prints JSON [data] with cooperative yields around encoding/decoding.
Future<String> buildPrettyJsonCompute(Object? data) async {
  await _yieldToEventLoop();
  final formatted = buildPrettyJsonSync(data);
  await _yieldToEventLoop();
  return formatted;
}

/// Builds a redacted `cURL` command with a cooperative event-loop yield.
Future<String> buildCurlCommandCompute(HttpBoyaEvent event) async {
  await _yieldToEventLoop();
  return buildCurlCommandSync(event);
}

/// Builds a redacted text summary with chunked cooperative yields.
Future<String> buildTextSummaryCompute(List<BoyaEvent> events) async {
  final buffer = StringBuffer()
    ..writeln('# Boya Event Summary (${events.length} events)');
  for (var i = 0; i < events.length; i++) {
    if (i > 0 && i % _yieldChunkSize == 0) {
      await _yieldToEventLoop();
    }
    buffer.writeln(formatEventSummaryLine(events[i]));
  }
  return buffer.toString().trimRight();
}
