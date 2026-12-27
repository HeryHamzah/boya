# boya_core

Pure Dart core engine for **Boya** (*Flutter In-App HTTP Inspector & Unified Event Logger*).

## Planned Scope (`v0.1.0`)

- Sealed `BoyaEvent` schema (`HttpBoyaEvent`, `ErrorBoyaEvent`, `RouteBoyaEvent`, `StateBoyaEvent`, `LogBoyaEvent`).
- Memory-bounded `InMemoryRingBufferStorage` (`maxCapacity = 500`, `maxTotalBytes = 16 MiB`).
- Pre-storage `BoyaRedactor` with normalized exact key matching and anti-ReDoS fallback regex.
- Pure Dart `BoyaCompute` using conditional imports for VM isolates and Web/Wasm cooperative fallback.
- Dual DI/singleton controller API (`BoyaController`, `NoOpBoyaController`, `Boya.instance`).

## Installation

```yaml
dependencies:
  boya_core: ^0.1.0
```

## Status

Workspace scaffold (`0.1.0`). Implementation follows in the next phase.
