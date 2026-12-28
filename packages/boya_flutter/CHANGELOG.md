## 0.1.0

- Initial release of `boya_flutter`.
- Added `BoyaTheme` and `BoyaColors` adaptive dark/light Material 3 tokens and compact formatting helpers.
- Added `BoyaRouteObserver` (`navigatorScope`, `trackPopupRoutes`) and idempotent `BoyaErrorHandler` with safe `detach()`.
- Added `BoyaOverlay` (fixed host slot, isolated `Navigator`, `go_router` + `StatefulShellRoute` back-button safety), `BoyaOverlayController`, and draggable `48x48dp` floating bubble with unread error badge.
- Added throttled `UnifiedTimelineScreen` with debounced search, category filters, **Copy Summary**, and responsive master-detail layout (`>= 720dp`).
- Added lazy collapsible `BoyaJsonViewer` with `BoyaBodyStatus` banners and `BoyaCompute` offload for large payloads.
- Added `HttpDetailScreen` (3 tabs, decoded redacted query params, **Copy cURL**, **Copy URL**, **Copy Summary**) and `EventDetailView` for Error, State, Route, and Log events.
