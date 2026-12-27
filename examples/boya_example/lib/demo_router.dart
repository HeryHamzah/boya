import 'package:boya_flutter/boya_flutter.dart';
// ignore: deprecated_member_use, keeps compatibility with flutter: '>=3.27.0'.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'demo_api.dart';
import 'demo_screens.dart';

/// Builds a [GoRouter] using [StatefulShellRoute.indexedStack] with a separate
/// [BoyaRouteObserver] attached to each [Navigator] scope.
GoRouter createDemoRouter({
  required DemoApi api,
  required ValueNotifier<ThemeMode> themeModeNotifier,
}) {
  return GoRouter(
    initialLocation: '/http',
    observers: <NavigatorObserver>[
      BoyaRouteObserver(navigatorScope: 'root'),
    ],
    routes: <RouteBase>[
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return DemoShellScaffold(
            navigationShell: navigationShell,
            themeModeNotifier: themeModeNotifier,
          );
        },
        branches: <StatefulShellBranch>[
          StatefulShellBranch(
            observers: <NavigatorObserver>[
              BoyaRouteObserver(navigatorScope: 'branch-http'),
            ],
            routes: <RouteBase>[
              GoRoute(
                path: '/http',
                name: 'http-demo',
                builder: (context, state) => HttpDemoScreen(api: api),
                routes: <RouteBase>[
                  GoRoute(
                    path: 'detail',
                    name: 'http-detail',
                    builder: (context, state) => const BranchDetailScreen(
                      title: 'HTTP Branch Detail',
                      scope: 'branch-http',
                    ),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            observers: <NavigatorObserver>[
              BoyaRouteObserver(navigatorScope: 'branch-state'),
            ],
            routes: <RouteBase>[
              GoRoute(
                path: '/state',
                name: 'state-demo',
                builder: (context, state) => const StateToolsDemoScreen(),
                routes: <RouteBase>[
                  GoRoute(
                    path: 'detail',
                    name: 'state-detail',
                    builder: (context, state) => const BranchDetailScreen(
                      title: 'State Branch Detail',
                      scope: 'branch-state',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
}
