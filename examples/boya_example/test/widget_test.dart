import 'package:boya_bloc/boya_bloc.dart';
import 'package:boya_core/boya_core.dart';
import 'package:boya_example/demo_api.dart';
import 'package:boya_example/main.dart';
import 'package:boya_flutter/boya_flutter.dart';
// ignore: deprecated_member_use, keeps compatibility with flutter: '>=3.27.0'.
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late BlocObserver previousObserver;

  setUp(() {
    previousObserver = Bloc.observer;
    final controller = Boya.init(config: const BoyaConfig(enabled: true));
    BoyaErrorHandler.install(controller);
    Bloc.observer = BoyaBlocObserver();
  });

  tearDown(() {
    Bloc.observer = previousObserver;
    BoyaErrorHandler.detach();
    Boya.reset();
  });

  testWidgets(
      'captures HTTP, State, and PopupRoute events inside UnifiedTimelineScreen',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(430, 932));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(const BoyaExampleApp());
    await tester.pumpAndSettle();

    // Trigger mock HTTP 200 request on the HTTP branch.
    await tester.tap(find.byKey(const Key('btn_http_200')));
    await tester.pumpAndSettle();

    // Switch to the State & Tools branch.
    await tester.tap(find.byKey(const Key('demo_tab_state')));
    await tester.pumpAndSettle();

    // Trigger BLoC transition with sensitive fields in toString().
    await tester.tap(find.byKey(const Key('btn_bloc_login')));
    await tester.pumpAndSettle();

    // Open and close a PopupRoute dialog with sensitive route arguments.
    await tester.tap(find.byKey(const Key('btn_open_popup')));
    await tester.pumpAndSettle();
    expect(find.text('Demo Popup Dialog'), findsOneWidget);
    await tester.tap(find.byKey(const Key('btn_close_popup')));
    await tester.pumpAndSettle();

    // Open Boya Inspector via the manual BoyaOverlay.open(context) trigger.
    await tester.tap(find.byKey(const Key('btn_open_inspector')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 150));

    expect(find.byType(UnifiedTimelineScreen), findsOneWidget);

    final events = Boya.instance.storage.getAll();
    expect(events.whereType<HttpBoyaEvent>(), isNotEmpty);
    expect(events.whereType<StateBoyaEvent>(), isNotEmpty);
    expect(
      events.whereType<RouteBoyaEvent>().where(
            (e) =>
                e.routeType == BoyaRouteType.popup &&
                e.routeName == '/demo-dialog',
          ),
      isNotEmpty,
    );

    // Ensure sensitive tokens were redacted before entering storage.
    final authStateEvent = events.whereType<StateBoyaEvent>().lastWhere(
          (e) => e.targetName == 'AuthBloc' && e.nextState != null,
        );
    expect(authStateEvent.nextState, contains('[REDACTED]'));
    expect(authStateEvent.nextState, isNot(contains('demo-access-token')));
    expect(authStateEvent.nextState, isNot(contains('super-secret-pass')));

    final popupRoute = events.whereType<RouteBoyaEvent>().firstWhere(
          (e) =>
              e.routeType == BoyaRouteType.popup &&
              e.routeName == '/demo-dialog',
        );
    expect(popupRoute.arguments, contains('[REDACTED]'));
    expect(popupRoute.arguments, isNot(contains('dialog-secret-token')));
  });

  test(
      'DemoApi offline scenarios record redacted, retried, and bypassed events',
      () async {
    final api = DemoApi(slowDelay: const Duration(milliseconds: 10));
    addTearDown(api.close);

    expect(await api.fetchOk(), contains('HTTP 200'));
    expect(await api.fetchWith401Retry(), contains('HTTP 200'));
    expect(await api.fetchServerError(), contains('HTTP 500'));
    expect(await api.fetchSlow(), contains('HTTP 200'));
    expect(await api.fetchStreamBypass(), contains('bypassed'));
    expect(await api.fetchImageBypass(), contains('bypassed'));
    expect(await api.uploadFormData(), contains('metadata'));
    expect(await api.fetchSensitiveRequest(), contains('redacted'));

    final httpEvents =
        Boya.instance.storage.getAll().whereType<HttpBoyaEvent>().toList();

    // 401 -> retry -> 200 creates two distinct events with unique IDs.
    final orderEvents =
        httpEvents.where((e) => e.url.path == '/v1/orders').toList();
    expect(orderEvents, hasLength(2));
    expect(orderEvents.map((e) => e.id).toSet(), hasLength(2));
    expect(orderEvents[0].statusCode, 401);
    expect(orderEvents[1].statusCode, 200);

    // Server error captured as 500.
    expect(
      httpEvents
          .singleWhere((e) => e.url.path == '/v1/reports/crash')
          .statusCode,
      500,
    );

    // Stream & image payloads are bypassed as skippedBinary.
    expect(
      httpEvents
          .singleWhere((e) => e.url.path == '/v1/events/stream')
          .responseBody
          ?.status,
      BoyaBodyStatus.skippedBinary,
    );
    expect(
      httpEvents
          .singleWhere((e) => e.url.path == '/v1/media/avatar.png')
          .responseBody
          ?.status,
      BoyaBodyStatus.skippedBinary,
    );

    // FormData captures metadata with sensitive fields redacted.
    final uploadBody = httpEvents
        .singleWhere((e) => e.url.path == '/v1/upload')
        .requestBody
        ?.data
        .toString();
    expect(uploadBody, contains('avatar.png'));
    expect(uploadBody, contains('[REDACTED]'));
    expect(uploadBody, isNot(contains('form-secret-password')));
    expect(uploadBody, isNot(contains('form-secret-api-key')));

    // Sensitive request redacts userinfo, query params, headers, and bodies.
    final secretEvent =
        httpEvents.singleWhere((e) => e.url.path == '/v1/secrets');
    expect(secretEvent.url.toString(), isNot(contains('hunter2')));
    expect(secretEvent.url.toString(), isNot(contains('query-secret-token')));
    expect(secretEvent.url.toString(), isNot(contains('query-secret-key')));
    expect(secretEvent.queryParameters['page'], <String>['2']);
    expect(
      secretEvent.requestHeaders.toString(),
      isNot(contains('header-secret')),
    );
    expect(
      secretEvent.requestHeaders.toString(),
      isNot(contains('secret-cookie-value')),
    );
    expect(
      secretEvent.responseHeaders.toString(),
      isNot(contains('resp-secret-cookie')),
    );
    expect(
      secretEvent.requestBody?.data.toString(),
      isNot(contains('body-secret-password')),
    );
    expect(
      secretEvent.requestBody?.data.toString(),
      isNot(contains('nested-client-secret')),
    );
    expect(
      secretEvent.responseBody?.data.toString(),
      isNot(contains('resp-secret-refresh-token')),
    );
    expect(
      secretEvent.responseBody?.data.toString(),
      isNot(contains('4111-1111-1111-1111')),
    );
  });
}
