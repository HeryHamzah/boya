# boya_core

Pure Dart core engine for **Boya** (*Flutter In-App HTTP Inspector & Unified Event Logger*).

Zero third-party runtime dependencies, no Flutter SDK dependency, and full support for VM, Desktop, Web, and Wasm targets via conditional imports.

## Features

- **Sealed event schema (`BoyaEvent`):** `HttpBoyaEvent`, `ErrorBoyaEvent`, `RouteBoyaEvent`, `StateBoyaEvent`, and `LogBoyaEvent`.
- **Memory-bounded storage (`InMemoryRingBufferStorage`):** `LinkedHashMap` ring buffer with hybrid limits (`maxCapacity = 500`, `maxTotalBytes = 16 MiB`), atomic `updateWith`, self-eviction protection for the updated ID, async broadcast `updates`, and safe `dispose()`.
- **Pre-storage redaction (`BoyaRedactor`):** Normalized exact key matching (lowercased, `-`/`_` stripped) across headers, URL userinfo & query parameters, nested JSON, `FormData.fields`, log metadata, and `Route.arguments`, plus linear anti-ReDoS regex fallback (including unquoted Dart/Freezed/Equatable `key: value`), cycle guard, and `maxDepth = 20`.
- **UTF-8-safe payload bounds (`BoyaPayload`):** `pending`, `captured`, `skippedBinary`, and `failed` statuses with separate `1 MiB` request/response truncation on valid UTF-8 boundaries and binary/stream MIME classification.
- **Pure-Dart compute offload (`BoyaCompute`):** Uses `if (dart.library.isolate)` (`Isolate.run` on VM/Desktop/Mobile, cooperative yields and chunked loops on Web/Wasm) for payload redaction, full-text search, JSON formatting, cURL generation, and text summaries.
- **Release-mode inertness:** Defaults to `NoOpBoyaController` before `Boya.init()` or when `enabled: false`, short-circuiting without allocations or redaction.

## Installation

```yaml
dependencies:
  boya_core: ^0.1.0
```

## Quick Start

```dart
import 'package:boya_core/boya_core.dart';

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

  boya.record(
    HttpBoyaEvent(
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
    ),
  );

  final summary = await BoyaCompute.buildTextSummary(boya.storage.getAll());
  print(summary);

  Boya.reset();
}
```

For dependency-injected usage without the global singleton, call `BoyaController.create(config: const BoyaConfig(enabled: true))`.

## Platform Support

Supports **Android**, **iOS**, **Linux**, **macOS**, **Windows**, and **Web** (Wasm-ready).

## License

MIT — see [LICENSE](LICENSE).
