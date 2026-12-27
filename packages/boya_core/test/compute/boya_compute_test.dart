import 'dart:convert';

import 'package:boya_core/boya_core.dart';
import 'package:boya_core/src/compute/boya_compute_web.dart' as web_compute;
import 'package:test/test.dart';

HttpBoyaEvent _makeHttpEvent({
  String id = 'http-1',
  String method = 'POST',
  String url =
      'https://api.example.com/v1/login?access_token=%5BREDACTED%5D&q=it%27s',
  int? statusCode = 200,
  Map<String, dynamic> requestHeaders = const {
    'content-type': 'application/json',
    'authorization': '[REDACTED]',
  },
  Map<String, dynamic> responseHeaders = const {
    'x-trace': 'abc-123',
  },
  BoyaPayload? requestBody,
  BoyaPayload? responseBody,
  String? errorMessage,
}) {
  return HttpBoyaEvent(
    id: id,
    sequenceNumber: 1,
    timestampUtc: DateTime.utc(2026, 12, 27, 15, 0, 0),
    level: errorMessage == null ? BoyaEventLevel.info : BoyaEventLevel.error,
    method: method,
    url: Uri.parse(url),
    statusCode: statusCode,
    durationMs: 145,
    requestHeaders: requestHeaders,
    responseHeaders: responseHeaders,
    requestBody: requestBody,
    responseBody: responseBody,
    isCompleted: true,
    errorMessage: errorMessage,
  );
}

