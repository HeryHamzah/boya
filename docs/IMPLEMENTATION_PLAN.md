# Boya MVP v0.1.0 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Deliver Boya MVP `v0.1.0` — a modular, pure-Dart-core, memory-bounded, pre-storage-redacted Flutter HTTP Inspector & Unified Event Logger across `boya_core`, `boya_dio`, `boya_bloc`, `boya_flutter`, and `examples/boya_example`, targeting `160/160` pub points per publishable package.

**Architecture:** Native Dart Pub Workspaces monorepo orchestrated with Melos (`melos:` in root `pubspec.yaml`). `boya_core` (pure Dart, zero third-party runtime deps) provides the sealed event schema, hybrid ring-buffer storage, pre-storage `BoyaRedactor`, conditional-import `BoyaCompute`, and dual singleton/DI controller API; thin adapters (`boya_dio`, `boya_bloc`) emit events with race-safe `pending` shells; `boya_flutter` renders an isolated-`Navigator` Material 3 overlay (`ValueNotifier`/`ChangeNotifier` only) with `UnifiedTimeline`, `BoyaJsonViewer`, `HttpDetailScreen`, `BoyaRouteObserver`, and `BoyaErrorHandler`.

**Tech Stack:** Dart SDK `>=3.6.0 <4.0.0` (local: `3.14.4`), Flutter `>=3.27.0` (local: `3.50.4`), Dart Pub Workspaces, Melos (`8.11.1` installed globally), `dio` (`^5.11.1`), `bloc` (`^9.2.3`), `flutter_bloc` (`^9.1.4`, example only), `go_router` (`^18.2.1`, example & overlay test), `lints` (`^6.1.0`), `flutter_lints` (`^6.0.0`), `test` (`^1.34.0`), `pana` (`0.23.20` installed globally).

**Spec:** [AGENTS.md](../AGENTS.md), [PRD.md](PRD.md), [TECH_SPEC.md](TECH_SPEC.md), [DESIGN.md](DESIGN.md)

---

## Global Constraints

- SDK minimum: Dart `>=3.6.0 <4.0.0` (`sdk: ^3.6.0`), Flutter `>=3.27.0` (`flutter: '>=3.27.0'`).
- Execution order: `Monorepo Bootstrap` → `boya_core` → `boya_dio` & `boya_bloc` → `boya_flutter` → `examples/boya_example`.
- MVP `v0.1.0` scope: strictly `packages/boya_core`, `packages/boya_dio`, `packages/boya_bloc`, `packages/boya_flutter`, and `examples/boya_example` (each publishable package also carries a minimal `packages/<pkg>/example/main.dart` required by `pana`).
- `boya_core` is pure Dart: **no** Flutter SDK dependency, **no** third-party packages in `dependencies:` (`dev_dependencies:` may contain `test`, `lints`), **no** `kIsWeb`, **no** direct `dart:io` imports in cross-platform files.
- `boya_flutter` **must not** import or depend on `flutter_bloc`, `bloc`, `riverpod`, `flutter_riverpod`, `provider`, `get`, or `sensors_plus`. Use Flutter primitives only (`ValueNotifier`, `ChangeNotifier`, `ListenableBuilder`, `StreamBuilder`).
- Thin adapters: `boya_dio` depends only on `boya_core` and `dio`; `boya_bloc` depends only on `boya_core` and `bloc`.
- Single MVP constants: `maxCapacity = 500`, `maxTotalBytes = 16 MiB (16 * 1024 * 1024)`, `maxBodyBytes = 1 MiB (1024 * 1024)` separate for request & response, `isolateThresholdBytes = 50 KiB (50 * 1024)`, `maxJsonParseCeilingBytes = 5 MiB (5 * 1024 * 1024)`, `maxNonHttpTextBytes = 32 KiB (32 * 1024)`, `maxRedactionDepth = 20`.
- Default redacted keys (normalized exact match — lowercase, strip `-` and `_`): `authorization`, `cookie`, `set-cookie`, `x-api-key`, `api-key`, `proxy-authorization`, `password`, `token`, `access-token`, `refresh-token`, `id-token`, `secret`, `client-secret`, `credit-card`, `card-number`, `cvv`, `ssn`.
- Binary/stream bypass denylist (MVP `v0.1.0`, no image preview): `application/octet-stream`, `video/*`, `audio/*`, `image/*`, `application/pdf`, `application/zip`, `font/*`, `text/event-stream`, plus `ResponseType.stream` and `Stream<List<int>>`.
- Release-mode inertness: `enabled: false` selects `NoOpBoyaController`; all methods short-circuit without payload allocation or redaction.
- Strict barrel exports: all internals under `lib/src/`; public API exported solely through `lib/<package_name>.dart`; no cross-package `package:*/src/*` imports.
- Quality gates: `dartdoc` on 100% of public symbols, `dart format --output=none --set-exit-if-changed .`, `melos run analyze` (`dart analyze --fatal-infos`), `melos run test`, `boya_core` coverage `>= 85%`, `dart pub publish --dry-run`, and `pana` target `160/160` pub points on all 4 packages.
- Deferred to `v0.2.0` / `v1.0.0` (out of scope): `boya_http`, `boya_riverpod`, `boya_shake`, image preview (`captureImages`), Request Replay, Export HAR, OS Share Sheet / One-Tap Bug Report Bundle, XML tree parser, duplicate N+1 detection, disk persistence.

## Spec & Tooling Decisions (Approved)

> [!NOTE]
> Per `AGENTS.md` §6, four discrepancies between docs and the installed toolchain were resolved and approved before execution:

1. **`examples/boya_example` vs `example/`:** Use `examples/boya_example` for the integrated demo app and minimal `packages/<pkg>/example/main.dart` inside each package for `pana`.
2. **Melos `8.11.1` config format & Dart SDK constraint:** Use Melos `8.11.1` with a `melos:` block in root `pubspec.yaml` (no `melos.yaml`), root `sdk: ^3.9.0`, and keep all 4 publishable packages at `sdk: ^3.6.0`. *(During Task 2, explicitly verify dependency SDK constraints against `^3.6.0` — do not rely solely on local Dart `3.14.4` `dart pub get`.)*
3. **`pana 0.23.20` CLI flags:** Use `pana --project-root . --exit-code-threshold 0 packages/<pkg>` (no `--no-warning` flag exists in `pana 0.23.20`).
4. **Copy Summary in MVP:** Use **Copy Summary** via `Clipboard.setData` (zero external plugins, safe across all 6 platforms); *OS Share Sheet* / *One-Tap Bug Report Bundle* stay deferred to `v0.2.0`, and non-JSON/XML payloads render in Raw Text fallback inside `BoyaJsonViewer`.

## Review Focus

1. **Secret straddling the `1 MiB` truncation boundary in non-JSON / `> 5 MiB` payloads:** e.g., `password=supersecretvalue` starts just before byte `1048576` and crosses it — regex must run on a truncated slice plus small overlap buffer before trimming back to `1 MiB` so a partial secret never leaks. *(Pinned in Task 5: `redacts secret straddling 1 MiB truncation boundary`.)*
2. **Multi-byte UTF-8 code points (emoji / CJK / accented chars) split at `1 MiB` or `32 KiB`:** naive byte slicing corrupts UTF-8 or emits `U+FFFD`; truncation must back up to the last complete rune boundary. *(Pinned in Task 4: `truncates multi-byte UTF-8 without splitting code points`.)*
3. **Out-of-order async completion in `boya_dio`:** when `onResponse` completes synchronously before a slow `onRequest` `BoyaCompute` finishes redacting a `> 50 KiB` request body, the late `onRequest` patch must update **only** `requestBody` via `updateWith` without overwriting `isCompleted`, `statusCode`, `durationMs`, or `responseBody`. *(Pinned in Task 10: `late onRequest pending patch does not clobber completed response`.)*
4. **Third-party crash SDK wrapping error handlers after `BoyaErrorHandler.install()`:** calling `detach()` must check `identical` and convert Boya's wrapper into a pass-through (keeping the outer SDK intact and re-activating cleanly if `install()` is called again) instead of clobbering `FlutterError.onError` / `PlatformDispatcher.instance.onError`. *(Pinned in Task 13: `detach switches to pass-through when wrapped by another SDK`.)*
5. **Storage `updateWith` self-eviction & re-entrant stream listener:** growing a stored event past `maxTotalBytes` must evict older events while protecting target `id` from self-eviction (allowing ≥ 1 event > budget), and a listener calling `add()` during `storage.updates` must not throw or overflow the stack (`broadcast(sync: false)`). *(Pinned in Task 6: `updateWith protects target id from self-eviction` and `async broadcast stream tolerates re-entrant add in listener`.)*

---

## File Structure Map

```text
boya/
├── pubspec.yaml                                         # Task 1: workspace + melos scripts
├── analysis_options.yaml                                # Task 1: shared strict lints
├── packages/
│   ├── boya_core/                                       # Tasks 2–8 (Pure Dart)
│   │   ├── pubspec.yaml, analysis_options.yaml, README.md, CHANGELOG.md, LICENSE
│   │   ├── example/main.dart
│   │   ├── lib/
│   │   │   ├── boya_core.dart                           # Strict barrel export
│   │   │   └── src/
│   │   │       ├── constants.dart                       # Task 3
│   │   │       ├── models/boya_payload.dart             # Task 3
│   │   │       ├── models/boya_event.dart               # Task 3
│   │   │       ├── models/boya_config.dart              # Task 3
│   │   │       ├── utils/boya_text_utils.dart           # Task 4
│   │   │       ├── utils/boya_content_type.dart         # Task 4
│   │   │       ├── utils/boya_id_generator.dart         # Task 8
│   │   │       ├── redaction/boya_redaction_config.dart # Task 5
│   │   │       ├── redaction/boya_redactor.dart         # Task 5
│   │   │       ├── storage/boya_storage.dart            # Task 6
│   │   │       ├── storage/in_memory_ring_buffer_storage.dart # Task 6
│   │   │       ├── compute/boya_compute.dart            # Task 7
│   │   │       ├── compute/boya_compute_isolate.dart    # Task 7 (dart.library.isolate)
│   │   │       ├── compute/boya_compute_web.dart        # Task 7 (cooperative/chunked fallback)
│   │   │       ├── controller/boya_controller.dart      # Task 8
│   │   │       ├── controller/active_boya_controller.dart # Task 8
│   │   │       ├── controller/no_op_boya_controller.dart  # Task 8
│   │   │       └── controller/boya_singleton.dart       # Task 8
│   │   └── test/                                        # Mirrors lib/src/
│   ├── boya_dio/                                        # Tasks 2, 9–10
│   │   ├── pubspec.yaml, analysis_options.yaml, README.md, CHANGELOG.md, LICENSE
│   │   ├── example/main.dart
│   │   ├── lib/
│   │   │   ├── boya_dio.dart
│   │   │   └── src/
│   │   │       ├── boya_dio_normalizer.dart             # Task 9
│   │   │       └── boya_dio_interceptor.dart            # Task 10
│   │   └── test/
│   ├── boya_bloc/                                       # Tasks 2, 11
│   │   ├── pubspec.yaml, analysis_options.yaml, README.md, CHANGELOG.md, LICENSE
│   │   ├── example/main.dart
│   │   ├── lib/
│   │   │   ├── boya_bloc.dart
│   │   │   └── src/
│   │   │       ├── boya_bloc_config.dart                # Task 11
│   │   │       └── boya_bloc_observer.dart              # Task 11
│   │   └── test/
│   └── boya_flutter/                                    # Tasks 2, 12–17
│       ├── pubspec.yaml, analysis_options.yaml, README.md, CHANGELOG.md, LICENSE
│       ├── example/main.dart
│       ├── lib/
│       │   ├── boya_flutter.dart
│       │   └── src/
│       │       ├── theme/boya_theme.dart                # Task 12
│       │       ├── utils/boya_formatters.dart           # Task 12
│       │       ├── observers/boya_route_observer.dart   # Task 13
│       │       ├── observers/boya_error_handler.dart    # Task 13
│       │       ├── overlay/boya_overlay_controller.dart # Task 14
│       │       ├── overlay/boya_floating_bubble.dart    # Task 14
│       │       ├── overlay/boya_inspector_shell.dart    # Task 14
│       │       ├── overlay/boya_overlay.dart            # Task 14
│       │       ├── timeline/unified_timeline_controller.dart # Task 15
│       │       ├── timeline/event_list_tile.dart        # Task 15
│       │       ├── timeline/unified_timeline_screen.dart # Task 15
│       │       ├── widgets/boya_json_viewer.dart        # Task 16
│       │       ├── detail/http_detail_screen.dart       # Task 17
│       │       ├── detail/non_http_detail_screens.dart  # Task 17
│       │       └── detail/event_detail_view.dart        # Task 17
│       └── test/
└── examples/
    └── boya_example/                                    # Tasks 18–19
        ├── pubspec.yaml, analysis_options.yaml, README.md
        ├── lib/main.dart, lib/demo_router.dart, lib/demo_bloc.dart, lib/demo_api.dart, lib/demo_screens.dart
        └── test/widget_test.dart, test/large_json_perf_test.dart
```

