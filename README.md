# Boya

**Flutter In-App HTTP Inspector & Unified Event Logger.**

Boya brings HTTP inspection and unified observability (errors/crashes, route transitions, BLoC/Cubit state changes, and custom logs) into one chronological **Unified Timeline** — with a zero-bloat modular architecture, pre-storage redaction, bounded ring-buffer memory, pure-Dart isolate/Web compute offloading, and release-mode inertness.

## Packages (MVP `v0.1.0`)

| Package | Folder | pub.dev | Description |
| :--- | :--- | :--- | :--- |
| **`boya_core`** | [`packages/boya_core`](packages/boya_core) | [![pub package](https://img.shields.io/pub/v/boya_core.svg)](https://pub.dev/packages/boya_core) | Pure Dart engine (zero third-party runtime deps): sealed `BoyaEvent` schema, hybrid `InMemoryRingBufferStorage` (`500` events / `16 MiB`), pre-storage `BoyaRedactor`, conditional-import `BoyaCompute`, and `NoOpBoyaController`. |
| **`boya_dio`** | [`packages/boya_dio`](packages/boya_dio) | [![pub package](https://img.shields.io/pub/v/boya_dio.svg)](https://pub.dev/packages/boya_dio) | Thin `Dio` interceptor with retry-safe event IDs, `Expando<Stopwatch>` duration tracking, binary/stream bypass, `FormData` metadata capture, and race-safe `pending` body patching above `50 KiB`. |
| **`boya_bloc`** | [`packages/boya_bloc`](packages/boya_bloc) | [![pub package](https://img.shields.io/pub/v/boya_bloc.svg)](https://pub.dev/packages/boya_bloc) | Thin `BlocObserver` adapter for BLoC and Cubit with granular toggles (`BoyaBlocConfig`) and unconditional `delegate` forwarding. |
| **`boya_flutter`** | [`packages/boya_flutter`](packages/boya_flutter) | [![pub package](https://img.shields.io/pub/v/boya_flutter.svg)](https://pub.dev/packages/boya_flutter) | Adaptive Material 3 overlay (`BoyaOverlay`), draggable floating bubble, throttled `UnifiedTimelineScreen`, lazy `BoyaJsonViewer`, `HttpDetailScreen` (**Copy cURL** / **Copy Summary**), `BoyaRouteObserver`, and idempotent `BoyaErrorHandler`. |

See [`examples/boya_example`](examples/boya_example) for a complete offline-safe demo app combining `dio`, `flutter_bloc`, and `go_router` (`StatefulShellRoute`).

## Quick Start (< 5 Minutes)

### 1. Add dependencies

```yaml
dependencies:
  boya_core: ^0.1.0
  boya_flutter: ^0.1.0
  # Add only the adapters your app uses:
  boya_dio: ^0.1.0
  boya_bloc: ^0.1.0

flutter:
  uses-material-design: true
```

> `uses-material-design: true` is required in the host app so Boya's Material icons render properly.

### 2. Wire Boya in `main.dart`

```dart
import 'package:bloc/bloc.dart';
import 'package:boya_bloc/boya_bloc.dart';
import 'package:boya_core/boya_core.dart';
import 'package:boya_dio/boya_dio.dart';
import 'package:boya_flutter/boya_flutter.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();

  // Disabled automatically in release builds (NoOpBoyaController).
  final controller = Boya.init(
    config: const BoyaConfig(enabled: kDebugMode),
  );
  BoyaErrorHandler.install(controller);
  Bloc.observer = BoyaBlocObserver();

  // Register BoyaDioInterceptor after auth/header interceptors.
  final dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
  dio.interceptors.add(BoyaDioInterceptor());

  runApp(MyApp(controller: controller));
}

class MyApp extends StatelessWidget {
  const MyApp({required this.controller, super.key});

  final BoyaController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorObservers: <NavigatorObserver>[
        BoyaRouteObserver(controller: controller, navigatorScope: 'root'),
      ],
      builder: (context, child) => BoyaOverlay(
        controller: controller,
        child: child ?? const SizedBox.shrink(),
      ),
      home: Builder(
        builder: (context) => Scaffold(
          appBar: AppBar(title: const Text('My App')),
          body: Center(
            child: ElevatedButton(
              onPressed: () => BoyaOverlay.open(context),
              child: const Text('Open Boya Inspector'),
            ),
          ),
        ),
      ),
    );
  }
}
```

When using `go_router` with `ShellRoute` or `StatefulShellRoute`, attach a separate `BoyaRouteObserver(navigatorScope: ...)` to each `Navigator` (`GoRouter`, `StatefulShellBranch`).

## Platform Support & Quality

All four packages support **Android**, **iOS**, **Linux**, **macOS**, **Windows**, and **Web** (Wasm-ready).
- Pure-Dart core (`boya_core`) uses conditional imports (`if (dart.library.isolate)`) with zero `kIsWeb` or `dart:io` leaks.
- UI (`boya_flutter`) uses built-in Flutter primitives only (no external state-management or sensor plugin dependencies).

## Roadmap

### `v0.2.0` — Ecosystem Expansion
- Additional adapters: `boya_http`, `boya_riverpod`, and `boya_shake` (opt-in shake-to-open trigger).
- Opt-in image preview (`captureImages`), **Request Replay**, **Export HAR**, and **One-Tap Bug Report Bundle** (OS Share Sheet).

### `v1.0.0` — Stability & Diagnostics
- Duplicate request (N+1) detection, side-by-side request diff, and expanded Material 3 customization.

## Local Development

Managed with **Dart Pub Workspaces** and **Melos `8.x`**:

```bash
dart pub get
dart run melos run format:check
dart run melos run analyze
dart run melos run test
```

## License

MIT — see [LICENSE](LICENSE).