void main() {
  group('BoyaCompute.run and processBody', () {
    test('run executes callback on isolate and matches web fallback', () async {
      final isolateValue = await BoyaCompute.run((int n) => n * 2, 21);
      final webValue = await web_compute.runCompute((int n) => n * 2, 21);
      expect(isolateValue, 42);
      expect(webValue, 42);
    });

    test('processBody redacts > 50 KiB JSON and matches web fallback',
        () async {
      final padding = 'x' * (BoyaConstants.isolateThresholdBytes + 4096);
      final largeJson = jsonEncode({
        'auth': {'access_token': 'secret-large-token'},
        'padding': padding,
      });
      expect(
        utf8ByteLength(largeJson),
        greaterThan(BoyaConstants.isolateThresholdBytes),
      );

      final vmPayload = await BoyaCompute.processBody(
        rawBody: largeJson,
        contentType: 'application/json',
      );
      final webPayload = await web_compute.processBodyCompute(
        rawBody: largeJson,
        contentType: 'application/json',
        redactionConfig: const BoyaRedactionConfig(),
        maxBodyBytes: BoyaConstants.maxBodyBytes,
        jsonCeilingBytes: BoyaConstants.maxJsonParseCeilingBytes,
      );

      expect(vmPayload.status, BoyaBodyStatus.captured);
      expect(webPayload.status, BoyaBodyStatus.captured);
      expect(vmPayload.capturedByteLength, webPayload.capturedByteLength);
      expect(vmPayload.isTruncated, webPayload.isTruncated);
      expect(vmPayload.data, webPayload.data);
      final decoded = vmPayload.data as Map<String, dynamic>;
      expect((decoded['auth'] as Map<String, dynamic>)['access_token'],
          '[REDACTED]');
    });

    test('processBody respects custom maxBodyBytes', () async {
      final raw = jsonEncode({'token': 'abc', 'data': 'y' * 500});
      final payload = await BoyaCompute.processBody(
        rawBody: raw,
        contentType: 'application/json',
        maxBodyBytes: 120,
      );

      expect(payload.status, BoyaBodyStatus.captured);
      expect(payload.isTruncated, isTrue);
      expect(payload.capturedByteLength, lessThanOrEqualTo(120));
      expect(payload.data as String, contains('"token":"[REDACTED]"'));
    });
  });

  group('BoyaCompute.buildPrettyJson', () {
    test('pretty-prints JSON string/map and falls back to raw text', () async {
      const compact = '{"b":1,"a":[2,3]}';
      final vmPretty = await BoyaCompute.buildPrettyJson(compact);
      final webPretty = await web_compute.buildPrettyJsonCompute(compact);
      expect(vmPretty, webPretty);
      expect(vmPretty, contains('\n  "b": 1'));

      final fromMap = await BoyaCompute.buildPrettyJson(const {'ok': true});
      expect(fromMap, '{\n  "ok": true\n}');

      final fromRaw = await BoyaCompute.buildPrettyJson('not valid json');
      expect(fromRaw, 'not valid json');

      final fromNull = await BoyaCompute.buildPrettyJson(null);
      expect(fromNull, 'null');
    });
  });

  group('BoyaCompute.buildCurlCommand', () {
    test('decodes %5BREDACTED%5D query param and escapes single quotes safely',
        () async {
      final event = _makeHttpEvent(
        url:
            'https://api.example.com/search?access_token=%5BREDACTED%5D&q=it%27s',
        requestHeaders: const {
          'content-type': 'application/json',
          'x-note': "bob's header",
        },
        requestBody: const BoyaPayload.captured(
          data: {'msg': "don't leak"},
          capturedByteLength: 20,
          originalByteLength: 20,
        ),
      );

      final curl = await BoyaCompute.buildCurlCommand(event);
      expect(curl, contains('access_token=[REDACTED]'));
      expect(curl, isNot(contains('%5BREDACTED%5D')));
      expect(curl, contains(r"-H 'x-note: bob'\''s header'"));
      expect(curl, contains("-d '{\"msg\":\"don'\\''t leak\"}'"));
      expect(await web_compute.buildCurlCommandCompute(event), curl);
    });

    test('handles pending, skippedBinary, failed, and truncated request bodies',
        () async {
      final pendingCurl = await BoyaCompute.buildCurlCommand(
        _makeHttpEvent(requestBody: const BoyaPayload.pending()),
      );
      expect(
        pendingCurl,
        startsWith('# NOTE: Request body is still being redacted (pending).'),
      );
      expect(pendingCurl, isNot(contains(' -d ')));

      final skippedCurl = await BoyaCompute.buildCurlCommand(
        _makeHttpEvent(
          requestBody: const BoyaPayload.skippedBinary(
            contentType: 'image/png',
            originalByteLength: 4096,
          ),
        ),
      );
      expect(skippedCurl, startsWith('# NOTE:'));
      expect(skippedCurl, contains('image/png'));
      expect(skippedCurl, contains('4096'));
      expect(skippedCurl, isNot(contains(' -d ')));

      final failedCurl = await BoyaCompute.buildCurlCommand(
        _makeHttpEvent(
          requestBody:
              const BoyaPayload.failed(errorReason: 'unsendable object'),
        ),
      );
      expect(failedCurl, startsWith('# NOTE:'));
      expect(failedCurl, contains('unsendable object'));
      expect(failedCurl, isNot(contains(' -d ')));

      final truncatedCurl = await BoyaCompute.buildCurlCommand(
        _makeHttpEvent(
          requestBody: const BoyaPayload.captured(
            data: '{"a":"1"}',
            capturedByteLength: 9,
            originalByteLength: 2000000,
            isTruncated: true,
          ),
        ),
      );
      expect(truncatedCurl, startsWith('# WARNING: Request body truncated'));
      expect(truncatedCurl, contains(" -d '{\"a\":\"1\"}'"));
    });
  });

  group('BoyaCompute.searchEvents and buildTextSummary', () {
    test(
        'searchEvents matches all 5 event types case-insensitively and matches web runner',
        () async {
      final ts = DateTime.utc(2026, 12, 27);
      final events = <BoyaEvent>[
        _makeHttpEvent(
          id: 'http-1',
          method: 'DELETE',
          url: 'https://shop.example.com/orders/42',
          statusCode: 503,
          requestHeaders: const {'x-custom-hdr': 'needle-header'},
          errorMessage: 'gateway timeout',
        ),
        ErrorBoyaEvent(
          id: 'err-1',
          sequenceNumber: 2,
          timestampUtc: ts,
          level: BoyaEventLevel.error,
          error: 'FormatException: bad input',
          stackTrace: 'package:app/main.dart:12',
          source: BoyaErrorSource.flutterError,
        ),
        RouteBoyaEvent(
          id: 'route-1',
          sequenceNumber: 3,
          timestampUtc: ts,
          level: BoyaEventLevel.debug,
          action: BoyaRouteAction.push,
          routeType: BoyaRouteType.page,
          navigatorScope: 'shell-home',
          routeName: '/checkout',
          previousRouteName: '/cart',
        ),
        StateBoyaEvent(
          id: 'state-1',
          sequenceNumber: 4,
          timestampUtc: ts,
          level: BoyaEventLevel.debug,
          observerType: BoyaStateObserverType.bloc,
          targetName: 'CheckoutBloc',
          eventName: 'SubmitOrder',
          previousState: 'Ready',
          nextState: 'Submitting',
        ),
        LogBoyaEvent(
          id: 'log-1',
          sequenceNumber: 5,
          timestampUtc: ts,
          level: BoyaEventLevel.warning,
          message: 'Cache MISS for catalog',
          tag: 'cache',
        ),
      ];

      expect((await BoyaCompute.searchEvents(events, '')).length, 5);
      expect(
        (await BoyaCompute.searchEvents(events, 'SHOP.EXAMPLE.COM'))
            .map((e) => e.id),
        ['http-1'],
      );
      expect(
        (await BoyaCompute.searchEvents(events, 'NEEDLE-HEADER'))
            .map((e) => e.id),
        ['http-1'],
      );
      expect(
        (await BoyaCompute.searchEvents(events, 'delete')).map((e) => e.id),
        ['http-1'],
      );
      expect(
        (await BoyaCompute.searchEvents(events, '503')).map((e) => e.id),
        ['http-1'],
      );
      expect(
        (await BoyaCompute.searchEvents(events, 'gateway timeout'))
            .map((e) => e.id),
        ['http-1'],
      );
      expect(
        (await BoyaCompute.searchEvents(events, 'formatexception'))
            .map((e) => e.id),
        ['err-1'],
      );
      expect(
        (await BoyaCompute.searchEvents(events, 'checkoutbloc'))
            .map((e) => e.id),
        ['state-1'],
      );
      expect(
        (await BoyaCompute.searchEvents(events, '/checkout')).map((e) => e.id),
        ['route-1'],
      );
      expect(
        (await BoyaCompute.searchEvents(events, 'cache miss')).map((e) => e.id),
        ['log-1'],
      );

      final webMatch =
          await web_compute.searchEventsCompute(events, 'checkout');
      final vmMatch = await BoyaCompute.searchEvents(events, 'checkout');
      expect(webMatch.map((e) => e.id), vmMatch.map((e) => e.id));

      // Exercise chunked cooperative yield path (> 64 items)
      final many = List<BoyaEvent>.generate(
        130,
        (i) => LogBoyaEvent(
          id: 'log-$i',
          sequenceNumber: i + 1,
          timestampUtc: ts,
          level: BoyaEventLevel.info,
          message: i == 129 ? 'special-tail-marker' : 'filler-$i',
        ),
      );
      final manyWeb =
          await web_compute.searchEventsCompute(many, 'special-tail-marker');
      expect(manyWeb.map((e) => e.id), ['log-129']);
    });

    test('buildTextSummary outputs concise redacted summary', () async {
      final ts = DateTime.utc(2026, 12, 27, 10, 20, 30);
      final events = <BoyaEvent>[
        _makeHttpEvent(
          id: 'http-1',
          method: 'GET',
          url: 'https://api.example.com/me?token=%5BREDACTED%5D',
          statusCode: 200,
        ),
        ErrorBoyaEvent(
          id: 'err-1',
          sequenceNumber: 2,
          timestampUtc: ts,
          level: BoyaEventLevel.error,
          error: 'Boom',
          source: BoyaErrorSource.manual,
        ),
        RouteBoyaEvent(
          id: 'route-1',
          sequenceNumber: 3,
          timestampUtc: ts,
          level: BoyaEventLevel.debug,
          action: BoyaRouteAction.push,
          routeType: BoyaRouteType.page,
          routeName: '/settings',
        ),
        StateBoyaEvent(
          id: 'state-1',
          sequenceNumber: 4,
          timestampUtc: ts,
          level: BoyaEventLevel.debug,
          observerType: BoyaStateObserverType.cubit,
          targetName: 'ThemeCubit',
          nextState: 'dark',
        ),
        LogBoyaEvent(
          id: 'log-1',
          sequenceNumber: 5,
          timestampUtc: ts,
          level: BoyaEventLevel.info,
          message: 'App ready',
          tag: 'boot',
        ),
      ];

      final summary = await BoyaCompute.buildTextSummary(events);
      expect(await web_compute.buildTextSummaryCompute(events), summary);
      expect(summary, contains('# Boya Event Summary (5 events)'));
      expect(summary,
          contains('GET 200 https://api.example.com/me?token=[REDACTED]'));
      expect(summary, contains('Error (manual): Boom'));
      expect(summary, contains('Route push (page): /settings'));
      expect(summary, contains('State cubit ThemeCubit -> dark'));
      expect(summary, contains('Log [boot]: App ready'));
    });
  });
}