---

## Fase 1 — Monorepo Bootstrap

### Task 1: Root Pub Workspace & Shared Strict Lint Config

**Files:**
- Create: `pubspec.yaml`
- Create: `analysis_options.yaml`

**Interfaces:**
- Consumes: none.
- Produces: workspace root declaring `workspace:` members `packages/boya_core`, `packages/boya_dio`, `packages/boya_bloc`, `packages/boya_flutter`, `examples/boya_example`; Melos scripts `format:check`, `analyze`, `test`; root strict analyzer rules.

- [ ] **Step 1: Create root `pubspec.yaml`**

  - `name: boya_workspace`, `publish_to: none`.
  - `environment: { sdk: ^3.9.0 }` (see Discrepancy #2; switch to `^3.6.0` + `melos: ^7.0.0` if Dart 3.6 root solving is required).
  - `workspace:` listing the 5 exact member paths above (added once Task 2 creates the directories, or run `dart pub get` at end of Task 2).
  - `dev_dependencies: { melos: ^8.11.1, lints: ^6.1.0 }`.
  - `melos.scripts`:
    - `format:check`: `dart format --output=none --set-exit-if-changed .`
    - `analyze`: `dart analyze --fatal-infos .`
    - `test`: runs `dart test` on non-Flutter packages (`--no-flutter`) and `flutter test` on Flutter packages (`--flutter`) via `melos exec --fail-fast`.

- [ ] **Step 2: Create root `analysis_options.yaml`**

  - `include: package:lints/recommended.yaml`.
  - `analyzer.language`: `strict-casts: true`, `strict-inference: true`, `strict-raw-types: true`.
  - Enable `public_member_api_docs`, `prefer_const_constructors`, `prefer_const_declarations`, `avoid_print`, `always_declare_return_types`, `unawaited_futures`, `cancel_subscriptions`, `close_sinks`.
  - Exclude `build/**`, `.dart_tool/**`.

- [ ] **Step 3: Validate YAML syntax**

  Run: `dart --version && melos --version`
  Expected: Dart `>=3.9.0` (local `3.14.4`), Melos `8.11.1`. (Full `dart pub get` executes in Task 2 once member manifests exist.)

- [ ] **Step 4: Commit**

  ```bash
  git add pubspec.yaml analysis_options.yaml
  git commit -m "chore: bootstrap pub workspace root and shared lint rules"
  ```

---

### Task 2: Package Scaffolds & `pub.dev` Metadata

**Files:**
- Create: `packages/boya_core/{pubspec.yaml,analysis_options.yaml,README.md,CHANGELOG.md,LICENSE,lib/boya_core.dart,example/main.dart}`
- Create: `packages/boya_dio/{pubspec.yaml,analysis_options.yaml,README.md,CHANGELOG.md,LICENSE,lib/boya_dio.dart,example/main.dart}`
- Create: `packages/boya_bloc/{pubspec.yaml,analysis_options.yaml,README.md,CHANGELOG.md,LICENSE,lib/boya_bloc.dart,example/main.dart}`
- Create: `packages/boya_flutter/{pubspec.yaml,analysis_options.yaml,README.md,CHANGELOG.md,LICENSE,lib/boya_flutter.dart,example/main.dart}`
- Create: `examples/boya_example/{pubspec.yaml,analysis_options.yaml,README.md,lib/main.dart}`

**Interfaces:**
- Consumes: Task 1 root `pubspec.yaml` and `analysis_options.yaml`.
- Produces: resolvable 5-member workspace with strict `pub.dev` metadata, zero-bloat dependency boundaries, and MIT `LICENSE` files.

- [ ] **Step 1: Author `pubspec.yaml` for each member with `resolution: workspace` and `version: 0.1.0`**

  - Common links for the 4 publishable packages: `repository: https://github.com/HeryHamzah/boya`, `issue_tracker: https://github.com/HeryHamzah/boya/issues`, `homepage: https://github.com/HeryHamzah/boya/tree/main/packages/<pkg>`, `topics:` (3–5 relevant topics each), and `description:` 60–180 chars starting capitalized and ending with a period.
  - `boya_core`: `environment: { sdk: ^3.6.0 }`, empty `dependencies:` (pure Dart), `dev_dependencies: { lints: ^6.1.0, test: ^1.34.0 }`.
  - `boya_dio`: `environment: { sdk: ^3.6.0 }`, `dependencies: { boya_core: ^0.1.0, dio: ^5.11.1 }`, `dev_dependencies: { lints: ^6.1.0, test: ^1.34.0 }`.
  - `boya_bloc`: `environment: { sdk: ^3.6.0 }`, `dependencies: { boya_core: ^0.1.0, bloc: ^9.2.3 }`, `dev_dependencies: { lints: ^6.1.0, test: ^1.34.0 }`.
  - `boya_flutter`: `environment: { sdk: ^3.6.0, flutter: '>=3.27.0' }`, `dependencies: { flutter: { sdk: flutter }, boya_core: ^0.1.0 }`, `dev_dependencies: { flutter_test: { sdk: flutter }, flutter_lints: ^6.0.0, go_router: ^18.2.1 }`.
  - **`sdk: ^3.6.0` compatibility check (mandatory):** Do **not** rely solely on local Dart `3.14.4` `dart pub get`. Check each chosen `dependencies` & `dev_dependencies` package's `environment.sdk` / `environment.flutter` on `pub.dev` (or resolved `pubspec.yaml` in `~/.pub-cache/hosted/pub.dev/`) to ensure every constraint in `boya_core`, `boya_dio`, `boya_bloc`, and `boya_flutter` actually permits Dart `>=3.6.0` and Flutter `>=3.27.0` (for example, adjusting `lints`, `test`, `dio`, `bloc`, `flutter_lints`, or `go_router` lower/major bounds if a newer version raised its SDK floor).
  - `examples/boya_example`: `publish_to: none`, `environment: { sdk: ^3.6.0, flutter: '>=3.27.0' }`, depends on `boya_core`, `boya_dio`, `boya_bloc`, `boya_flutter`, `dio`, `flutter_bloc: ^9.1.4`, `go_router: ^18.2.1`.

- [ ] **Step 2: Author `analysis_options.yaml`, `README.md`, `CHANGELOG.md`, `LICENSE`, barrel stubs, and minimal `example/main.dart`**

  - Pure Dart `analysis_options.yaml` includes `../../analysis_options.yaml`; Flutter packages include `package:flutter_lints/flutter.yaml` plus the same strict rules from root (verify `public_member_api_docs`, `prefer_const_constructors`, `avoid_print`).
  - Library-level `///` doc comment in each `lib/<pkg>.dart`.
  - Full MIT license text in each `LICENSE`; `## 0.1.0` bullet in each `CHANGELOG.md`.

- [ ] **Step 3: Bootstrap workspace & verify clean analysis + format**

  Run: `dart pub get && melos run format:check && melos run analyze`
  Expected: Exit code `0`, zero warnings/infos across all 5 workspace members. Confirm `boya_core` has zero entries under `dependencies:`.

- [ ] **Step 4: Commit**

  ```bash
  git add packages examples pubspec.lock
  git commit -m "chore: scaffold boya packages and example workspace members"
  ```

---

## Fase 2 — `boya_core` (TDD)

### Task 3: Constants, `BoyaPayload`, Sealed `BoyaEvent`, & `BoyaConfig`

**Files:**
- Create: `packages/boya_core/lib/src/constants.dart`
- Create: `packages/boya_core/lib/src/models/boya_payload.dart`
- Create: `packages/boya_core/lib/src/models/boya_event.dart`
- Create: `packages/boya_core/lib/src/redaction/boya_redaction_config.dart`
- Create: `packages/boya_core/lib/src/models/boya_config.dart`
- Modify: `packages/boya_core/lib/boya_core.dart`
- Test: `packages/boya_core/test/models/boya_event_test.dart`

**Interfaces:**
- Consumes: none (pure Dart stdlib).
- Produces:
  - `BoyaConstants` (`maxCapacity = 500`, `maxTotalBytes = 16 * 1024 * 1024`, `maxBodyBytes = 1024 * 1024`, `isolateThresholdBytes = 50 * 1024`, `maxJsonParseCeilingBytes = 5 * 1024 * 1024`, `maxNonHttpTextBytes = 32 * 1024`, `maxRedactionDepth = 20`, `redactedValue = '[REDACTED]'`, `circularRedactedValue = '[CIRCULAR_REDACTED]'`, `maxDepthRedactedValue = '[MAX_DEPTH_REDACTED]'`, `defaultSlowRequestThreshold = Duration(seconds: 2)`).
  - `enum BoyaBodyStatus { pending, captured, skippedBinary, failed }`.
  - `final class BoyaPayload` with named constructors `.pending({String? contentType, int? originalByteLength})`, `.captured({required Object? data, required int capturedByteLength, required int originalByteLength, bool isTruncated = false, String? contentType})`, `.skippedBinary({String? contentType, int? originalByteLength})`, `.failed({required String errorReason, String? contentType, int? originalByteLength})`, and getters `status`, `data`, `contentType`, `capturedByteLength`, `originalByteLength`, `isTruncated`, `errorReason`.
  - `enum BoyaEventLevel { debug, info, warning, error, critical }`.
  - `enum BoyaErrorSource { flutterError, platformDispatcher, manual, zone }`.
  - `enum BoyaRouteAction { push, pop, replace, remove }`.
  - `enum BoyaRouteType { page, popup, other }`.
  - `enum BoyaStateObserverType { bloc, cubit, riverpod }`.
  - `sealed class BoyaEvent` (`id`, `sequenceNumber`, `timestampUtc`, `level`) + `HttpBoyaEvent` (`method`, `url`, `queryParameters` getter returning `url.queryParametersAll`, `statusCode`, `durationMs`, `requestHeaders`, `responseHeaders`, `requestBody`, `responseBody`, `isCompleted`, `errorMessage`, `copyWith(...)`), `ErrorBoyaEvent` (`error`, `stackTrace`, `source`), `RouteBoyaEvent` (`action`, `routeType`, `navigatorScope`, `routeName`, `previousRouteName`, `arguments`), `StateBoyaEvent` (`observerType`, `targetName`, `eventName`, `previousState`, `nextState`), `LogBoyaEvent` (`message`, `tag`, `metadata`).
  - `final class BoyaRegexRule { const BoyaRegexRule(this.pattern, {this.replacement = BoyaConstants.redactedValue}); }`
  - `final class BoyaRedactionConfig` (`includeDefaults = true`, `additionalKeys = const {}`, `regexRules = const []`, `valueTransform`, `maxDepth = BoyaConstants.maxRedactionDepth`).
  - `final class BoyaConfig` (`enabled = true`, `maxCapacity`, `maxTotalBytes`, `maxBodyBytes`, `isolateThresholdBytes`, `maxJsonParseCeilingBytes`, `maxNonHttpTextBytes`, `slowRequestThreshold`, `redaction = const BoyaRedactionConfig()`).

- [ ] **Step 1: Write failing tests in `packages/boya_core/test/models/boya_event_test.dart`**

  ```dart
  test('BoyaConstants exposes exact MVP defaults', () {
    expect(BoyaConstants.maxCapacity, 500);
    expect(BoyaConstants.maxTotalBytes, 16 * 1024 * 1024);
    expect(BoyaConstants.maxBodyBytes, 1024 * 1024);
    expect(BoyaConstants.isolateThresholdBytes, 50 * 1024);
    expect(BoyaConstants.maxJsonParseCeilingBytes, 5 * 1024 * 1024);
    expect(BoyaConstants.maxNonHttpTextBytes, 32 * 1024);
    expect(BoyaConstants.maxRedactionDepth, 20);
  });

  test('BoyaPayload factories omit none status and populate fields accurately', () {
    expect(BoyaBodyStatus.values, [
      BoyaBodyStatus.pending,
      BoyaBodyStatus.captured,
      BoyaBodyStatus.skippedBinary,
      BoyaBodyStatus.failed,
    ]);
    final pending = BoyaPayload.pending(contentType: 'application/json');
    expect(pending.capturedByteLength, 0);
    final skipped = BoyaPayload.skippedBinary(contentType: 'image/png', originalByteLength: 4096);
    expect(skipped.data, isNull);
    final failed = BoyaPayload.failed(errorReason: 'unsendable');
    expect(failed.errorReason, 'unsendable');
  });

  test('HttpBoyaEvent.queryParameters derives from url.queryParametersAll and copyWith can clear or patch body', () {
    final uri = Uri.parse('https://example.com/items?tag=a&tag=b&token=%5BREDACTED%5D');
    final event = HttpBoyaEvent(
      id: '1', sequenceNumber: 1, timestampUtc: DateTime.utc(2026),
      level: BoyaEventLevel.info, method: 'GET', url: uri,
      requestHeaders: const {}, responseHeaders: const {}, isCompleted: false,
    );
    expect(event.queryParameters, {'tag': ['a', 'b'], 'token': ['[REDACTED]']});
    final patched = event.copyWith(responseBody: BoyaPayload.captured(data: '{}', capturedByteLength: 2, originalByteLength: 2));
    expect(patched.requestBody, isNull);
    expect(patched.responseBody?.status, BoyaBodyStatus.captured);
  });
  ```
  Also assert exhaustive `switch (event)` matches all 5 `BoyaEvent` subclasses.

- [ ] **Step 2: Run test to verify it fails**

  Run: `dart test packages/boya_core/test/models/boya_event_test.dart`
  Expected: FAIL (undefined classes/constants).

- [ ] **Step 3: Implement `constants.dart`, `boya_payload.dart`, `boya_event.dart`, `boya_redaction_config.dart`, `boya_config.dart`, and export from `boya_core.dart`**

  Note: `HttpBoyaEvent.copyWith` uses a private sentinel object `_unset` for nullable parameters (`statusCode`, `durationMs`, `requestBody`, `responseBody`, `errorMessage`) so callers can patch one field without clobbering others or explicitly set a field to `null`. Defining `boya_redaction_config.dart` here keeps Task 3 compiling standalone before `BoyaRedactor` lands in Task 5.

- [ ] **Step 4: Run test & analyze**

  Run: `dart test packages/boya_core/test/models/boya_event_test.dart && dart analyze --fatal-infos packages/boya_core`
  Expected: PASS with zero issues.

- [ ] **Step 5: Commit**

  ```bash
  git add packages/boya_core
  git commit -m "feat(boya_core): add constants, BoyaPayload, sealed BoyaEvent, and BoyaConfig"
  ```

---

### Task 4: UTF-8 Safe Truncation & Content-Type Classifier

**Files:**
- Create: `packages/boya_core/lib/src/utils/boya_text_utils.dart`
- Create: `packages/boya_core/lib/src/utils/boya_content_type.dart`
- Test: `packages/boya_core/test/utils/boya_utils_test.dart`

**Interfaces:**
- Consumes: `BoyaConstants` (Task 3).
- Produces:
  - `final class BoyaTruncateResult { final String text; final int originalByteLength; final int capturedByteLength; final bool isTruncated; }`
  - `int utf8ByteLength(String input)`
  - `BoyaTruncateResult truncateUtf8(String input, int maxBytes)`
  - `String sliceUtf8Prefix(String input, int maxBytes)` (used for overlap buffer before regex redaction)
  - `String? normalizeContentType(String? raw)` (lowercase, strip `;...`)
  - `bool isBinaryOrStreamContentType(String? raw)` (denylist: `application/octet-stream`, `video/*`, `audio/*`, `image/*`, `application/pdf`, `application/zip`, `font/*`, `text/event-stream`)
  - `bool isTextContentTypeForBytes(String? raw)` (allowlist for `ResponseType.bytes`: `text/*` excluding `text/event-stream`, `application/json`, `*+json`, `application/xml`, `*+xml`, `application/x-www-form-urlencoded`)

- [ ] **Step 1: Write failing tests in `packages/boya_core/test/utils/boya_utils_test.dart`**

  ```dart
  test('truncates multi-byte UTF-8 without splitting code points', () {
    // 'a' (1B) + '😀' (4B) + 'é' (2B) = 7 bytes
    final r5 = truncateUtf8('a😀é', 5);
    expect(r5.text, 'a😀');
    expect(r5.capturedByteLength, 5);
    expect(r5.originalByteLength, 7);
    expect(r5.isTruncated, isTrue);

    final r4 = truncateUtf8('a😀é', 4);
    expect(r4.text, 'a'); // must NOT split 4-byte emoji
    expect(r4.capturedByteLength, 1);
    expect(r4.isTruncated, isTrue);
  });

  test('classifies binary denylist and bytes text allowlist accurately', () {
    for (final mime in [
      'application/octet-stream', 'video/mp4', 'audio/mpeg', 'image/png',
      'application/pdf', 'application/zip', 'font/woff2', 'text/event-stream; charset=utf-8',
    ]) {
      expect(isBinaryOrStreamContentType(mime), isTrue, reason: mime);
    }
    expect(isTextContentTypeForBytes('application/problem+json; charset=utf-8'), isTrue);
    expect(isTextContentTypeForBytes('text/event-stream'), isFalse);
    expect(isTextContentTypeForBytes('application/x-www-form-urlencoded'), isTrue);
    expect(isTextContentTypeForBytes(null), isFalse);
  });
  ```
  Also test exact boundary (`utf8ByteLength == maxBytes` → `isTruncated: false`), empty string, and `maxBytes <= 0`.

- [ ] **Step 2: Run test to verify it fails**

  Run: `dart test packages/boya_core/test/utils/boya_utils_test.dart`
  Expected: FAIL (undefined functions).

- [ ] **Step 3: Implement `boya_text_utils.dart` and `boya_content_type.dart`**

  Iterate `input.runes` accumulating UTF-8 byte cost per rune (`<= 0x7F`: 1, `<= 0x7FF`: 2, `<= 0xFFFF`: 3, else 4); stop before exceeding `maxBytes` and slice at the matching UTF-16 code-unit offset (`rune > 0xFFFF ? 2 : 1`). Zero intermediate `utf8.encode` allocation of the whole giant string.

- [ ] **Step 4: Run test & analyze**

  Run: `dart test packages/boya_core/test/utils/boya_utils_test.dart && dart analyze --fatal-infos packages/boya_core`
  Expected: PASS.

- [ ] **Step 5: Commit**

  ```bash
  git add packages/boya_core
  git commit -m "feat(boya_core): add UTF-8 boundary truncation and MIME classifier"
  ```

---

### Task 5: Pre-Storage `BoyaRedactor` & `BoyaRedactionConfig`

**Files:**
- Create: `packages/boya_core/lib/src/redaction/boya_redactor.dart`
- Modify: `packages/boya_core/lib/boya_core.dart`
- Test: `packages/boya_core/test/redaction/boya_redactor_test.dart`

**Interfaces:**
- Consumes: `BoyaConstants`, `BoyaPayload`, `BoyaRegexRule`, `BoyaRedactionConfig` (Task 3), `truncateUtf8`, `sliceUtf8Prefix`, `utf8ByteLength` (Task 4).
- Produces:
  - `final class BoyaRedactor` (`const BoyaRedactor([this.config = const BoyaRedactionConfig()])`):
    - `bool isSensitiveKey(String key)`
    - `Map<String, dynamic> redactHeaders(Map<String, dynamic> headers)`
    - `Uri redactUri(Uri uri)`
    - `Object? redactJsonValue(Object? value)`
    - `Map<String, dynamic>? redactMetadata(Map<String, dynamic>? metadata)`
    - `String redactText(String input, {int maxBytes = BoyaConstants.maxNonHttpTextBytes})`
    - `String? redactRouteArguments(Object? arguments, {int maxBytes = BoyaConstants.maxNonHttpTextBytes})`
    - `Map<String, String> redactFormDataFields(Map<String, String> fields)`
    - `BoyaPayload redactBody(Object? rawBody, {String? contentType, int maxBodyBytes = BoyaConstants.maxBodyBytes, int jsonCeilingBytes = BoyaConstants.maxJsonParseCeilingBytes})`

- [ ] **Step 1: Write failing tests in `packages/boya_core/test/redaction/boya_redactor_test.dart`**

  Cover all mandatory cases:
  - Normalized exact match (`x-api-key`, `X_API_KEY`, `xApiKey`, `AccessToken` match; `tokenizer`, `secretary`, `monkey` do **not** match).
  - All 17 default keys redacted; `List<String>` header values (`set-cookie`) become `['[REDACTED]']`.
  - URL userinfo (`https://alice:hunter2@api.example.com/v1?access_token=abc&page=2`) → userinfo becomes `[REDACTED]`, query `access_token` becomes `[REDACTED]` (percent-encoded in `Uri.toString()`), `page=2` preserved.
  - Nested JSON keys redacted **before** `1 MiB` truncation when valid JSON `<= 5 MiB`.
  - JSON `> 5 MiB` (ceiling exceeded), truncated/invalid JSON, and `application/x-www-form-urlencoded` truncate with overlap buffer then run linear regex redaction before trimming back to `maxBodyBytes`.
  - **Review Focus #1:** `redacts secret straddling 1 MiB truncation boundary` — construct a raw string where `password=supersecretvalue` starts at byte `1024 * 1024 - 12`; assert `supersecret` does **not** appear anywhere in `payload.data`, `payload.isTruncated == true`, and `payload.capturedByteLength <= 1024 * 1024`.
  - Fallback regex covers `"key": "value"`, `key=value`, `Authorization: Bearer eyJ...`, and Dart/Freezed/Equatable unquoted `AuthState(accessToken: tok123, password: p@ss, user: bob)` (keeps `bob`!).
  - Anti-ReDoS sanity: `redactText` on a `32 KiB` adversarial string (repeated `password: ` + spaces + non-matching chars) finishes in `< 200ms`.
  - Cycle guard (`Set<Object>.identity()`): self-referencing map emits `[CIRCULAR_REDACTED]`.
  - Depth guard (`maxDepth = 20`): depth 21 emits `[MAX_DEPTH_REDACTED]` without leaking nested secret.
  - `Route.arguments`: `Map` redacted structurally before `.toString()` (cap `32 KiB`); non-`Map` string/object runs `redactText` (cap `32 KiB`).
  - `valueTransform` throwing an exception is caught cleanly and falls back to `[REDACTED]` without throwing to caller.
  - `includeDefaults: false` with `additionalKeys: {'x-custom-pin'}` only redacts `xcustompin`.

- [ ] **Step 2: Run test to verify it fails**

  Run: `dart test packages/boya_core/test/redaction/boya_redactor_test.dart`
  Expected: FAIL.

- [ ] **Step 3: Implement `boya_redactor.dart`**

  Use a small overlap buffer (e.g., `256` bytes past `maxBytes`) via `sliceUtf8Prefix` prior to running linear regexes (no nested quantifiers, possessive/non-backtracking bounded groups or simple character classes `[^,)\s"&]+`), then apply `truncateUtf8(..., maxBytes)`. Record `originalByteLength` from the full raw input before slicing.

- [ ] **Step 4: Run test & analyze**

  Run: `dart test packages/boya_core/test/redaction/boya_redactor_test.dart && dart analyze --fatal-infos packages/boya_core`
  Expected: PASS.

- [ ] **Step 5: Commit**

  ```bash
  git add packages/boya_core
  git commit -m "feat(boya_core): implement pre-storage BoyaRedactor with anti-ReDoS fallback"
  ```

---

### Task 6: `BoyaStorage` & `InMemoryRingBufferStorage`

**Files:**
- Create: `packages/boya_core/lib/src/storage/boya_storage.dart`
- Create: `packages/boya_core/lib/src/storage/in_memory_ring_buffer_storage.dart`
- Modify: `packages/boya_core/lib/boya_core.dart`
- Test: `packages/boya_core/test/storage/in_memory_ring_buffer_storage_test.dart`

**Interfaces:**
- Consumes: `BoyaConstants`, `BoyaEvent`, `BoyaPayload` (Task 3).
- Produces:
  - `sealed class BoyaStorageUpdate { final int evictedCount; }` + `BoyaStorageAdded(BoyaEvent event, {int evictedCount = 0})`, `BoyaStorageUpdated(BoyaEvent event, {int evictedCount = 0})`, `BoyaStorageCleared({int evictedCount = 0})`.
  - `abstract interface class BoyaStorage`: `void add(BoyaEvent event)`, `bool update(String id, BoyaEvent updatedEvent)`, `bool updateWith(String id, BoyaEvent Function(BoyaEvent current) updater)`, `List<BoyaEvent> getAll()`, `BoyaEvent? getById(String id)`, `void clear()`, `void dispose()`, `Stream<BoyaStorageUpdate> get updates`.
  - `final class InMemoryRingBufferStorage implements BoyaStorage` with constructor `({int maxCapacity = BoyaConstants.maxCapacity, int maxTotalBytes = BoyaConstants.maxTotalBytes})`.

- [ ] **Step 1: Write failing tests in `packages/boya_core/test/storage/in_memory_ring_buffer_storage_test.dart`**

  - FIFO eviction on `maxCapacity` overflow; `getAll()` returns unmodifiable oldest-first snapshot (`sequenceNumber` ascending).
  - FIFO eviction on `maxTotalBytes` overflow using cheap `estimatedBytes` (`capturedByteLength` + string metadata/header `length * 2`).
  - **Review Focus #5a:** `updateWith protects target id from self-eviction` — set `maxTotalBytes: 1000`, add event `A` (400B) and event `B` (400B); `updateWith('A', ...)` grows `A` to `1500B` → returns `true`, `B` is evicted (`evictedCount == 1`), `A` stays retained even though `1500 > 1000`.
  - **Review Focus #5b:** `async broadcast stream tolerates re-entrant add in listener` — listener on `storage.updates` calls `storage.add(...)` once on first `BoyaStorageAdded`; verify both events exist with zero `StateError` / stack overflow.
  - `update`/`updateWith` on evicted or unknown `id` returns `false` without resurrecting event.
  - `update`/`updateWith` throws `ArgumentError` if `updatedEvent.id != id`; preserves original `sequenceNumber` & `timestampUtc` even if updater tries to mutate them.
  - `dispose()` closes `updates`; post-dispose `add`/`clear` are no-ops, `update`/`updateWith` return `false`, `getAll()` returns empty unmodifiable list, calling `dispose()` twice is safe.

- [ ] **Step 2: Run test to verify it fails**

  Run: `dart test packages/boya_core/test/storage/in_memory_ring_buffer_storage_test.dart`
  Expected: FAIL.

- [ ] **Step 3: Implement `boya_storage.dart` and `in_memory_ring_buffer_storage.dart`**

  Back storage with `LinkedHashMap<String, _StoredEntry>` for $O(1)$ insert, lookup, in-place update, and oldest-key eviction (`_entries.keys.first`, skipping `protectedId` during `update`/`updateWith`). Use `StreamController<BoyaStorageUpdate>.broadcast(sync: false)`. Enforce `id`/`sequenceNumber`/`timestampUtc` preservation using a small helper per `BoyaEvent` subtype.

- [ ] **Step 4: Run test & analyze**

  Run: `dart test packages/boya_core/test/storage/in_memory_ring_buffer_storage_test.dart && dart analyze --fatal-infos packages/boya_core`
  Expected: PASS.

- [ ] **Step 5: Commit**

  ```bash
  git add packages/boya_core
  git commit -m "feat(boya_core): add BoyaStorage and bounded InMemoryRingBufferStorage"
  ```

---

### Task 7: Pure Dart `BoyaCompute` (Conditional Import for VM/Web/Wasm)

**Files:**
- Create: `packages/boya_core/lib/src/compute/boya_compute.dart`
- Create: `packages/boya_core/lib/src/compute/boya_compute_isolate.dart`
- Create: `packages/boya_core/lib/src/compute/boya_compute_web.dart`
- Modify: `packages/boya_core/lib/boya_core.dart`
- Test: `packages/boya_core/test/compute/boya_compute_test.dart`

**Interfaces:**
- Consumes: `BoyaConstants`, `BoyaEvent`, `HttpBoyaEvent`, `BoyaPayload`, `BoyaRedactionConfig` (Task 3), `BoyaRedactor` (Task 5).
- Produces:
  - `final class BoyaCompute`:
    - `static Future<R> run<M, R>(R Function(M message) callback, M message)`
    - `static Future<BoyaPayload> processBody({required Object? rawBody, String? contentType, BoyaRedactionConfig redactionConfig = const BoyaRedactionConfig(), int maxBodyBytes = BoyaConstants.maxBodyBytes, int jsonCeilingBytes = BoyaConstants.maxJsonParseCeilingBytes})`
    - `static Future<List<BoyaEvent>> searchEvents(List<BoyaEvent> events, String query)`
    - `static Future<String> buildPrettyJson(Object? data)`
    - `static Future<String> buildCurlCommand(HttpBoyaEvent event)`
    - `static Future<String> buildTextSummary(List<BoyaEvent> events)`
  - `boya_compute_web.dart` exports the same internal runner API so unit tests can verify both isolate and cooperative/chunked implementations directly.

- [ ] **Step 1: Write failing tests in `packages/boya_core/test/compute/boya_compute_test.dart`**

  - `BoyaCompute.processBody` on a `> 50 KiB` JSON string redacts nested `access_token`, returns `BoyaBodyStatus.captured`, and respects `maxBodyBytes`.
  - Direct test of `boya_compute_web.dart` cooperative/chunked runner produces identical results to `boya_compute_isolate.dart` for `processBody`, `searchEvents`, and `buildPrettyJson`.
  - `buildCurlCommand`:
    - Decodes `%5BREDACTED%5D` query param back to `[REDACTED]`.
    - Escapes single quotes safely in shell strings.
    - When `requestBody.status == pending` → omits `-d`, includes `# NOTE: Request body is still being redacted (pending).`
    - When `requestBody.status == skippedBinary` → omits `-d`, includes `# NOTE:` with MIME / Content-Length.
    - When `requestBody.status == failed` → omits `-d`, includes `# NOTE:` with `errorReason`.
    - When `requestBody.isTruncated == true` → prepends `# WARNING: Request body truncated` above command.
  - `searchEvents` matches URL, headers, method, status code, error message, state names, route names, and log messages case-insensitively.
  - `buildTextSummary` produces concise redacted Markdown/text summary of provided events.

- [ ] **Step 2: Run test to verify it fails**

  Run: `dart test packages/boya_core/test/compute/boya_compute_test.dart`
  Expected: FAIL.

- [ ] **Step 3: Implement `boya_compute.dart`, `boya_compute_isolate.dart`, and `boya_compute_web.dart`**

  Use `import 'boya_compute_web.dart' if (dart.library.isolate) 'boya_compute_isolate.dart' as impl;` — **zero** `kIsWeb` and **zero** Flutter imports. In `boya_compute_web.dart`, yield with `await Future<void>.delayed(Duration.zero)` before/after `jsonDecode` and every N items (e.g., `64`) during `searchEvents` / traversal. In `boya_compute_isolate.dart`, delegate heavy work to `Isolate.run`.

- [ ] **Step 4: Run test & analyze**

  Run: `dart test packages/boya_core/test/compute/boya_compute_test.dart && dart analyze --fatal-infos packages/boya_core`
  Expected: PASS.

- [ ] **Step 5: Commit**

  ```bash
  git add packages/boya_core
  git commit -m "feat(boya_core): add pure-Dart BoyaCompute with conditional isolate import"
  ```

---

### Task 8: `BoyaController`, `NoOpBoyaController`, `Boya` Singleton & Coverage Gate

**Files:**
- Create: `packages/boya_core/lib/src/utils/boya_id_generator.dart`
- Create: `packages/boya_core/lib/src/controller/boya_controller.dart`
- Create: `packages/boya_core/lib/src/controller/active_boya_controller.dart`
- Create: `packages/boya_core/lib/src/controller/no_op_boya_controller.dart`
- Create: `packages/boya_core/lib/src/controller/boya_singleton.dart`
- Modify: `packages/boya_core/lib/boya_core.dart`
- Modify: `packages/boya_core/example/main.dart`
- Test: `packages/boya_core/test/controller/boya_controller_test.dart`

**Interfaces:**
- Consumes: Tasks 3–7.
- Produces:
  - `abstract interface class BoyaController`:
    - `bool get isEnabled`
    - `BoyaConfig get config`
    - `BoyaStorage get storage`
    - `BoyaRedactor get redactor`
    - `String generateId()`
    - `int nextSequence()`
    - `void record(BoyaEvent event)`
    - `void recordRoute({required BoyaRouteAction action, required BoyaRouteType routeType, String? navigatorScope, String? routeName, String? previousRouteName, Object? arguments})`
    - `void recordError(Object error, {StackTrace? stackTrace, BoyaErrorSource source = BoyaErrorSource.manual})`
    - `void recordState({required BoyaStateObserverType observerType, required String targetName, String? eventName, String? previousState, String? nextState})`
    - `void debug(String message, {String? tag, Map<String, dynamic>? metadata})`
    - `void info(String message, {String? tag, Map<String, dynamic>? metadata})`
    - `void warning(String message, {String? tag, Map<String, dynamic>? metadata})`
    - `void error(String message, {String? tag, Map<String, dynamic>? metadata})`
    - `bool updateHttp(String id, HttpBoyaEvent updatedEvent)`
    - `bool updateHttpWith(String id, HttpBoyaEvent Function(HttpBoyaEvent current) updater)`
    - `void dispose()`
    - `static BoyaController create({BoyaConfig config = const BoyaConfig(), BoyaStorage? storage})`
  - `final class Boya`:
    - `static BoyaController get instance` (defaults to `NoOpBoyaController`)
    - `static BoyaController init({BoyaConfig config = const BoyaConfig(), BoyaStorage? storage})`
    - `static void reset()` (disposes active controller, restores `NoOpBoyaController`)

- [ ] **Step 1: Write failing tests in `packages/boya_core/test/controller/boya_controller_test.dart`**

  - `Boya.instance` defaults to `NoOpBoyaController` (`isEnabled == false`) before `Boya.init()`.
  - `NoOpBoyaController`: all methods (`record`, `recordRoute`, `recordError`, `recordState`, `debug`/`info`/`warning`/`error`, `updateHttp`, `updateHttpWith`, `dispose`) are strict no-ops; `storage.getAll()` stays empty; `updateHttp`/`updateHttpWith` return `false`.
  - `BoyaController.create(config: BoyaConfig(enabled: false))` returns `NoOpBoyaController`.
  - `ActiveBoyaController`: `info`/`warning`/`error` redact `message` & `metadata` and cap `message` at `32 KiB`; `recordRoute` redacts `Map` arguments structurally and non-`Map` via regex (`32 KiB`); `recordError` redacts & caps `error`/`stackTrace` (`32 KiB`); `recordState` redacts & caps `previousState`/`nextState` (`32 KiB`).
  - `Boya.reset()` calls `dispose()` on prior active storage (closing `updates`) and resets `Boya.instance` to `NoOpBoyaController`.
  - `generateId()` produces unique non-empty IDs; `nextSequence()` is strictly monotonic starting at `1`.

- [ ] **Step 2: Run test to verify it fails**

  Run: `dart test packages/boya_core/test/controller/boya_controller_test.dart`
  Expected: FAIL.

- [ ] **Step 3: Implement ID generator, controllers, `Boya` singleton, complete barrel export, and `example/main.dart`**

  Ensure `ActiveBoyaController.dispose()` delegates to `storage.dispose()`. In `NoOpBoyaController`, avoid allocating any event/map/string objects in every method. Finalize `packages/boya_core/lib/boya_core.dart` exporting only public API symbols (no internal helper leaks). Update `packages/boya_core/example/main.dart` with a short runnable demo.

- [ ] **Step 4: Run tests, strict analysis, and coverage check (`>= 85%`)**

  Run: `dart test packages/boya_core --coverage=packages/boya_core/coverage && dart analyze --fatal-infos packages/boya_core && dart format --output=none --set-exit-if-changed packages/boya_core`
  Compute line coverage from `packages/boya_core/coverage` (via globally installed `coverage:format_coverage` to LCOV, or summing hit/miss lines in the emitted JSON without adding `coverage` to `boya_core/pubspec.yaml`); delete the temporary `coverage/` folder before committing.
  Expected: All tests PASS, zero analyzer issues, line coverage **≥ 85%**.

- [ ] **Step 5: Commit**

  ```bash
  git add packages/boya_core
  git commit -m "feat(boya_core): add controllers, NoOp inertness, Boya singleton, and barrel API"
  ```

---

## Fase 3 — `boya_dio` & `boya_bloc` (TDD)

### Task 9: `boya_dio` Body Normalizer & `FormData` Metadata Extractor

**Files:**
- Create: `packages/boya_dio/lib/src/boya_dio_normalizer.dart`
- Test: `packages/boya_dio/test/boya_dio_normalizer_test.dart`

**Interfaces:**
- Consumes: `boya_core` (`BoyaPayload`, `BoyaRedactor`, `isBinaryOrStreamContentType`, `isTextContentTypeForBytes`, `normalizeContentType`, `utf8ByteLength`), `dio` (`RequestOptions`, `Response`, `FormData`, `ResponseType`, `Headers`).
- Produces:
  - `sealed class NormalizedBodyResult`:
    - `NormalizedImmediate(BoyaPayload payload)` (already classified/skipped/failed, or small `<= isolateThresholdBytes`)
    - `NormalizedPendingCompute({required Object? sendableData, required String? contentType, required int? originalByteLength})` (ready to pass to `BoyaCompute.processBody` without non-sendable closures/objects)
  - `final class BoyaDioNormalizer`:
    - `static NormalizedBodyResult normalizeRequestBody(RequestOptions options, {required BoyaRedactor redactor, required int isolateThresholdBytes, required int maxBodyBytes, required int jsonCeilingBytes})`
    - `static NormalizedBodyResult normalizeResponseBody({required Object? data, required ResponseType responseType, required Headers headers, required BoyaRedactor redactor, required int isolateThresholdBytes, required int maxBodyBytes, required int jsonCeilingBytes})`

- [ ] **Step 1: Write failing tests in `packages/boya_dio/test/boya_dio_normalizer_test.dart`**

  - `null` body → `NormalizedImmediate` with no body (`data == null`, caller maps to `null` field on `HttpBoyaEvent`).
  - `ResponseType.stream` and request `Stream<List<int>>` → `BoyaBodyStatus.skippedBinary` without subscribing to the stream.
  - `ResponseType.bytes` with `image/png` → `skippedBinary`; with `application/json` → captured/decoded UTF-8.
  - `ResponseType.json` / `plain` with binary denylist MIME (`application/pdf`, `video/mp4`, `text/event-stream`) → `skippedBinary`; empty `Content-Type` still captures.
  - `FormData` → metadata only (`fields` redacted via `redactor.redactFormDataFields`, `files`: field name, filename, contentType, length) with zero reads from multipart file streams.
  - Custom object with `toJson()` → recursively normalized to sendable `Map`/`List`/primitive; `toJson()` throwing or returning a circular reference returns `BoyaPayload.failed` cleanly without crashing.
  - Payload `> 50 KiB` returns `NormalizedPendingCompute` containing sendable `String`/`Map`/`List`/`Uint8List`.

- [ ] **Step 2: Run test to verify it fails**

  Run: `dart test packages/boya_dio/test/boya_dio_normalizer_test.dart`
  Expected: FAIL.

- [ ] **Step 3: Implement `boya_dio_normalizer.dart`**

  Walk objects with `Set<Object>.identity()` cycle guard and `maxDepth = BoyaConstants.maxRedactionDepth`; attempt `value.toJson()` inside `try/catch` for custom objects; verify final output is strictly isolate-sendable (`null`, `bool`, `num`, `String`, `Uint8List`, `List`, `Map`). Convert `FormData` without reading file streams.

- [ ] **Step 4: Run test & analyze**

  Run: `dart test packages/boya_dio/test/boya_dio_normalizer_test.dart && dart analyze --fatal-infos packages/boya_dio`
  Expected: PASS.

- [ ] **Step 5: Commit**

  ```bash
  git add packages/boya_dio
  git commit -m "feat(boya_dio): add sendable normalizer, FormData metadata extractor, and bypass classifier"
  ```

---

### Task 10: `BoyaDioInterceptor` (Retry Safety, `Expando<Stopwatch>`, Race-Safe `pending` Shells)

**Files:**
- Create: `packages/boya_dio/lib/src/boya_dio_interceptor.dart`
- Modify: `packages/boya_dio/lib/boya_dio.dart`
- Modify: `packages/boya_dio/example/main.dart`
- Test: `packages/boya_dio/test/boya_dio_interceptor_test.dart`

**Interfaces:**
- Consumes: `boya_core` (`Boya`, `BoyaController`, `BoyaCompute`, `HttpBoyaEvent`, `BoyaEventLevel`, `BoyaPayload`), `BoyaDioNormalizer` (Task 9), `dio` (`Interceptor`, `RequestOptions`, `Response`, `DioException`, `RequestInterceptorHandler`, `ResponseInterceptorHandler`, `ErrorInterceptorHandler`).
- Produces:
  - `final class BoyaDioInterceptor extends Interceptor`:
    - `BoyaDioInterceptor({BoyaController? controller})` (resolves `controller ?? Boya.instance` lazily so `Boya.reset()` and late `Boya.init()` work cleanly).
    - Exports solely `BoyaDioInterceptor` from `packages/boya_dio/lib/boya_dio.dart`.

- [ ] **Step 1: Write failing tests in `packages/boya_dio/test/boya_dio_interceptor_test.dart` using a mock `HttpClientAdapter`**

  - Release inertness: when `!controller.isEnabled`, `onRequest`/`onResponse`/`onError` call `handler.next(...)` directly, record zero events, and leave `options.extra` untouched.
  - Retry isolation: two requests sharing the same `RequestOptions` (e.g., `401` retry with refreshed auth header) produce **two distinct `eventId`s**, each recording its own redacted `requestHeaders` and `durationMs`.
  - `options.extra` contains only primitive `'_boya_id'` (`String`); `Stopwatch` is keyed via `Expando<Stopwatch>` on `RequestOptions`.
  - Cloned `RequestOptions`: if `onResponse` receives a cloned `RequestOptions` lacking the `Expando` entry, `durationMs` falls back to `max(0, nowUtc - shell.timestampUtc)`.
  - Orphan `onResponse` / `onError` (missing `'_boya_id'`): creates completed `HttpBoyaEvent` with `durationMs: null` (`level: error` on error).
  - Re-redacts `requestHeaders` from `response.requestOptions.headers` / `err.requestOptions.headers` (catches headers mutated by Auth interceptors).
  - Status-to-level mapping: `2xx`/`3xx` → `info`, `4xx` → `warning`, `5xx`/network error → `error`.
  - **Review Focus #3:** `late onRequest pending patch does not clobber completed response` — trigger a request with a `> 50 KiB` JSON body using a custom delayed compute hook (or racing mock adapter responding synchronously); assert after completion that `isCompleted == true`, `statusCode == 200`, `durationMs != null`, `responseBody?.status == captured`, **and** `requestBody?.status == captured` with redacted fields.
  - Symmetric `pending` shell on `onResponse` and `onError` `> 50 KiB`: assert `isCompleted == true`, `statusCode`, `durationMs`, and `responseBody.status == pending` synchronously before `BoyaCompute` finishes, then patched to `captured`/`failed`.
  - Stream/binary bypass: `ResponseType.stream` and `image/png` mark `skippedBinary` without reading the stream.

- [ ] **Step 2: Run test to verify it fails**

  Run: `dart test packages/boya_dio/test/boya_dio_interceptor_test.dart`
  Expected: FAIL.

- [ ] **Step 3: Implement `boya_dio_interceptor.dart`, barrel export, and `example/main.dart`**

  Use an internal `Expando<Stopwatch>('boya_dio_stopwatch')` and an unexported named constructor `BoyaDioInterceptor.withProcessor({BoyaController? controller, required Future<BoyaPayload> Function(...) processBody})` inside `lib/src/boya_dio_interceptor.dart` (omitted from `lib/boya_dio.dart` barrel) so tests can deterministically hold `onRequest` compute on a `Completer` while `onResponse` completes first. Always wrap background patches with `unawaited(...)` and catch unexpected errors into `BoyaPayload.failed`.

- [ ] **Step 4: Run tests, strict analysis, and format**

  Run: `dart test packages/boya_dio && dart analyze --fatal-infos packages/boya_dio && dart format --output=none --set-exit-if-changed packages/boya_dio`
  Expected: PASS with zero issues.

- [ ] **Step 5: Commit**

  ```bash
  git add packages/boya_dio
  git commit -m "feat(boya_dio): implement race-safe BoyaDioInterceptor"
  ```

---

### Task 11: `boya_bloc` (`BoyaBlocConfig` & `BoyaBlocObserver`)

**Files:**
- Create: `packages/boya_bloc/lib/src/boya_bloc_config.dart`
- Create: `packages/boya_bloc/lib/src/boya_bloc_observer.dart`
- Modify: `packages/boya_bloc/lib/boya_bloc.dart`
- Modify: `packages/boya_bloc/example/main.dart`
- Test: `packages/boya_bloc/test/boya_bloc_observer_test.dart`

**Interfaces:**
- Consumes: `boya_core` (`Boya`, `BoyaController`, `BoyaStateObserverType`, `BoyaErrorSource`), `bloc` (`BlocObserver`, `BlocBase`, `Bloc`, `Change`, `Transition`).
- Produces:
  - `final class BoyaBlocConfig`: `logCreate = true`, `logEvent = true`, `logChange = true`, `logTransition = true`, `logError = true`, `logClose = false`, `logChangeForBloc = false` (prevents duplicate logging when `onTransition` already records `Bloc` state changes; `Cubit` always logs via `onChange`).
  - `final class BoyaBlocObserver extends BlocObserver`:
    - `BoyaBlocObserver({BoyaController? controller, BlocObserver? delegate, BoyaBlocConfig config = const BoyaBlocConfig()})`.

- [ ] **Step 1: Write failing tests in `packages/boya_bloc/test/boya_bloc_observer_test.dart`**

  - Mock `Cubit` emits `onCreate`, `onChange` (`previousState` → `nextState`, `observerType: cubit`), `onError` (`ErrorBoyaEvent`), `onClose` (respecting toggle).
  - Mock `Bloc` emits `onEvent`, `onTransition` (`observerType: bloc`, `eventName`, `previousState` → `nextState`), and skips duplicate `onChange` when `logChangeForBloc == false`.
  - Redacts Freezed/Dart `toString()` secrets (`AuthState(accessToken: secret123, password: pw)`) before storing in `StateBoyaEvent`.
  - Release inertness: when `!controller.isEnabled`, records zero events while **still** forwarding every lifecycle callback to `delegate`.
  - Granular toggles disable individual callbacks without blocking `delegate`.

- [ ] **Step 2: Run test to verify it fails**

  Run: `dart test packages/boya_bloc/test/boya_bloc_observer_test.dart`
  Expected: FAIL.

- [ ] **Step 3: Implement `boya_bloc_config.dart`, `boya_bloc_observer.dart`, barrel export, and `example/main.dart`**

  Always call `super.*` and forward to `delegate?.on*` unconditionally even when `!_controller.isEnabled`.

- [ ] **Step 4: Run tests, strict analysis, and format**

  Run: `dart test packages/boya_bloc && dart analyze --fatal-infos packages/boya_bloc && dart format --output=none --set-exit-if-changed packages/boya_bloc`
  Expected: PASS with zero issues.

- [ ] **Step 5: Commit**

  ```bash
  git add packages/boya_bloc
  git commit -m "feat(boya_bloc): implement BoyaBlocObserver with delegate chaining and toggles"
  ```

---

## Fase 4 — `boya_flutter` UI

### Task 12: `BoyaTheme` Tokens & Formatters

**Files:**
- Create: `packages/boya_flutter/lib/src/theme/boya_theme.dart`
- Create: `packages/boya_flutter/lib/src/utils/boya_formatters.dart`
- Test: `packages/boya_flutter/test/theme/boya_theme_test.dart`

**Interfaces:**
- Consumes: `flutter/material.dart`, `boya_core` (`BoyaEventLevel`, `BoyaBodyStatus`).
- Produces:
  - `final class BoyaColors extends ThemeExtension<BoyaColors>` with semantic dark & light tokens from `DESIGN.md` §2.2:
    - HTTP: `httpSuccess` (`#4ADE80`/`#15803D`), `httpRedirect` (`#60A5FA`/`#1D4ED8`), `httpClientError` (`#FBBF24`/`#B45309`), `httpServerError` (`#F87171`/`#B91C1C`), `httpPending` (`#94A3B8`/`#475569`).
    - Categories: `categoryHttp` (`#38BDF8`), `categoryError` (`#F87171`), `categoryState` (`#C084FC`), `categoryRoute` (`#2DD4BF`), `categoryLog` (`#94A3B8`).
    - Syntax: `jsonKey`, `jsonString`, `jsonNumber`, `jsonLiteral`, `redactedMuted`.
  - `final class BoyaTheme`: `static ThemeData dark()`, `static ThemeData light()`, `static TextStyle monoStyle(BuildContext context, {Color? color, double fontSize = 12, FontWeight? fontWeight})` (uses `fontFamily: 'monospace'`, `height: 1.4`, `FontFeature.tabularFigures()`).
  - Formatters: `formatTimestamp(DateTime utc)` (`HH:mm:ss.SSS` local), `formatDuration(int? ms)`, `formatBytes(int? bytes)`, `decodeRedactedQueryValue(String value)` (`%5BREDACTED%5D` → `[REDACTED]`), `bodyStatusLabel(BoyaBodyStatus status)`.

- [ ] **Step 1: Write failing tests in `packages/boya_flutter/test/theme/boya_theme_test.dart`**

  Assert exact hex values for dark/light `BoyaColors`, `ThemeData.extension<BoyaColors>()` lookup, `FontFeature.tabularFigures()` presence in `monoStyle`, `formatBytes(1024 * 1024)` → `'1.0 MiB'`, `formatDuration(42)` → `'42 ms'`, `formatDuration(null)` → `'—'`, `decodeRedactedQueryValue('%5BREDACTED%5D')` → `'[REDACTED]'`.

- [ ] **Step 2: Run test to verify it fails**

  Run: `flutter test packages/boya_flutter/test/theme/boya_theme_test.dart`
  Expected: FAIL.

- [ ] **Step 3: Implement `boya_theme.dart` and `boya_formatters.dart`**

  Keep `BoyaTheme` Material 3 (`useMaterial3: true`) with compact density (`VisualDensity.compact`) suited for developer tools.

- [ ] **Step 4: Run test & analyze**

  Run: `flutter test packages/boya_flutter/test/theme/boya_theme_test.dart && dart analyze --fatal-infos packages/boya_flutter`
  Expected: PASS.

- [ ] **Step 5: Commit**

  ```bash
  git add packages/boya_flutter
  git commit -m "feat(boya_flutter): add BoyaTheme dark/light tokens and formatters"
  ```

---

### Task 13: `BoyaRouteObserver` & `BoyaErrorHandler`

**Files:**
- Create: `packages/boya_flutter/lib/src/observers/boya_route_observer.dart`
- Create: `packages/boya_flutter/lib/src/observers/boya_error_handler.dart`
- Test: `packages/boya_flutter/test/observers/observers_test.dart`

**Interfaces:**
- Consumes: `flutter/foundation.dart`, `flutter/widgets.dart`, `boya_core` (`Boya`, `BoyaController`, `BoyaRouteAction`, `BoyaRouteType`, `BoyaErrorSource`).
- Produces:
  - `final class BoyaRouteObserver extends NavigatorObserver`:
    - `BoyaRouteObserver({BoyaController? controller, String? navigatorScope, bool trackPopupRoutes = true})`.
  - `final class BoyaErrorHandler`:
    - `static bool get isInstalled`
    - `static void install(BoyaController controller)` (idempotent; chains prior `FlutterError.onError` and `PlatformDispatcher.instance.onError`)
    - `static void detach()` (`identical` guard; falls back to pass-through when wrapped externally)

- [ ] **Step 1: Write failing tests in `packages/boya_flutter/test/observers/observers_test.dart`**

  - `BoyaRouteObserver`:
    - Records `push`, `pop`, `replace`, `remove` with `routeName`, `previousRouteName`, and `navigatorScope`.
    - Classifies `PageRoute` → `BoyaRouteType.page`, `PopupRoute` → `BoyaRouteType.popup`, custom `Route` → `BoyaRouteType.other`.
    - Respects `trackPopupRoutes: false` (ignores `PopupRoute`s).
    - Redacts `Map` `RouteSettings.arguments` containing `token`/`password` via `controller.recordRoute`.
  - `BoyaErrorHandler`:
    - Calling `install(controller)` twice does not double-wrap or double-record errors.
    - Chains both `FlutterError.onError` and `PlatformDispatcher.instance.onError` to previous handlers.
    - `detach()` restores original handlers when `identical(current, wrapper)`.
    - **Review Focus #4:** `detach switches to pass-through when wrapped by another SDK` — install Boya, wrap `FlutterError.onError` and `PlatformDispatcher.instance.onError` with a fake third-party SDK handler that delegates to the previous handler, call `BoyaErrorHandler.detach()`, trigger an error → third-party SDK still executes, Boya records **zero** new events; calling `install(controller)` again re-activates recording without double-wrapping!

- [ ] **Step 2: Run test to verify it fails**

  Run: `flutter test packages/boya_flutter/test/observers/observers_test.dart`
  Expected: FAIL.

- [ ] **Step 3: Implement `boya_route_observer.dart` and `boya_error_handler.dart`**

  Store the active wrapper references (`_flutterWrapper`, `_platformWrapper`), previous handlers (`_previousFlutterHandler`, `_previousPlatformHandler`), and `_activeController` (`BoyaController?`). On `detach()`: if `identical(FlutterError.onError, _flutterWrapper)`, restore `_previousFlutterHandler` and clear `_flutterWrapper`; else keep `_flutterWrapper` as a pass-through by setting `_activeController = null`. Do the same for `PlatformDispatcher.instance.onError`. On `install(controller)`: if `_flutterWrapper != null` and `_activeController == null`, simply rebind `_activeController = controller` (re-activating without stacking wrappers).

- [ ] **Step 4: Run test & analyze**

  Run: `flutter test packages/boya_flutter/test/observers/observers_test.dart && dart analyze --fatal-infos packages/boya_flutter`
  Expected: PASS.

- [ ] **Step 5: Commit**

  ```bash
  git add packages/boya_flutter
  git commit -m "feat(boya_flutter): add BoyaRouteObserver and idempotent BoyaErrorHandler"
  ```

---

### Task 14: `BoyaOverlayController`, Floating Bubble, & `BoyaOverlay` (`go_router` Back-Safe)

**Files:**
- Create: `packages/boya_flutter/lib/src/overlay/boya_overlay_controller.dart`
- Create: `packages/boya_flutter/lib/src/overlay/boya_floating_bubble.dart`
- Create: `packages/boya_flutter/lib/src/overlay/boya_inspector_shell.dart`
- Create: `packages/boya_flutter/lib/src/overlay/boya_overlay.dart`
- Test: `packages/boya_flutter/test/overlay/boya_overlay_test.dart`

**Interfaces:**
- Consumes: `flutter/material.dart`, `boya_core` (`Boya`, `BoyaController`, `BoyaStorageAdded`, `BoyaStorageUpdated`, `ErrorBoyaEvent`, `HttpBoyaEvent`), `BoyaTheme` (Task 12).
- Produces:
  - `final class BoyaOverlayController extends ChangeNotifier`: `bool get isOpen`, `bool get hasUnreadErrors`, `void open()`, `void close()`, `void toggle()`, `void markErrorSeen()`, `void notifyError()`.
  - `final class BoyaOverlay extends StatefulWidget`: `({required Widget child, BoyaController? controller, BoyaOverlayController? overlayController, ThemeMode? themeMode, WidgetBuilder? inspectorBuilder})`, plus `static void open(BuildContext context)` and `static void close(BuildContext context)`.
  - `BoyaInspectorShell`: wraps the dedicated `Navigator` in `FocusScope` + `Theme` (`BoyaTheme.dark()`/`light()` following host brightness unless `themeMode` overrides) + `ScaffoldMessenger` + forwarded `MediaQuery` (`padding` & `viewInsets`). *(Task 15 plugs `UnifiedTimelineScreen` as default builder; until then, `inspectorBuilder` or placeholder makes Task 14 independently testable.)*

- [ ] **Step 1: Write failing widget/integration tests in `packages/boya_flutter/test/overlay/boya_overlay_test.dart`**

  - When `!controller.isEnabled`: returns `child` directly (`find.byType(Stack)` absent, no `BoyaFloatingBubble`, no `WidgetsBindingObserver` registered).
  - Nested `BoyaOverlay` triggers debug `AssertionError`.
  - Host `child` `GlobalKey` / `State` identity does **not** rebuild/reset when Inspector opens and closes (fixed `Stack` slot, no reparenting).
  - Host `child` wrapped in `IgnorePointer(ignoring: true)` and `ExcludeSemantics(excluding: true)` while Inspector is open; bubble hidden while Inspector is open.
  - Bubble is `48x48dp`, snaps to nearest horizontal edge on drag end within `MediaQuery.padding`, and displays a red mini badge on new `ErrorBoyaEvent` or HTTP `5xx` (cleared when opened).
  - `BoyaOverlay.open(context)` / `BoyaOverlay.close(context)` open/close the Inspector.
  - **Integration test with `go_router` + `StatefulShellRoute`:** push onto Branch 1, switch to Branch 2, open Boya Inspector, push a detail route inside Boya's dedicated `Navigator`, invoke system Back (`WidgetsBinding.instance.handlePopRoute()`) → pops Boya detail first (`true`), second Back closes Inspector (`true`), third Back is unhandled by Boya (`false`) so `go_router` handles it; Branch 2 state remains intact!

- [ ] **Step 2: Run test to verify it fails**

  Run: `flutter test packages/boya_flutter/test/overlay/boya_overlay_test.dart`
  Expected: FAIL.

- [ ] **Step 3: Implement `boya_overlay_controller.dart`, `boya_floating_bubble.dart`, `boya_inspector_shell.dart`, and `boya_overlay.dart`**

  Register `WidgetsBinding.instance.addObserver(this)` once in `BoyaOverlayState.initState` (only when `isEnabled`) and remove in `dispose()`. In `didPopRoute()`, short-circuit `return false` when `!_overlayController.isOpen`; when open, call `await _navigatorKey.currentState?.maybePop()` — if it did not pop (at root), call `_overlayController.close()`, and always return `true`. Subscribe to `controller.storage.updates` to raise unread error badge on `ErrorBoyaEvent` or `HttpBoyaEvent` with `(statusCode ?? 0) >= 500`.

- [ ] **Step 4: Run test & analyze**

  Run: `flutter test packages/boya_flutter/test/overlay/boya_overlay_test.dart && dart analyze --fatal-infos packages/boya_flutter`
  Expected: PASS.

- [ ] **Step 5: Commit**

  ```bash
  git add packages/boya_flutter
  git commit -m "feat(boya_flutter): implement BoyaOverlay, draggable bubble, and go_router-safe back handling"
  ```

---

### Task 15: `UnifiedTimelineController` & `UnifiedTimelineScreen`

**Files:**
- Create: `packages/boya_flutter/lib/src/timeline/unified_timeline_controller.dart`
- Create: `packages/boya_flutter/lib/src/timeline/event_list_tile.dart`
- Create: `packages/boya_flutter/lib/src/timeline/unified_timeline_screen.dart`
- Modify: `packages/boya_flutter/lib/src/overlay/boya_overlay.dart` (wire default inspector screen)
- Test: `packages/boya_flutter/test/timeline/unified_timeline_test.dart`

**Interfaces:**
- Consumes: `boya_core` (`BoyaController`, `BoyaEvent`, `HttpBoyaEvent`, `ErrorBoyaEvent`, `StateBoyaEvent`, `RouteBoyaEvent`, `LogBoyaEvent`, `BoyaCompute`), `BoyaTheme`, `BoyaColors`, formatters (Task 12).
- Produces:
  - `enum BoyaTimelineFilter { all, http, error, state, route, log }`.
  - `final class UnifiedTimelineController extends ChangeNotifier`: listens to `storage.updates` with `~100ms` throttle, `150ms` debounced search (via `BoyaCompute.searchEvents`), exposes `events` (filtered snapshot), `filter`, `countsByFilter`, `searchQuery`, `selectedEvent`, `selectEvent(BoyaEvent?)`, `clearAll()`, `Future<String> buildSummary()`.
  - `UnifiedTimelineScreen({required BoyaController controller, required VoidCallback onClose, Widget Function(BuildContext, BoyaEvent)? detailBuilder})`:
    - Compact `48dp` top bar (`Boya`, `count/maxCapacity`, Search toggle, Copy Summary, Clear All with confirm dialog, Close `X`).
    - Sticky search field (toggleable) + scrollable horizontal filter chips with counts.
    - `ListView.builder` rendering oldest-first storage snapshot in reverse ($O(1)$ indexing).
    - `EventListTile`: `3dp` left category accent bar, 2 compact rows, HTTP status badge / category badge, amber clock icon for slow requests (`durationMs > slowRequestThreshold.inMilliseconds`), mini spinner for in-flight requests, search keyword highlight.
    - Responsive split: `< 720dp` single-pane (pushes detail route on dedicated `Navigator`), `>= 720dp` master-detail split (`400dp` left panel, detail right panel).

- [ ] **Step 1: Write failing widget tests in `packages/boya_flutter/test/timeline/unified_timeline_test.dart`**

  - Filter chips (`All`, `HTTP`, `Error`, `State`, `Route`, `Log`) show accurate counts and filter visible rows.
  - Burst of 50 events within 20ms throttles notifications (≤ 2 rebuild bursts after 120ms pump).
  - Search input debounces `150ms` and matches URL / error / state / route / log text.
  - Slow request (`durationMs > threshold`) renders amber `Icons.schedule`; in-flight HTTP renders mini progress indicator.
  - Clear All shows confirmation dialog; confirming clears storage and updates counter to `0/500`.
  - Responsive layout: at `400x800` tapping an item pushes detail route; at `1024x768` renders master-detail split view side by side.

- [ ] **Step 2: Run test to verify it fails**

  Run: `flutter test packages/boya_flutter/test/timeline/unified_timeline_test.dart`
  Expected: FAIL.

- [ ] **Step 3: Implement `unified_timeline_controller.dart`, `event_list_tile.dart`, and `unified_timeline_screen.dart`**

  Use `Timer`-based `100ms` throttle on `storage.updates` (trailing flush so the final event always appears!) and `150ms` debounce on search. Use `Clipboard.setData` for **Copy Summary** with SnackBar feedback on the isolated `ScaffoldMessenger`.

- [ ] **Step 4: Run test & analyze**

  Run: `flutter test packages/boya_flutter/test/timeline/unified_timeline_test.dart && dart analyze --fatal-infos packages/boya_flutter`
  Expected: PASS.

- [ ] **Step 5: Commit**

  ```bash
  git add packages/boya_flutter
  git commit -m "feat(boya_flutter): implement throttled UnifiedTimelineScreen and master-detail layout"
  ```

---

### Task 16: Collapsible Lazy `BoyaJsonViewer`

**Files:**
- Create: `packages/boya_flutter/lib/src/widgets/boya_json_viewer.dart`
- Test: `packages/boya_flutter/test/widgets/boya_json_viewer_test.dart`

**Interfaces:**
- Consumes: `boya_core` (`BoyaPayload`, `BoyaBodyStatus`, `BoyaCompute`, `BoyaConstants`), `BoyaTheme`, `BoyaColors`, `formatBytes` (Task 12).
- Produces:
  - `final class BoyaJsonViewer extends StatefulWidget`: `({required BoyaPayload? payload, int isolateThresholdBytes = BoyaConstants.isolateThresholdBytes})`.

- [ ] **Step 1: Write failing widget tests in `packages/boya_flutter/test/widgets/boya_json_viewer_test.dart`**

  - `payload == null` renders `"No body"`.
  - `BoyaBodyStatus.pending` renders `"Redacting payload..."` + progress indicator (never `"No body"`).
  - `BoyaBodyStatus.failed` renders error banner with `errorReason`.
  - `BoyaBodyStatus.skippedBinary` renders MIME type + formatted `Content-Length` (no raw binary, no image widget).
  - `isTruncated == true` renders yellow warning banner mentioning `1.0 MiB` and formatted `originalByteLength`.
  - Valid JSON renders **Tree View** lazily via `ListView.builder`: tapping `{ 2 keys }` / `[ 3 items ]` toggles expand/collapse; toggling **Raw Text** shows `SelectionArea` monospace text (non-JSON/XML falls back cleanly to Raw Text).
  - Copy node icon & Copy All copy valid JSON/value to clipboard (mock `Clipboard` platform channel).
  - Large JSON (`> 50 KiB`) parses via `BoyaCompute` without throwing and renders only visible flattened nodes lazily.

- [ ] **Step 2: Run test to verify it fails**

  Run: `flutter test packages/boya_flutter/test/widgets/boya_json_viewer_test.dart`
  Expected: FAIL.

- [ ] **Step 3: Implement `boya_json_viewer.dart`**

  Flatten only **currently expanded** nodes into a `List<_JsonTreeRow>` and feed it to `ListView.builder` (shrink-safe or bounded height, never a `Column` of hundreds of nodes). Offload `jsonDecode` / `buildPrettyJson` to `BoyaCompute` when raw string byte length `> isolateThresholdBytes`. Wrap Raw Text in `SelectionArea`.

- [ ] **Step 4: Run test & analyze**

  Run: `flutter test packages/boya_flutter/test/widgets/boya_json_viewer_test.dart && dart analyze --fatal-infos packages/boya_flutter`
  Expected: PASS.

- [ ] **Step 5: Commit**

  ```bash
  git add packages/boya_flutter
  git commit -m "feat(boya_flutter): implement lazy BoyaJsonViewer with BoyaBodyStatus banners"
  ```

---

### Task 17: `HttpDetailScreen`, Non-HTTP Detail Screens, & Final Barrel Export

**Files:**
- Create: `packages/boya_flutter/lib/src/detail/http_detail_screen.dart`
- Create: `packages/boya_flutter/lib/src/detail/non_http_detail_screens.dart`
- Create: `packages/boya_flutter/lib/src/detail/event_detail_view.dart`
- Modify: `packages/boya_flutter/lib/src/timeline/unified_timeline_screen.dart` (default `detailBuilder: EventDetailView`)
- Modify: `packages/boya_flutter/lib/boya_flutter.dart`
- Modify: `packages/boya_flutter/example/main.dart`
- Test: `packages/boya_flutter/test/detail/detail_screens_test.dart`

**Interfaces:**
- Consumes: `boya_core` (`BoyaEvent` subclasses, `BoyaCompute`, `BoyaBodyStatus`), `BoyaTheme`, `BoyaColors`, formatters (Task 12), `BoyaJsonViewer` (Task 16).
- Produces:
  - `EventDetailView({required BoyaEvent event})` (exhaustive `switch` over `BoyaEvent`).
  - `HttpDetailScreen({required HttpBoyaEvent event})`: sticky summary header (METHOD, status code, duration, payload size, expandable selectable URL), quick actions (**Copy cURL**, **Copy URL**, **Copy Summary**), 3 tabs (`Overview`, `Request`, `Response`), collapsible Query Parameters (decoded `[REDACTED]`), collapsible Headers (muted italic `[REDACTED]`), `BoyaJsonViewer` for request & response bodies.
  - `ErrorDetailView`, `StateDetailView` (stacked narrow / side-by-side wide), `RouteDetailView` (action, `routeType`, `navigatorScope`, `Previous → Current`, redacted `arguments`), `LogDetailView` (`level`, `tag`, `message`, redacted `metadata`).
  - Final strict barrel export in `packages/boya_flutter/lib/boya_flutter.dart` (exporting `BoyaOverlay`, `BoyaOverlayController`, `BoyaTheme`, `BoyaColors`, `BoyaRouteObserver`, `BoyaErrorHandler`, `UnifiedTimelineScreen`, `BoyaTimelineFilter`, `EventDetailView`, `HttpDetailScreen`, `BoyaJsonViewer`).

- [ ] **Step 1: Write failing widget tests in `packages/boya_flutter/test/detail/detail_screens_test.dart`**

  - `HttpDetailScreen`: renders all 3 tabs (`Overview`, `Request`, `Response`); `Request` tab decodes `%5BREDACTED%5D` query param to `[REDACTED]` and styles redacted header values in italic muted style.
  - **Copy cURL** copies output from `BoyaCompute.buildCurlCommand` to clipboard; when `requestBody.status == pending`, omits `-d` and shows warning SnackBar; when `isTruncated == true`, includes `# WARNING:`.
  - `ErrorDetailView` shows source tag, `SelectionArea` stack trace, and **Copy Stack Trace** button.
  - `StateDetailView` renders `targetName`, `eventName`, `previousState`, `nextState` (side-by-side at width `>= 720dp`).
  - `RouteDetailView` renders `PUSH`, `POPUP`/`PAGE`, `navigatorScope`, `Previous → Current`, and redacted `arguments`.
  - `LogDetailView` renders `tag`, `message`, and redacted `metadata`.

- [ ] **Step 2: Run test to verify it fails**

  Run: `flutter test packages/boya_flutter/test/detail/detail_screens_test.dart`
  Expected: FAIL.

- [ ] **Step 3: Implement detail screens, wire `EventDetailView`, finalize `lib/boya_flutter.dart`, and update `example/main.dart`**

  Verify `boya_flutter/pubspec.yaml` and `lib/` contain zero imports of `bloc`, `flutter_bloc`, `riverpod`, `provider`, `get`, `sensors_plus`, or `package:*/src/*`.

- [ ] **Step 4: Run all `boya_flutter` tests, strict analysis, and format**

  Run: `flutter test packages/boya_flutter && dart analyze --fatal-infos packages/boya_flutter && dart format --output=none --set-exit-if-changed packages/boya_flutter`
  Expected: PASS with zero issues.

- [ ] **Step 5: Commit**

  ```bash
  git add packages/boya_flutter
  git commit -m "feat(boya_flutter): add HTTP and non-HTTP detail screens and strict barrel exports"
  ```

---

## Fase 5 — `examples/boya_example` & Audit `pana`

### Task 18: Integrated Demo App (`examples/boya_example`)

**Files:**
- Create: `examples/boya_example/lib/demo_api.dart`
- Create: `examples/boya_example/lib/demo_bloc.dart`
- Create: `examples/boya_example/lib/demo_router.dart`
- Create: `examples/boya_example/lib/demo_screens.dart`
- Modify: `examples/boya_example/lib/main.dart`
- Create: `examples/boya_example/test/widget_test.dart`

**Interfaces:**
- Consumes: `boya_core`, `boya_dio`, `boya_bloc`, `boya_flutter`, `dio`, `flutter_bloc`, `go_router`.
- Produces: runnable demo app showing `< 5 minute` integration with `Boya.init(config: const BoyaConfig(enabled: kDebugMode))`, `BoyaDioInterceptor()` (registered last), `BoyaBlocObserver()`, `BoyaErrorHandler.install(Boya.instance)`, `BoyaOverlay` in `MaterialApp.router` `builder`, and `StatefulShellRoute.indexedStack` with separate `BoyaRouteObserver(navigatorScope: ...)` per `Navigator` (`root`, `branch-http`, `branch-state`).

- [ ] **Step 1: Write failing smoke test in `examples/boya_example/test/widget_test.dart`**

  Pumps `BoyaExampleApp`, taps mock HTTP 200 trigger, triggers BLoC event, opens popup dialog (`PopupRoute`), opens Boya Inspector via `BoyaOverlay.open(context)`, verifies HTTP, State, and Route events appear in `UnifiedTimelineScreen`.

- [ ] **Step 2: Run test to verify it fails**

  Run: `flutter test examples/boya_example/test/widget_test.dart`
  Expected: FAIL.

- [ ] **Step 3: Implement demo API (mock `HttpClientAdapter` offline-safe), BLoC/Cubit (with redacted `toString()` field), `GoRouter` with `StatefulShellRoute`, and trigger buttons**

  Provide buttons covering: HTTP `200`, `401 → retry → 200`, `500`, slow `> 2s`, `500 KB` JSON with nested tokens, `ResponseType.stream` / `image/png` binary bypass, `FormData` upload metadata, sensitive headers/query/userinfo, BLoC/Cubit state transitions, `PopupRoute` dialog, `FlutterError` throw, manual `Boya.instance.recordError`, and `Boya.instance.info`/`warning`/`error`.

- [ ] **Step 4: Run example tests & analyze**

  Run: `flutter test examples/boya_example && dart analyze --fatal-infos examples/boya_example`
  Expected: PASS.

- [ ] **Step 5: Commit**

  ```bash
  git add examples/boya_example
  git commit -m "feat(example): build integrated boya_example with Dio, BLoC, and GoRouter"
  ```

---

### Task 19: `500 KB` JSON Performance Test & Workspace Quality Gates

**Files:**
- Create: `examples/boya_example/test/large_json_perf_test.dart`
- Modify: `examples/boya_example/README.md` (document manual DevTools frame-budget check command)

**Interfaces:**
- Consumes: entire workspace (`boya_core`, `boya_dio`, `boya_bloc`, `boya_flutter`, `examples/boya_example`).
- Produces: verified end-to-end `500 KB` JSON redaction/parsing/rendering test and green Definition of Done commands.

- [ ] **Step 1: Write `examples/boya_example/test/large_json_perf_test.dart`**

  Send a `500 KB` JSON response (with nested `access_token` keys) through `Dio` + `BoyaDioInterceptor`, assert `BoyaBodyStatus.pending` shell records immediately with accurate `durationMs`, wait for `BoyaCompute` patch to `captured` with zero leaked tokens, pump `BoyaJsonViewer` with the captured payload, toggle Raw Text, and verify no exceptions and bounded visible widget count (lazy rendering).

- [ ] **Step 2: Run full workspace Definition of Done checks**

  Run:
  ```bash
  dart format --output=none --set-exit-if-changed . && melos run analyze && melos run test
  ```
  Expected: Exit code `0` across all packages and example app. (Also document manual `flutter run --profile` DevTools frame-timing check `< 16ms` on physical mid-range device in `examples/boya_example/README.md`, as headless unit tests cannot substitute for hardware GPU timing.)

- [ ] **Step 3: Commit**

  ```bash
  git add examples/boya_example
  git commit -m "test(example): add 500 KB JSON pipeline test and profiling notes"
  ```

---

### Task 20: `pub.dev` Metadata Polish, Dry-Run Publish, & `pana` 160/160 Audit

**Files:**
- Modify (as needed from audit findings): `packages/{boya_core,boya_dio,boya_bloc,boya_flutter}/{README.md,CHANGELOG.md,pubspec.yaml,example/main.dart,lib/**}`

**Interfaces:**
- Consumes: Tasks 1–19.
- Produces: all 4 publishable packages passing `dart pub publish --dry-run` and `pana` `160/160` pub points across all 6 platforms (Android, iOS, Linux, macOS, Windows, Web).

- [ ] **Step 1: Polish documentation & `< 5 min` Quick Start `README.md` for all 4 packages**

  Verify each `README.md` includes: concise summary, feature list, installation snippet, valid Quick Start matching real APIs, and `pubspec.yaml` description length strictly `60–180` chars.

- [ ] **Step 2: Run `dart pub publish --dry-run` on all 4 packages**

  Run:
  ```bash
  (cd packages/boya_core && dart pub publish --dry-run) && \
  (cd packages/boya_dio && dart pub publish --dry-run) && \
  (cd packages/boya_bloc && dart pub publish --dry-run) && \
  (cd packages/boya_flutter && dart pub publish --dry-run)
  ```
  Expected: `Package has 0 warnings.` for `boya_core`; for `boya_dio`, `boya_bloc`, and `boya_flutter`, zero warnings other than the expected pre-publish notice if `boya_core: ^0.1.0` is not yet live on `pub.dev` (recommended release order: publish `boya_core` first, then `boya_dio`, `boya_bloc`, `boya_flutter`).

- [ ] **Step 3: Run `pana` audit on all 4 packages (using real `pana 0.23.20` flags)**

  Run:
  ```bash
  pana --project-root . --exit-code-threshold 0 packages/boya_core && \
  pana --project-root . --exit-code-threshold 0 packages/boya_dio && \
  pana --project-root . --exit-code-threshold 0 packages/boya_bloc && \
  pana --project-root . --exit-code-threshold 0 packages/boya_flutter
  ```
  Expected: **160/160 pub points** on each package (30 conventions, 20 documentation, 20 6-platform support incl. Web, 50 static analysis, 40 up-to-date dependencies). Fix any reported deduction inside the owning package and re-run Step 3 plus `dart format --output=none --set-exit-if-changed . && melos run analyze && melos run test`.

- [ ] **Step 4: Commit audit fixes**

  ```bash
  git add packages
  git commit -m "docs: polish READMEs and achieve 160/160 pana score across MVP packages"
  ```
