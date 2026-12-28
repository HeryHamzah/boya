import 'dart:async';

import 'package:boya_core/boya_core.dart';
import 'package:test/test.dart';

void main() {
  tearDown(Boya.reset);

  group('Boya singleton and NoOpBoyaController', () {
    test('defaults to NoOpBoyaController before init and after reset',
        () async {
      expect(Boya.instance, isA<NoOpBoyaController>());
      expect(Boya.instance.isEnabled, isFalse);

      final active = Boya.init(config: const BoyaConfig(enabled: true));
      expect(active, isA<ActiveBoyaController>());
      expect(Boya.instance, same(active));
      expect(Boya.instance.isEnabled, isTrue);

      final streamDone = Completer<void>();
      final sub = active.storage.updates.listen(
        (_) {},
        onDone: streamDone.complete,
      );
      addTearDown(sub.cancel);

      Boya.reset();
      await streamDone.future.timeout(const Duration(seconds: 2));

      expect(Boya.instance, isA<NoOpBoyaController>());
      expect(Boya.instance.isEnabled, isFalse);
      expect(active.storage.getAll(), isEmpty);
    });

    test('Boya.init disposes previous active controller', () async {
      final first = Boya.init(config: const BoyaConfig(enabled: true));
      final firstDone = Completer<void>();
      final sub = first.storage.updates.listen(
        (_) {},
        onDone: firstDone.complete,
      );
      addTearDown(sub.cancel);

      final second = Boya.init(config: const BoyaConfig(enabled: true));
      await firstDone.future.timeout(const Duration(seconds: 2));

      expect(second, isNot(same(first)));
      expect(Boya.instance, same(second));
    });

    test('BoyaController.create(enabled: false) returns NoOpBoyaController',
        () {
      final controller = BoyaController.create(
        config: const BoyaConfig(enabled: false),
      );
      expect(controller, isA<NoOpBoyaController>());
      expect(controller.isEnabled, isFalse);
    });

    test('NoOpBoyaController short-circuits all operations safely', () async {
      const controller = NoOpBoyaController();
      expect(controller.isEnabled, isFalse);
      expect(controller.generateId(), isEmpty);
      expect(controller.nextSequence(), 0);

      final ts = DateTime.utc(2026);
      final httpEvent = HttpBoyaEvent(
        id: '1',
        sequenceNumber: 1,
        timestampUtc: ts,
        level: BoyaEventLevel.info,
        method: 'GET',
        url: Uri.parse('https://example.com'),
        requestHeaders: const {},
        responseHeaders: const {},
        isCompleted: false,
      );

      controller.record(httpEvent);
      controller.recordRoute(
        action: BoyaRouteAction.push,
        routeType: BoyaRouteType.page,
        routeName: '/home',
        arguments: {'password': 'secret'},
      );
      controller.recordError(StateError('boom'),
          stackTrace: StackTrace.current);
      controller.recordState(
        observerType: BoyaStateObserverType.cubit,
        targetName: 'AuthCubit',
        previousState: 'a',
        nextState: 'b',
      );
      controller.debug('debug');
      controller.info('info');
      controller.warning('warning');
      controller.error('error');

      expect(controller.updateHttp('1', httpEvent), isFalse);
      expect(controller.updateHttpWith('1', (current) => current), isFalse);
      expect(controller.storage.getAll(), isEmpty);
      expect(controller.storage.getById('1'), isNull);
      expect(controller.storage.update('1', httpEvent), isFalse);
      expect(controller.storage.updateWith('1', (current) => current), isFalse);
      expect(await controller.storage.updates.toList(), isEmpty);
      controller.storage.add(httpEvent);
      controller.storage.clear();
      controller.storage.dispose();
      controller.dispose();
    });
  });

  group('ActiveBoyaController', () {
    test('generateId produces unique non-empty ids and monotonic sequences',
        () {
      final controller = BoyaController.create();
      addTearDown(controller.dispose);

      final ids = <String>{};
      for (var i = 0; i < 100; i++) {
        final id = controller.generateId();
        expect(id, isNotEmpty);
        expect(ids.add(id), isTrue);
      }

      expect(controller.nextSequence(), 1);
      expect(controller.nextSequence(), 2);
      expect(controller.nextSequence(), 3);
    });

    test('log helpers redact message and metadata and cap message at 32 KiB',
        () {
      final controller = BoyaController.create();
      addTearDown(controller.dispose);

      final longMsg =
          'password=topsecret ${'a' * BoyaConstants.maxNonHttpTextBytes}';
      controller.debug('token=dbg1', tag: 'dbg', metadata: {'api_key': 'k1'});
      controller
          .info(longMsg, tag: 'inf', metadata: {'user': 'alice', 'cvv': '999'});
      controller.warning('password=wrn1');
      controller.error('secret=err1');

      final events = controller.storage.getAll().cast<LogBoyaEvent>();
      expect(events.length, 4);
      expect(events.map((e) => e.level), [
        BoyaEventLevel.debug,
        BoyaEventLevel.info,
        BoyaEventLevel.warning,
        BoyaEventLevel.error,
      ]);

      expect(events[0].message, 'token=[REDACTED]');
      expect(events[0].tag, 'dbg');
      expect(events[0].metadata, {'api_key': '[REDACTED]'});

      expect(events[1].message, isNot(contains('topsecret')));
      expect(
        utf8ByteLength(events[1].message),
        lessThanOrEqualTo(BoyaConstants.maxNonHttpTextBytes),
      );
      expect(events[1].metadata, {'user': 'alice', 'cvv': '[REDACTED]'});
      expect(events[2].message, 'password=[REDACTED]');
      expect(events[3].message, 'secret=[REDACTED]');
    });

    test(
        'recordRoute redacts Map structurally and non-Map via regex with 32 KiB cap',
        () {
      final controller = BoyaController.create();
      addTearDown(controller.dispose);

      controller.recordRoute(
        action: BoyaRouteAction.push,
        routeType: BoyaRouteType.page,
        navigatorScope: 'root',
        routeName: '/profile',
        previousRouteName: '/home',
        arguments: {'user': 'bob', 'accessToken': 'tok123'},
      );
      controller.recordRoute(
        action: BoyaRouteAction.replace,
        routeType: BoyaRouteType.popup,
        routeName: '/dialog',
        arguments:
            'AuthArgs(password: p@ss, note: ${'z' * BoyaConstants.maxNonHttpTextBytes})',
      );

      final events = controller.storage.getAll().cast<RouteBoyaEvent>();
      expect(events.length, 2);

      expect(events[0].action, BoyaRouteAction.push);
      expect(events[0].routeType, BoyaRouteType.page);
      expect(events[0].navigatorScope, 'root');
      expect(events[0].routeName, '/profile');
      expect(events[0].previousRouteName, '/home');
      expect(events[0].arguments, isNot(contains('tok123')));
      expect(events[0].arguments, contains('accessToken: [REDACTED]'));
      expect(events[0].arguments, contains('user: bob'));

      expect(events[1].arguments, isNot(contains('p@ss')));
      expect(
        utf8ByteLength(events[1].arguments!),
        lessThanOrEqualTo(BoyaConstants.maxNonHttpTextBytes),
      );
    });

    test('recordError redacts and caps error and stackTrace at 32 KiB', () {
      final controller = BoyaController.create();
      addTearDown(controller.dispose);

      final stack = StackTrace.fromString(
        'Authorization: Bearer eyJsecret\n${'f' * BoyaConstants.maxNonHttpTextBytes}',
      );
      controller.recordError(
        'Login failed password=pw123 ${'e' * BoyaConstants.maxNonHttpTextBytes}',
        stackTrace: stack,
        source: BoyaErrorSource.zone,
      );

      final event = controller.storage.getAll().single as ErrorBoyaEvent;
      expect(event.level, BoyaEventLevel.error);
      expect(event.source, BoyaErrorSource.zone);
      expect(event.error, isNot(contains('pw123')));
      expect(
        utf8ByteLength(event.error),
        lessThanOrEqualTo(BoyaConstants.maxNonHttpTextBytes),
      );
      expect(event.stackTrace, isNot(contains('eyJsecret')));
      expect(
        utf8ByteLength(event.stackTrace!),
        lessThanOrEqualTo(BoyaConstants.maxNonHttpTextBytes),
      );
    });

    test('recordState redacts and caps previousState and nextState at 32 KiB',
        () {
      final controller = BoyaController.create();
      addTearDown(controller.dispose);

      controller.recordState(
        observerType: BoyaStateObserverType.bloc,
        targetName: 'AuthBloc',
        eventName: 'Login',
        previousState: 'AuthState(accessToken: oldTok, user: bob)',
        nextState:
            'AuthState(refreshToken: newTok, pad: ${'s' * BoyaConstants.maxNonHttpTextBytes})',
      );

      final event = controller.storage.getAll().single as StateBoyaEvent;
      expect(event.observerType, BoyaStateObserverType.bloc);
      expect(event.targetName, 'AuthBloc');
      expect(event.eventName, 'Login');
      expect(event.previousState, isNot(contains('oldTok')));
      expect(event.previousState, contains('user: bob'));
      expect(event.nextState, isNot(contains('newTok')));
      expect(
        utf8ByteLength(event.nextState!),
        lessThanOrEqualTo(BoyaConstants.maxNonHttpTextBytes),
      );
    });

    test('record, updateHttp, and updateHttpWith handle HttpBoyaEvent safely',
        () {
      final controller = BoyaController.create();
      addTearDown(controller.dispose);

      final httpEvent = HttpBoyaEvent(
        id: controller.generateId(),
        sequenceNumber: controller.nextSequence(),
        timestampUtc: DateTime.utc(2026),
        level: BoyaEventLevel.info,
        method: 'GET',
        url: Uri.parse('https://user:pass@api.example.com/me?token=abc'),
        requestHeaders: const {'authorization': 'Bearer raw'},
        responseHeaders: const {},
        isCompleted: false,
      );
      controller.record(httpEvent);

      final stored = controller.storage.getById(httpEvent.id)! as HttpBoyaEvent;
      expect(stored.url.toString(), isNot(contains('pass')));
      expect(stored.url.queryParametersAll['token'], ['[REDACTED]']);
      expect(stored.requestHeaders['authorization'], '[REDACTED]');

      final updated = controller.updateHttpWith(
        httpEvent.id,
        (current) => current.copyWith(statusCode: 200, isCompleted: true),
      );
      expect(updated, isTrue);
      expect(
        (controller.storage.getById(httpEvent.id)! as HttpBoyaEvent).statusCode,
        200,
      );

      final directUpdated = controller.updateHttp(
        httpEvent.id,
        stored.copyWith(
          statusCode: 204,
          responseHeaders: const {
            'set-cookie': ['sid=secret']
          },
          isCompleted: true,
        ),
      );
      expect(directUpdated, isTrue);
      final afterDirect =
          controller.storage.getById(httpEvent.id)! as HttpBoyaEvent;
      expect(afterDirect.statusCode, 204);
      expect(afterDirect.responseHeaders['set-cookie'], ['[REDACTED]']);

      controller.info('not-http');
      final logId = controller.storage.getAll().last.id;
      expect(controller.updateHttpWith(logId, (c) => c), isFalse);
      expect(controller.updateHttpWith('missing', (c) => c), isFalse);
    });

    test('record also redacts directly passed non-HTTP events', () {
      final controller = BoyaController.create();
      addTearDown(controller.dispose);
      final ts = DateTime.utc(2026);

      controller.record(
        LogBoyaEvent(
          id: 'l1',
          sequenceNumber: 1,
          timestampUtc: ts,
          level: BoyaEventLevel.info,
          message: 'password=direct',
          metadata: const {'secret': 's1'},
        ),
      );
      controller.record(
        ErrorBoyaEvent(
          id: 'e1',
          sequenceNumber: 2,
          timestampUtc: ts,
          level: BoyaEventLevel.error,
          error: 'token=err',
          stackTrace: 'api_key=st',
          source: BoyaErrorSource.manual,
        ),
      );
      controller.record(
        RouteBoyaEvent(
          id: 'r1',
          sequenceNumber: 3,
          timestampUtc: ts,
          level: BoyaEventLevel.debug,
          action: BoyaRouteAction.push,
          routeType: BoyaRouteType.page,
          arguments: 'password=rt',
        ),
      );
      controller.record(
        StateBoyaEvent(
          id: 's1',
          sequenceNumber: 4,
          timestampUtc: ts,
          level: BoyaEventLevel.debug,
          observerType: BoyaStateObserverType.bloc,
          targetName: 'B',
          previousState: 'token=p',
          nextState: 'token=n',
        ),
      );

      expect((controller.storage.getById('l1')! as LogBoyaEvent).message,
          'password=[REDACTED]');
      expect((controller.storage.getById('l1')! as LogBoyaEvent).metadata,
          {'secret': '[REDACTED]'});
      expect((controller.storage.getById('e1')! as ErrorBoyaEvent).error,
          'token=[REDACTED]');
      expect((controller.storage.getById('e1')! as ErrorBoyaEvent).stackTrace,
          'api_key=[REDACTED]');
      expect((controller.storage.getById('r1')! as RouteBoyaEvent).arguments,
          'password=[REDACTED]');
      expect(
          (controller.storage.getById('s1')! as StateBoyaEvent).previousState,
          'token=[REDACTED]');
      expect((controller.storage.getById('s1')! as StateBoyaEvent).nextState,
          'token=[REDACTED]');
    });
  });
}
