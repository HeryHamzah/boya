import '../constants.dart';
import '../models/boya_event.dart';
import '../models/boya_payload.dart';
import '../redaction/boya_redaction_config.dart';
import 'boya_compute_web.dart'
    if (dart.library.isolate) 'boya_compute_isolate.dart' as impl;

/// Pure-Dart compute dispatcher safe for VM, Flutter Web, and Wasm targets.
///
/// Uses a Dart conditional import (`if (dart.library.isolate)`) to run heavy
/// parsing, redaction, search, and formatting inside `Isolate.run` on VM
/// platforms while falling back to cooperative yields and chunked loops on
/// Web/Wasm without referencing `kIsWeb` or any Flutter dependency.
final class BoyaCompute {
  const BoyaCompute._();

  /// Executes [callback] with [message] via isolate or cooperative fallback.
  static Future<R> run<M, R>(R Function(M message) callback, M message) {
    return impl.runCompute(callback, message);
  }

  /// Redacts and bounds [rawBody] into a [BoyaPayload].
  static Future<BoyaPayload> processBody({
    required Object? rawBody,
    String? contentType,
    BoyaRedactionConfig redactionConfig = const BoyaRedactionConfig(),
    int maxBodyBytes = BoyaConstants.maxBodyBytes,
    int jsonCeilingBytes = BoyaConstants.maxJsonParseCeilingBytes,
  }) {
    return impl.processBodyCompute(
      rawBody: rawBody,
      contentType: contentType,
      redactionConfig: redactionConfig,
      maxBodyBytes: maxBodyBytes,
      jsonCeilingBytes: jsonCeilingBytes,
    );
  }

  /// Returns events matching [query] case-insensitively across key fields.
  static Future<List<BoyaEvent>> searchEvents(
    List<BoyaEvent> events,
    String query,
  ) {
    return impl.searchEventsCompute(events, query);
  }

  /// Formats [data] as indented JSON, falling back to raw text on parse error.
  static Future<String> buildPrettyJson(Object? data) {
    return impl.buildPrettyJsonCompute(data);
  }

  /// Builds a shell-escaped `cURL` command from a redacted [HttpBoyaEvent].
  static Future<String> buildCurlCommand(HttpBoyaEvent event) {
    return impl.buildCurlCommandCompute(event);
  }

  /// Formats a concise redacted text/Markdown summary for [events].
  static Future<String> buildTextSummary(List<BoyaEvent> events) {
    return impl.buildTextSummaryCompute(events);
  }
}
