## 0.1.0

- Initial release of `boya_core` (pure Dart core engine for Boya).
- Added sealed `BoyaEvent` models, `BoyaPayload` lifecycle states, and `BoyaConfig` / `BoyaConstants`.
- Added UTF-8-boundary truncation utilities and binary/stream MIME classification helpers.
- Added pre-storage `BoyaRedactor` with normalized exact key matching, `5 MiB` JSON ceiling, cycle/depth guards, and anti-ReDoS fallback regex.
- Added `BoyaStorage` and hybrid-bounded `InMemoryRingBufferStorage` (`maxCapacity = 500`, `maxTotalBytes = 16 MiB`) with atomic `updateWith` and safe `dispose()`.
- Added pure-Dart `BoyaCompute` with conditional `dart.library.isolate` dispatch for VM/Web/Wasm.
- Added `BoyaController`, `ActiveBoyaController`, `NoOpBoyaController`, and `Boya` singleton API.
