import 'dart:ui';

import 'package:boya_core/boya_core.dart';
import 'package:boya_flutter/boya_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

final class _ThrowingErrorObject {
  @override
  String toString() => throw StateError('broken toString');
}

final class _TestPageRoute extends PageRoute<void> {
  _TestPageRoute({required super.settings});

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) =>
      const SizedBox.shrink();

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => Duration.zero;
}

final class _TestPopupRoute extends PopupRoute<void> {
  _TestPopupRoute({required super.settings});

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => null;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) =>
      const SizedBox.shrink();

  @override
  Duration get transitionDuration => Duration.zero;
}

final class _TestOtherRoute extends Route<void> {
  _TestOtherRoute({required super.settings});
}

void main() {
  group('BoyaRouteObserver', () {
    late BoyaController controller;

    setUp(() {
      controller = BoyaController.create(
        config: const BoyaConfig(enabled: true),
      );
    });

    tearDown(() {
      controller.dispose();
      Boya.reset();
    });

    test('records push, pop, replace, and remove with scope and route names',
        () {
      final observer = BoyaRouteObserver(
        controller: controller,
        navigatorScope: 'branch-home',
      );
      final home = _TestPageRoute(settings: const RouteSettings(name: '/home'));
      final detail = _TestPageRoute(
        settings: const RouteSettings(name: '/detail'),
      );
      final replaced = _TestPageRoute(
        settings: const RouteSettings(name: '/replaced'),
      );

      observer
        ..didPush(detail, home)
        ..didPop(detail, home)
        ..didReplace(newRoute: replaced, oldRoute: home)
        ..didRemove(replaced, null);

      final events = controller.storage.getAll().cast<RouteBoyaEvent>();
      expect(events, hasLength(4));

      expect(events[0].action, BoyaRouteAction.push);
      expect(events[0].routeType, BoyaRouteType.page);
      expect(events[0].navigatorScope, 'branch-home');
      expect(events[0].routeName, '/detail');
      expect(events[0].previousRouteName, '/home');

      expect(events[1].action, BoyaRouteAction.pop);
      expect(events[1].routeName, '/detail');
      expect(events[1].previousRouteName, '/home');

      expect(events[2].action, BoyaRouteAction.replace);
      expect(events[2].routeName, '/replaced');
      expect(events[2].previousRouteName, '/home');

      expect(events[3].action, BoyaRouteAction.remove);
      expect(events[3].routeName, '/replaced');
      expect(events[3].previousRouteName, isNull);
    });

    test('classifies PageRoute, PopupRoute, and custom Route accurately', () {
      final observer = BoyaRouteObserver(controller: controller);
      observer
        ..didPush(
          _TestPageRoute(settings: const RouteSettings(name: '/page')),
          null,
        )
        ..didPush(
          _TestPopupRoute(settings: const RouteSettings(name: '/dialog')),
          null,
        )
        ..didPush(
          _TestOtherRoute(settings: const RouteSettings(name: '/other')),
          null,
        );

      final events = controller.storage.getAll().cast<RouteBoyaEvent>();
      expect(
        events.map((e) => e.routeType).toList(),
        [BoyaRouteType.page, BoyaRouteType.popup, BoyaRouteType.other],
      );
    });

    test('ignores PopupRoute when trackPopupRoutes is false', () {
      final observer = BoyaRouteObserver(
        controller: controller,
        trackPopupRoutes: false,
      );
      observer
        ..didPush(
          _TestPopupRoute(settings: const RouteSettings(name: '/dialog')),
          null,
        )
        ..didPop(
          _TestPopupRoute(settings: const RouteSettings(name: '/dialog')),
          null,
        )
        ..didReplace(
          newRoute: _TestPopupRoute(
            settings: const RouteSettings(name: '/dialog2'),
          ),
          oldRoute: null,
        )
        ..didRemove(
          _TestPopupRoute(settings: const RouteSettings(name: '/dialog2')),
          null,
        )
        ..didPush(
          _TestPageRoute(settings: const RouteSettings(name: '/page')),
          null,
        );

      final events = controller.storage.getAll().cast<RouteBoyaEvent>();
      expect(events, hasLength(1));
      expect(events.single.routeName, '/page');
    });

    test('redacts sensitive Map RouteSettings.arguments before storage', () {
      final observer = BoyaRouteObserver(controller: controller);
      observer.didPush(
        _TestPageRoute(
          settings: const RouteSettings(
            name: '/auth',
            arguments: <String, dynamic>{
              'token': 'top-secret-token',
              'password': 'hunter2',
              'user': 'alice',
            },
          ),
        ),
        null,
      );

      final event = controller.storage.getAll().single as RouteBoyaEvent;
      expect(event.arguments, isNotNull);
      expect(event.arguments, isNot(contains('top-secret-token')));
      expect(event.arguments, isNot(contains('hunter2')));
      expect(event.arguments, contains('[REDACTED]'));
      expect(event.arguments, contains('alice'));
    });

    test('is inert when controller is disabled', () {
      final disabled = BoyaController.create(
        config: const BoyaConfig(enabled: false),
      );
      final observer = BoyaRouteObserver(controller: disabled);
      observer.didPush(
        _TestPageRoute(settings: const RouteSettings(name: '/ignored')),
        null,
      );

      expect(disabled.storage.getAll(), isEmpty);
    });
  });

  group('BoyaErrorHandler', () {
    FlutterExceptionHandler? originalFlutterHandler;
    ErrorCallback? originalPlatformHandler;
    late BoyaController controller;

    setUp(() {
      originalFlutterHandler = FlutterError.onError;
      originalPlatformHandler = PlatformDispatcher.instance.onError;
      controller = BoyaController.create(
        config: const BoyaConfig(enabled: true),
      );
    });

    tearDown(() {
      BoyaErrorHandler.detach();
      FlutterError.onError = originalFlutterHandler;
      PlatformDispatcher.instance.onError = originalPlatformHandler;
      controller.dispose();
    });

    test('install is idempotent and chains previous handlers', () {
      final priorFlutterCalls = <FlutterErrorDetails>[];
      final priorPlatformCalls = <Object>[];

      FlutterError.onError = priorFlutterCalls.add;
      PlatformDispatcher.instance.onError = (error, stack) {
        priorPlatformCalls.add(error);
        return true;
      };

      expect(BoyaErrorHandler.isInstalled, isFalse);
      BoyaErrorHandler.install(controller);
      final wrapperAfterFirstFlutter = FlutterError.onError;
      final wrapperAfterFirstPlatform = PlatformDispatcher.instance.onError;
      BoyaErrorHandler.install(controller);

      expect(BoyaErrorHandler.isInstalled, isTrue);
      expect(FlutterError.onError, same(wrapperAfterFirstFlutter));
      expect(
        PlatformDispatcher.instance.onError,
        same(wrapperAfterFirstPlatform),
      );

      FlutterError.onError!(
        FlutterErrorDetails(
          exception: StateError('flutter boom'),
          stack: StackTrace.current,
        ),
      );
      final handled = PlatformDispatcher.instance.onError!(
        ArgumentError('platform boom'),
        StackTrace.current,
      );

      expect(handled, isTrue);
      expect(priorFlutterCalls, hasLength(1));
      expect(priorPlatformCalls, hasLength(1));

      final events = controller.storage.getAll().cast<ErrorBoyaEvent>();
      expect(events, hasLength(2));
      expect(events[0].source, BoyaErrorSource.flutterError);
      expect(events[0].error, contains('flutter boom'));
      expect(events[1].source, BoyaErrorSource.platformDispatcher);
      expect(events[1].error, contains('platform boom'));
    });

    test('detach restores original handlers when wrapper is outermost', () {
      void priorFlutter(FlutterErrorDetails details) {}
      bool priorPlatform(Object error, StackTrace stack) => false;

      FlutterError.onError = priorFlutter;
      PlatformDispatcher.instance.onError = priorPlatform;

      BoyaErrorHandler.install(controller);
      expect(BoyaErrorHandler.isInstalled, isTrue);

      BoyaErrorHandler.detach();
      expect(BoyaErrorHandler.isInstalled, isFalse);
      expect(FlutterError.onError, same(priorFlutter));
      expect(PlatformDispatcher.instance.onError, same(priorPlatform));
    });

    test('detach switches to pass-through when wrapped by another SDK', () {
      var priorFlutterCount = 0;
      var priorPlatformCount = 0;
      FlutterError.onError = (_) => priorFlutterCount++;
      PlatformDispatcher.instance.onError = (_, __) {
        priorPlatformCount++;
        return false;
      };

      BoyaErrorHandler.install(controller);
      final boyaFlutterWrapper = FlutterError.onError!;
      final boyaPlatformWrapper = PlatformDispatcher.instance.onError!;
      addTearDown(() {
        FlutterError.onError = boyaFlutterWrapper;
        PlatformDispatcher.instance.onError = boyaPlatformWrapper;
      });

      // Third-party crash SDK wraps Boya's handlers after install().
      var sdkFlutterCount = 0;
      var sdkPlatformCount = 0;
      FlutterError.onError = (details) {
        sdkFlutterCount++;
        boyaFlutterWrapper(details);
      };
      PlatformDispatcher.instance.onError = (error, stack) {
        sdkPlatformCount++;
        return boyaPlatformWrapper(error, stack);
      };
      final sdkFlutterWrapper = FlutterError.onError;
      final sdkPlatformWrapper = PlatformDispatcher.instance.onError;

      // Detach must keep outer SDK intact and turn Boya into a pass-through.
      BoyaErrorHandler.detach();
      expect(BoyaErrorHandler.isInstalled, isFalse);
      expect(FlutterError.onError, same(sdkFlutterWrapper));
      expect(PlatformDispatcher.instance.onError, same(sdkPlatformWrapper));

      FlutterError.onError!(
        FlutterErrorDetails(exception: Exception('detached flutter')),
      );
      final platformResult = PlatformDispatcher.instance.onError!(
        Exception('detached platform'),
        StackTrace.current,
      );

      expect(platformResult, isFalse);
      expect(sdkFlutterCount, 1);
      expect(sdkPlatformCount, 1);
      expect(priorFlutterCount, 1);
      expect(priorPlatformCount, 1);
      expect(controller.storage.getAll(), isEmpty);

      // Re-installing re-activates recording without stacking wrappers.
      BoyaErrorHandler.install(controller);
      expect(BoyaErrorHandler.isInstalled, isTrue);
      expect(FlutterError.onError, same(sdkFlutterWrapper));
      expect(PlatformDispatcher.instance.onError, same(sdkPlatformWrapper));

      FlutterError.onError!(
        FlutterErrorDetails(exception: Exception('reinstalled flutter')),
      );
      PlatformDispatcher.instance.onError!(
        Exception('reinstalled platform'),
        StackTrace.current,
      );

      expect(sdkFlutterCount, 2);
      expect(sdkPlatformCount, 2);
      expect(priorFlutterCount, 2);
      expect(priorPlatformCount, 2);
      expect(controller.storage.getAll(), hasLength(2));
    });

    test('detach handles mixed external wrap independently', () {
      void priorFlutter(FlutterErrorDetails details) {}
      bool priorPlatform(Object error, StackTrace stack) => false;
      FlutterError.onError = priorFlutter;
      PlatformDispatcher.instance.onError = priorPlatform;

      BoyaErrorHandler.install(controller);
      final boyaFlutterWrapper = FlutterError.onError!;
      addTearDown(() {
        FlutterError.onError = boyaFlutterWrapper;
      });

      void sdkFlutter(FlutterErrorDetails details) {
        boyaFlutterWrapper(details);
      }

      FlutterError.onError = sdkFlutter;

      BoyaErrorHandler.detach();
      expect(FlutterError.onError, same(sdkFlutter));
      expect(PlatformDispatcher.instance.onError, same(priorPlatform));
    });

    test('chains previous handlers even when recording throws', () {
      var priorFlutterCalled = false;
      var priorPlatformCalled = false;
      FlutterError.onError = (_) => priorFlutterCalled = true;
      PlatformDispatcher.instance.onError = (_, __) {
        priorPlatformCalled = true;
        return true;
      };

      BoyaErrorHandler.install(controller);
      FlutterError.onError!(
        FlutterErrorDetails(exception: _ThrowingErrorObject()),
      );
      final handled = PlatformDispatcher.instance.onError!(
        _ThrowingErrorObject(),
        StackTrace.current,
      );

      expect(priorFlutterCalled, isTrue);
      expect(priorPlatformCalled, isTrue);
      expect(handled, isTrue);
    });

    test('install with disabled controller does not wrap handlers', () {
      void priorFlutter(FlutterErrorDetails details) {}
      bool priorPlatform(Object error, StackTrace stack) => false;

      FlutterError.onError = priorFlutter;
      PlatformDispatcher.instance.onError = priorPlatform;

      final disabled = BoyaController.create(
        config: const BoyaConfig(enabled: false),
      );
      BoyaErrorHandler.install(disabled);

      expect(BoyaErrorHandler.isInstalled, isFalse);
      expect(FlutterError.onError, same(priorFlutter));
      expect(PlatformDispatcher.instance.onError, same(priorPlatform));
    });
  });
}
