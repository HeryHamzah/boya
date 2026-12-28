# boya_dio

Thin `Interceptor` adapter connecting **Dio** to **Boya** (*Flutter In-App HTTP Inspector & Unified Event Logger*).

Depends only on `boya_core` and `dio`.

## Features

- **Retry-safe event identity:** Generates a fresh `eventId` on every `onRequest`, stores only the primitive `'_boya_id'` string in `options.extra`, and tracks duration via `Expando<Stopwatch>` keyed to `RequestOptions`.
- **Race-safe large body offload:** For request, response, or error bodies above `50 KiB`, stores a `BoyaBodyStatus.pending` shell synchronously (locking sequence number, timestamp, status code, duration, and headers), then patches only the body field via `updateHttpWith` once `BoyaCompute` finishes.
- **Pre-storage redaction & `toJson()` normalization:** Normalizes custom `toJson()` objects before isolate dispatch and redacts headers, URL userinfo, query parameters, and nested bodies before storage.
- **Binary, stream, and `FormData` safety:** Bypasses `ResponseType.stream`, `Stream<List<int>>`, and binary MIME types as `BoyaBodyStatus.skippedBinary`, and captures metadata only for `FormData` with sensitive fields redacted.
- **Release-mode inertness:** Short-circuits immediately when the resolved `BoyaController` is disabled, leaving `options.extra` untouched.

## Installation

```yaml
dependencies:
  boya_core: ^0.1.0
  boya_dio: ^0.1.0
  dio: ^5.11.1
```

## Quick Start

```dart
import 'package:boya_core/boya_core.dart';
import 'package:boya_dio/boya_dio.dart';
import 'package:dio/dio.dart';

void main() {
  Boya.init(config: const BoyaConfig(enabled: true));

  final dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
  // Register BoyaDioInterceptor after auth/header interceptors so finalized
  // outgoing headers are captured and redacted before storage.
  dio.interceptors.add(BoyaDioInterceptor());

  // Or pass an explicit controller via DI:
  // dio.interceptors.add(BoyaDioInterceptor(controller: myController));
}
```

## Platform Support

Supports **Android**, **iOS**, **Linux**, **macOS**, **Windows**, and **Web** (Wasm-ready).

## License

MIT — see [LICENSE](LICENSE).
