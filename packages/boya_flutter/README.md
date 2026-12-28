# boya_flutter

Flutter in-app inspector UI, route observer, and error handler for **Boya** (*Flutter In-App HTTP Inspector & Unified Event Logger*).

Uses only built-in Flutter primitives (`ValueNotifier`, `ChangeNotifier`, `ListenableBuilder`, `StreamBuilder`) with zero external state-management or sensor plugin dependencies.

## Features

- **Isolated overlay (`BoyaOverlay`):** Designed for `MaterialApp.builder` or `MaterialApp.router`'s `builder` without requiring a `navigatorKey`. Keeps the host `child` in a fixed `Stack` slot (never reparented), blocks host pointers/semantics/focus while open, and handles system Back cleanly alongside `go_router` and `StatefulShellRoute`.
- **Draggable floating bubble:** Compact `48x48dp` bubble snapping to horizontal edges within `MediaQuery.padding`, showing a red unread badge for errors and HTTP `5xx` responses, hidden automatically when the inspector is open.
- **Release-mode inertness:** When `controller.isEnabled` is `false`, returns `child` directly with no `Stack`, bubble, or `WidgetsBindingObserver`.
- **Unified Timeline (`UnifiedTimelineScreen`):** Throttled (`~100ms`) stream updates, `150ms` debounced search via `BoyaCompute`, category filter chips with counts, slow-request indicators, **Copy Summary**, **Clear All**, and responsive single-pane (`< 720dp`) / master-detail (`>= 720dp`) layouts.
- **HTTP & Non-HTTP detail views:** `HttpDetailScreen` (`Overview`, `Request`, `Response`, decoded redacted query parameters, **Copy cURL**, **Copy URL**, **Copy Summary**), plus `EventDetailView` for Error, State, Route, and Log events.
- **Lazy JSON viewer (`BoyaJsonViewer`):** `ListView.builder` over expanded nodes only, **Tree / Raw** toggle, copy node / copy all, isolate parsing via `BoyaCompute` for payloads `> 50 KiB`, and banners for `pending`, `failed`, `skippedBinary`, and truncated payloads.
- **Route & error capture:** `BoyaRouteObserver` (with `navigatorScope` and `trackPopupRoutes`) and idempotent `BoyaErrorHandler` (with `identical`-guarded `detach()` that becomes a pass-through if wrapped by another SDK).
- **Adaptive Material 3 theme (`BoyaTheme`):** Dark and light token sets following host brightness by default (overridable via `themeMode`).

## Installation

```yaml
dependencies:
  boya_core: ^0.1.0
  boya_flutter: ^0.1.0
```

> **Important:** Make sure your **host application's** `pubspec.yaml` enables Material icons so Boya's toolbar, bubble, and tree viewer icons render instead of missing-glyph placeholders:
>
> ```yaml
> flutter:
>   uses-material-design: true
> ```

## Quick Start

```dart
import 'package:boya_core/boya_core.dart';
import 'package:boya_flutter/boya_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

void main() {
  final controller = Boya.init(
    config: const BoyaConfig(enabled: kDebugMode),
  );
  BoyaErrorHandler.install(controller);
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

## Platform Support

Supports **Android**, **iOS**, **Linux**, **macOS**, **Windows**, and **Web** (Wasm-ready).

## License

MIT — see [LICENSE](LICENSE).
