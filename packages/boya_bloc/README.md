# boya_bloc

Thin `BlocObserver` adapter connecting **BLoC** and **Cubit** to **Boya** (*Flutter In-App HTTP Inspector & Unified Event Logger*).

Depends only on `boya_core` and `bloc`.

## Features

- **Unified lifecycle & state logging:** Records `onCreate`, `onEvent`, `onChange`, `onTransition`, `onError`, and optional `onClose` events into `BoyaController`.
- **Sensible noise defaults:** `logClose` and `logChangeForBloc` default to `false` to avoid duplicating `Bloc` transitions already captured by `onTransition`, while `Cubit` changes are recorded via `onChange`.
- **Safe delegate chaining:** Forwards every callback (`onCreate`, `onEvent`, `onChange`, `onTransition`, `onError`, `onDone`, `onClose`) unconditionally to an optional `delegate` observer, even when Boya capture is disabled.
- **Pre-storage redaction:** Relies on `boya_core`'s linear anti-ReDoS regex redaction to sanitize sensitive keys in Dart/Freezed/Equatable `toString()` output (for example `accessToken: ...`, `password: ...`).

## Installation

```yaml
dependencies:
  bloc: ^9.2.2
  boya_bloc: ^0.1.0
  boya_core: ^0.1.0
```

## Quick Start

```dart
import 'package:bloc/bloc.dart';
import 'package:boya_bloc/boya_bloc.dart';
import 'package:boya_core/boya_core.dart';

void main() {
  Boya.init(config: const BoyaConfig(enabled: true));

  Bloc.observer = BoyaBlocObserver(
    delegate: Bloc.observer,
    config: const BoyaBlocConfig(
      logCreate: true,
      logEvent: true,
      logChange: true,
      logTransition: true,
      logError: true,
      logClose: false,
      logChangeForBloc: false,
    ),
  );
}
```

## Platform Support

Supports **Android**, **iOS**, **Linux**, **macOS**, **Windows**, and **Web** (Wasm-ready).

## License

MIT — see [LICENSE](LICENSE).
