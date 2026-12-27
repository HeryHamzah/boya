# boya_example

Integrated offline-safe demo Flutter application showcasing `boya_core`,
`boya_dio`, `boya_bloc`, and `boya_flutter` together with `dio`, `flutter_bloc`,
and `go_router`.

## Included Scenarios

- **HTTP tab (`branch-http`):**
  - `200 OK`, `401 -> Retry -> 200` (distinct event IDs), `500` error (unread bubble badge), slow request (`> 2s` amber clock).
  - `~500 KB` JSON with nested tokens (pending shell + off-thread `BoyaCompute` redaction + lazy `BoyaJsonViewer`).
  - `ResponseType.stream` SSE bypass and `image/png` binary bypass (`BoyaBodyStatus.skippedBinary`).
  - `FormData` upload metadata with redacted sensitive fields.
  - Sensitive userinfo, query parameters, request/response headers, and nested bodies.
  - Sub-route push (`/http/detail`) for verifying `StatefulShellRoute` + Back button handling.
- **State & Tools tab (`branch-state`):**
  - `AuthBloc` transition with unquoted sensitive keys in `toString()` (anti-ReDoS regex redaction) and `CounterCubit` updates.
  - `PopupRoute` dialog (`/demo-dialog`) with redacted route arguments and sub-route push (`/state/detail`).
  - `FlutterError.reportError`, manual `Boya.instance.recordError`, and `info`/`warning`/`error` logs with redacted metadata.
- **Shell controls:** Dark/Light brightness toggle and manual `BoyaOverlay.open(context)` button alongside the draggable floating bubble.

## Manual Testing Notes

This directory intentionally omits generated platform runner folders (`ios/`,
`android/`, `web/`, etc.) to keep the monorepo lightweight. To run manually on
a simulator, Chrome, or release build, generate the runners you need inside
`examples/boya_example` first (for example `flutter create . --platforms=ios,android,web`).

```bash
cd examples/boya_example

# iOS / Android simulator (debug: Boya enabled)
flutter run

# Chrome / Web (verifies conditional import fallback without Isolate.run)
flutter run -d chrome

# Release mode (verifies BoyaConfig(enabled: kDebugMode) -> NoOpBoyaController, no bubble)
flutter run --release
```

## Profile Frame-Budget Check (Physical Mid-Range Device)

Headless widget tests verify redaction correctness, pending-shell race safety,
and bounded lazy widget rendering, but cannot substitute for hardware GPU frame
timing. Verify `< 16ms` frames manually in profile mode:

```bash
cd examples/boya_example
flutter run --profile
```

1. Open the emitted **Dart DevTools** URL and switch to the **Performance** tab.
2. Tap **500 KB JSON (Nested Tokens)** in the **HTTP** tab.
3. Open the Boya inspector, open the captured `/v1/catalog/large` response, expand `items`, scroll rapidly, and toggle **Raw**.
4. Confirm UI and raster frame timings stay comfortably within the `16.6ms` (`60 FPS`) frame budget with no shader or isolate-induced jank.

## Automated Tests

```bash
flutter test examples/boya_example
```
