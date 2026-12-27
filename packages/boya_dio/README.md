# boya_dio

Dio `Interceptor` adapter for **Boya** (*Flutter In-App HTTP Inspector & Unified Event Logger*).

## Planned Scope (`v0.1.0`)

- Thin `BoyaDioInterceptor` depending only on `boya_core` and `dio`.
- Retry-safe unique event IDs and `Expando<Stopwatch>` duration tracking.
- Binary/stream bypass and metadata-only `FormData` extraction.
- Race-safe `pending` body shell patching for payloads larger than `50 KiB`.

## Installation

```yaml
dependencies:
  boya_dio: ^0.1.0
```

## Status

Workspace scaffold (`0.1.0`). Implementation follows in the next phase.
