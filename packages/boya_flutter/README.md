# boya_flutter

Flutter in-app inspector UI, route observer, and error handler for **Boya** (*Flutter In-App HTTP Inspector & Unified Event Logger*).

## Planned Scope (`v0.1.0`)

- Isolated-`Navigator` `BoyaOverlay` designed for `MaterialApp.builder` with `go_router` + `StatefulShellRoute` back-button safety.
- Throttled `UnifiedTimelineScreen` with category filters and search.
- Lazy collapsible `BoyaJsonViewer`, `HttpDetailScreen` with `Copy as cURL` and `Copy Summary`.
- Built-in `BoyaRouteObserver` and idempotent `BoyaErrorHandler`.
- Zero external state-management or sensor dependencies.

## Installation

```yaml
dependencies:
  boya_flutter: ^0.1.0
```

## Status

Workspace scaffold (`0.1.0`). Implementation follows in the next phase.
