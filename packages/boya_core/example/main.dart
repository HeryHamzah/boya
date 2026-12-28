import 'package:boya_core/boya_core.dart';

/// Minimal usage example demonstrating `boya_core` redaction and logging.
Future<void> main() async {
  final boya = Boya.init(config: const BoyaConfig(enabled: true));

  boya.info(
    'Session initialized',
    tag: 'auth',
    metadata: const {'user': 'alice', 'access_token': 'secret-token'},
  );

  final payload = await BoyaCompute.processBody(
    rawBody: '{"email":"alice@example.com","password":"hidden"}',
    contentType: 'application/json',
  );

  final event = HttpBoyaEvent(
    id: boya.generateId(),
    sequenceNumber: boya.nextSequence(),
    timestampUtc: DateTime.now().toUtc(),
    level: BoyaEventLevel.info,
    method: 'POST',
    url: Uri.parse('https://api.example.com/login?api_key=raw-key'),
    statusCode: 200,
    durationMs: 85,
    requestHeaders: const {'authorization': 'Bearer raw-token'},
    responseHeaders: const {'content-type': 'application/json'},
    requestBody: payload,
    isCompleted: true,
  );
  boya.record(event);

  final summary = await BoyaCompute.buildTextSummary(boya.storage.getAll());
  if (summary.isEmpty) {
    throw StateError('Expected non-empty summary.');
  }

  Boya.reset();
}
