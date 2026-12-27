import 'package:boya_core/boya_core.dart';
import 'package:test/test.dart';

void main() {
  group('BoyaConstants', () {
    test('exposes exact MVP defaults', () {
      expect(BoyaConstants.maxCapacity, 500);
      expect(BoyaConstants.maxTotalBytes, 16 * 1024 * 1024);
      expect(BoyaConstants.maxBodyBytes, 1024 * 1024);
      expect(BoyaConstants.isolateThresholdBytes, 50 * 1024);
      expect(BoyaConstants.maxJsonParseCeilingBytes, 5 * 1024 * 1024);
      expect(BoyaConstants.maxNonHttpTextBytes, 32 * 1024);
      expect(BoyaConstants.maxRedactionDepth, 20);
      expect(BoyaConstants.redactedValue, '[REDACTED]');
      expect(BoyaConstants.circularRedactedValue, '[CIRCULAR_REDACTED]');
      expect(BoyaConstants.maxDepthRedactedValue, '[MAX_DEPTH_REDACTED]');
      expect(
        BoyaConstants.defaultSlowRequestThreshold,
        const Duration(seconds: 2),
      );
    });
  });

  group('BoyaPayload', () {
    test('factories omit none status and populate fields accurately', () {
      expect(BoyaBodyStatus.values, [
        BoyaBodyStatus.pending,
        BoyaBodyStatus.captured,
        BoyaBodyStatus.skippedBinary,
        BoyaBodyStatus.failed,
      ]);

      const pending = BoyaPayload.pending(
        contentType: 'application/json',
        originalByteLength: 64000,
      );
      expect(pending.status, BoyaBodyStatus.pending);
      expect(pending.data, isNull);
      expect(pending.contentType, 'application/json');
      expect(pending.capturedByteLength, 0);
      expect(pending.originalByteLength, 64000);
      expect(pending.isTruncated, isFalse);
      expect(pending.errorReason, isNull);

      const captured = BoyaPayload.captured(
        data: {'ok': true},
        capturedByteLength: 11,
        originalByteLength: 20,
        isTruncated: true,
        contentType: 'application/json',
      );
      expect(captured.status, BoyaBodyStatus.captured);
      expect(captured.data, const {'ok': true});
      expect(captured.capturedByteLength, 11);
      expect(captured.originalByteLength, 20);
      expect(captured.isTruncated, isTrue);
      expect(captured.contentType, 'application/json');
      expect(captured.errorReason, isNull);

      const skipped = BoyaPayload.skippedBinary(
        contentType: 'image/png',
        originalByteLength: 4096,
      );
      expect(skipped.status, BoyaBodyStatus.skippedBinary);
      expect(skipped.data, isNull);
      expect(skipped.contentType, 'image/png');
      expect(skipped.capturedByteLength, 0);
      expect(skipped.originalByteLength, 4096);
      expect(skipped.isTruncated, isFalse);
      expect(skipped.errorReason, isNull);

      const failed = BoyaPayload.failed(
        errorReason: 'unsendable',
        contentType: 'application/json',
        originalByteLength: 70000,
      );
      expect(failed.status, BoyaBodyStatus.failed);
      expect(failed.data, isNull);
      expect(failed.contentType, 'application/json');
      expect(failed.capturedByteLength, 0);
      expect(failed.originalByteLength, 70000);
      expect(failed.isTruncated, isFalse);
      expect(failed.errorReason, 'unsendable');
    });
  });

  group('BoyaEvent', () {
    test(
      'HttpBoyaEvent.queryParameters derives from url.queryParametersAll and copyWith can clear or patch body',
      () {
        final uri = Uri.parse(
          'https://example.com/items?tag=a&tag=b&token=%5BREDACTED%5D',
        );
        final event = HttpBoyaEvent(
          id: '1',
          sequenceNumber: 1,
          timestampUtc: DateTime.utc(2026),
          level: BoyaEventLevel.info,
          method: 'GET',
          url: uri,
          statusCode: 200,
          durationMs: 120,
          requestHeaders: const {},
          responseHeaders: const {},
          requestBody: const BoyaPayload.pending(),
          isCompleted: false,
          errorMessage: 'temporary',
        );

        expect(event.queryParameters, {
          'tag': ['a', 'b'],
          'token': ['[REDACTED]'],
        });

        final patched = event.copyWith(
          responseBody: const BoyaPayload.captured(
            data: '{}',
            capturedByteLength: 2,
            originalByteLength: 2,
          ),
          isCompleted: true,
        );
        expect(patched.requestBody?.status, BoyaBodyStatus.pending);
        expect(patched.responseBody?.status, BoyaBodyStatus.captured);
        expect(patched.statusCode, 200);
        expect(patched.durationMs, 120);
        expect(patched.errorMessage, 'temporary');
        expect(patched.isCompleted, isTrue);

        final cleared = patched.copyWith(
          requestBody: null,
          responseBody: null,
          statusCode: null,
          durationMs: null,
          errorMessage: null,
        );
        expect(cleared.requestBody, isNull);
        expect(cleared.responseBody, isNull);
        expect(cleared.statusCode, isNull);
        expect(cleared.durationMs, isNull);
        expect(cleared.errorMessage, isNull);
      },
    );

    test('exhaustive switch matches all 5 BoyaEvent subclasses', () {
      final ts = DateTime.utc(2026, 12, 27);
      final events = <BoyaEvent>[
        HttpBoyaEvent(
          id: 'http-1',
          sequenceNumber: 1,
          timestampUtc: ts,
          level: BoyaEventLevel.info,
          method: 'POST',
          url: Uri.parse('https://example.com'),
          requestHeaders: const {},
          responseHeaders: const {},
          isCompleted: false,
        ),
        ErrorBoyaEvent(
          id: 'err-1',
          sequenceNumber: 2,
          timestampUtc: ts,
          level: BoyaEventLevel.error,
          error: 'boom',
          stackTrace: 'trace',
          source: BoyaErrorSource.flutterError,
        ),
        RouteBoyaEvent(
          id: 'route-1',
          sequenceNumber: 3,
          timestampUtc: ts,
          level: BoyaEventLevel.debug,
          action: BoyaRouteAction.push,
          routeType: BoyaRouteType.page,
          navigatorScope: 'root',
          routeName: '/home',
          previousRouteName: '/',
          arguments: '{tab: 1}',
        ),
        StateBoyaEvent(
          id: 'state-1',
          sequenceNumber: 4,
          timestampUtc: ts,
          level: BoyaEventLevel.debug,
          observerType: BoyaStateObserverType.bloc,
          targetName: 'AuthBloc',
          eventName: 'LoginRequested',
          previousState: 'Idle',
          nextState: 'Loading',
        ),
        LogBoyaEvent(
          id: 'log-1',
          sequenceNumber: 5,
          timestampUtc: ts,
          level: BoyaEventLevel.warning,
          message: 'retry triggered',
          tag: 'net',
          metadata: const {'attempt': 2},
        ),
      ];

      final labels = events.map((event) {
        return switch (event) {
          HttpBoyaEvent() => 'http',
          ErrorBoyaEvent() => 'error',
          RouteBoyaEvent() => 'route',
          StateBoyaEvent() => 'state',
          LogBoyaEvent() => 'log',
        };
      }).toList();

      expect(labels, ['http', 'error', 'route', 'state', 'log']);
      expect(
        BoyaEventLevel.values,
        [
          BoyaEventLevel.debug,
          BoyaEventLevel.info,
          BoyaEventLevel.warning,
          BoyaEventLevel.error,
          BoyaEventLevel.critical,
        ],
      );
      expect(
        BoyaErrorSource.values,
        [
          BoyaErrorSource.flutterError,
          BoyaErrorSource.platformDispatcher,
          BoyaErrorSource.manual,
          BoyaErrorSource.zone,
        ],
      );
      expect(
        BoyaRouteAction.values,
        [
          BoyaRouteAction.push,
          BoyaRouteAction.pop,
          BoyaRouteAction.replace,
          BoyaRouteAction.remove,
        ],
      );
      expect(
        BoyaRouteType.values,
        [
          BoyaRouteType.page,
          BoyaRouteType.popup,
          BoyaRouteType.other,
        ],
      );
      expect(
        BoyaStateObserverType.values,
        [
          BoyaStateObserverType.bloc,
          BoyaStateObserverType.cubit,
          BoyaStateObserverType.riverpod,
        ],
      );
    });
  });

  group('BoyaConfig and BoyaRedactionConfig', () {
    test('expose expected default values', () {
      final rule = BoyaRegexRule(RegExp('secret=[a-z]+'));
      expect(rule.replacement, BoyaConstants.redactedValue);

      const redaction = BoyaRedactionConfig();
      expect(redaction.includeDefaults, isTrue);
      expect(redaction.additionalKeys, isEmpty);
      expect(redaction.regexRules, isEmpty);
      expect(redaction.valueTransform, isNull);
      expect(redaction.maxDepth, BoyaConstants.maxRedactionDepth);

      const config = BoyaConfig();
      expect(config.enabled, isTrue);
      expect(config.maxCapacity, BoyaConstants.maxCapacity);
      expect(config.maxTotalBytes, BoyaConstants.maxTotalBytes);
      expect(config.maxBodyBytes, BoyaConstants.maxBodyBytes);
      expect(config.isolateThresholdBytes, BoyaConstants.isolateThresholdBytes);
      expect(
        config.maxJsonParseCeilingBytes,
        BoyaConstants.maxJsonParseCeilingBytes,
      );
      expect(config.maxNonHttpTextBytes, BoyaConstants.maxNonHttpTextBytes);
      expect(
        config.slowRequestThreshold,
        BoyaConstants.defaultSlowRequestThreshold,
      );
      expect(config.redaction.includeDefaults, isTrue);
      expect(config.redaction.maxDepth, BoyaConstants.maxRedactionDepth);
    });
  });
}
