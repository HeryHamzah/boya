# boya_bloc

`BlocObserver` adapter for **Boya** (*Flutter In-App HTTP Inspector & Unified Event Logger*).

## Planned Scope (`v0.1.0`)

- Thin `BoyaBlocObserver` depending only on `boya_core` and `bloc`.
- Granular toggles for `onCreate`, `onEvent`, `onChange`, `onTransition`, `onError`, and `onClose`.
- Optional `delegate` observer forwarding so existing observers stay intact.

## Installation

```yaml
dependencies:
  boya_bloc: ^0.1.0
```

## Status

Workspace scaffold (`0.1.0`). Implementation follows in the next phase.
