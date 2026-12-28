import 'package:boya_core/boya_core.dart';
import 'package:flutter/widgets.dart';

/// [NavigatorObserver] that records route transitions into a [BoyaController].
///
/// Attach a separate instance to each [Navigator] when using `go_router` with
/// `ShellRoute` or `StatefulShellRoute`, setting [navigatorScope] to identify
/// each stack.
final class BoyaRouteObserver extends NavigatorObserver {
  /// Creates a route observer reporting to [controller] (or [Boya.instance]).
  BoyaRouteObserver({
    BoyaController? controller,
    this.navigatorScope,
    this.trackPopupRoutes = true,
  }) : _controller = controller;

  final BoyaController? _controller;

  /// Optional label identifying the observed navigator (for example a branch).
  final String? navigatorScope;

  /// Whether [PopupRoute] transitions (dialogs, sheets) are recorded.
  final bool trackPopupRoutes;

  BoyaController get _resolvedController => _controller ?? Boya.instance;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _record(
      action: BoyaRouteAction.push,
      route: route,
      previousRoute: previousRoute,
    );
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _record(
      action: BoyaRouteAction.pop,
      route: route,
      previousRoute: previousRoute,
    );
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final target = newRoute ?? oldRoute;
    if (target == null) {
      return;
    }
    _record(
      action: BoyaRouteAction.replace,
      route: target,
      previousRoute: oldRoute,
      routeNameOverride: newRoute?.settings.name,
      argumentsOverride: newRoute?.settings.arguments,
    );
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _record(
      action: BoyaRouteAction.remove,
      route: route,
      previousRoute: previousRoute,
    );
  }

  void _record({
    required BoyaRouteAction action,
    required Route<dynamic> route,
    required Route<dynamic>? previousRoute,
    String? routeNameOverride,
    Object? argumentsOverride,
  }) {
    final controller = _resolvedController;
    if (!controller.isEnabled) {
      return;
    }
    final routeType = _classify(route);
    if (!trackPopupRoutes && routeType == BoyaRouteType.popup) {
      return;
    }
    controller.recordRoute(
      action: action,
      routeType: routeType,
      navigatorScope: navigatorScope,
      routeName: action == BoyaRouteAction.replace
          ? routeNameOverride
          : route.settings.name,
      previousRouteName: previousRoute?.settings.name,
      arguments: action == BoyaRouteAction.replace
          ? argumentsOverride
          : route.settings.arguments,
    );
  }

  BoyaRouteType _classify(Route<dynamic> route) {
    if (route is PageRoute<dynamic>) {
      return BoyaRouteType.page;
    }
    if (route is PopupRoute<dynamic>) {
      return BoyaRouteType.popup;
    }
    return BoyaRouteType.other;
  }
}
