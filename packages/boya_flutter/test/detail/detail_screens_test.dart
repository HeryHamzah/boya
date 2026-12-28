import 'package:boya_core/boya_core.dart';
import 'package:boya_flutter/boya_flutter.dart';
// ignore: deprecated_member_use, keeps compatibility with flutter: '>=3.27.0'.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _wrapDetail(BoyaEvent event) {
  return MaterialApp(
    theme: BoyaTheme.dark(),
    home: EventDetailView(event: event),
  );
}

void _mockClipboard(ValueSetter<String?> onCopy) {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') {
      final args = call.arguments as Map<dynamic, dynamic>;
      onCopy(args['text'] as String?);
    }
    return null;
  });
  addTearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null),
  );
}

HttpBoyaEvent _sampleHttpEvent({
  BoyaPayload? requestBody,
  BoyaPayload? responseBody,
}) {
  return HttpBoyaEvent(
    id: 'http-1',
    sequenceNumber: 1,
    timestampUtc: DateTime.utc(2026, 12, 27, 12, 0, 0),
    level: BoyaEventLevel.info,
    method: 'POST',
    url: Uri.parse(
      'https://api.example.com/v1/login?token=%5BREDACTED%5D&page=2',
    ),
    statusCode: 200,
    durationMs: 120,
    isCompleted: true,
    requestHeaders: const <String, dynamic>{
      'authorization': '[REDACTED]',
      'content-type': 'application/json',
    },
    responseHeaders: const <String, dynamic>{
      'set-cookie': <String>['[REDACTED]'],
      'x-request-id': 'req-42',
    },
    requestBody: requestBody ??
        const BoyaPayload.captured(
          data: '{"user":"alice"}',
          capturedByteLength: 16,
          originalByteLength: 16,
          contentType: 'application/json',
        ),
    responseBody: responseBody ??
        const BoyaPayload.captured(
          data: '{"ok":true}',
          capturedByteLength: 11,
          originalByteLength: 11,
          contentType: 'application/json',
        ),
  );
}

void main() {
  group('HttpDetailScreen', () {
    testWidgets(
        'renders Overview, Request, and Response tabs with decoded redacted query params and italic muted redacted headers',
        (tester) async {
      await tester.pumpWidget(_wrapDetail(_sampleHttpEvent()));
      await tester.pumpAndSettle();

      expect(find.text('Overview'), findsOneWidget);
      expect(find.text('Request'), findsOneWidget);
      expect(find.text('Response'), findsOneWidget);
      expect(find.text('POST'), findsNWidgets(2));
      expect(find.text('200'), findsNWidgets(2));
      expect(find.text('120 ms'), findsNWidgets(2));

      // Switch to Request tab.
      await tester.tap(find.text('Request'));
      await tester.pumpAndSettle();

      expect(find.text('token'), findsOneWidget);
      expect(find.textContaining('%5BREDACTED%5D'), findsNothing);
      final redactedTextWidgets = tester.widgetList<Text>(
        find.text('[REDACTED]'),
      );
      expect(redactedTextWidgets.length, greaterThanOrEqualTo(2));
      for (final widget in redactedTextWidgets) {
        expect(widget.style?.fontStyle, FontStyle.italic);
        expect(widget.style?.color, const BoyaColors.dark().redactedMuted);
      }

      // Switch to Response tab.
      await tester.tap(find.text('Response'));
      await tester.pumpAndSettle();
      expect(find.textContaining('req-42'), findsOneWidget);
    });

    testWidgets(
        'Copy cURL omits -d and shows warning SnackBar when request body is pending',
        (tester) async {
      String? copied;
      _mockClipboard((value) => copied = value);

      final event = _sampleHttpEvent(
        requestBody: const BoyaPayload.pending(
          contentType: 'application/json',
        ),
      );
      await tester.pumpWidget(_wrapDetail(event));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('boya_http_copy_curl')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      expect(copied, isNotNull);
      expect(copied, contains('# NOTE:'));
      expect(copied, isNot(contains(' -d ')));
      expect(find.textContaining('pending'), findsWidgets);
    });

    testWidgets('Copy cURL includes # WARNING when request body is truncated',
        (tester) async {
      String? copied;
      _mockClipboard((value) => copied = value);

      final event = _sampleHttpEvent(
        requestBody: const BoyaPayload.captured(
          data: '{"partial":true',
          capturedByteLength: 1024 * 1024,
          originalByteLength: 2 * 1024 * 1024,
          isTruncated: true,
          contentType: 'application/json',
        ),
      );
      await tester.pumpWidget(_wrapDetail(event));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('boya_http_copy_curl')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      expect(copied, isNotNull);
      expect(copied, contains('# WARNING:'));
    });

    testWidgets('Copy URL and Copy Summary write to clipboard', (tester) async {
      String? copied;
      _mockClipboard((value) => copied = value);

      final event = _sampleHttpEvent();
      await tester.pumpWidget(_wrapDetail(event));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('boya_http_copy_url')));
      await tester.pumpAndSettle();
      expect(copied, event.url.toString());

      copied = null;
      await tester.tap(find.byKey(const Key('boya_http_copy_summary')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(copied, contains('POST'));
      expect(copied, contains('/v1/login'));
    });
  });

  group('Non-HTTP detail views via EventDetailView', () {
    testWidgets(
        'ErrorDetailView shows source tag, SelectionArea stack trace, and Copy Stack Trace',
        (tester) async {
      String? copied;
      _mockClipboard((value) => copied = value);

      final event = ErrorBoyaEvent(
        id: 'err-1',
        sequenceNumber: 2,
        timestampUtc: DateTime.utc(2026, 12, 27, 12, 0, 1),
        level: BoyaEventLevel.error,
        error: 'StateError: boom',
        stackTrace: '#0 main (file.dart:10)',
        source: BoyaErrorSource.flutterError,
      );

      await tester.pumpWidget(_wrapDetail(event));
      await tester.pumpAndSettle();

      expect(find.textContaining('flutterError'), findsOneWidget);
      expect(find.textContaining('StateError: boom'), findsOneWidget);
      expect(find.byType(SelectionArea), findsWidgets);
      expect(find.textContaining('#0 main (file.dart:10)'), findsOneWidget);

      await tester.tap(find.byKey(const Key('boya_error_copy_stack')));
      await tester.pumpAndSettle();
      expect(copied, '#0 main (file.dart:10)');
    });

    testWidgets(
        'ErrorDetailView scrolls verbose multi-line error without overflow',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final verboseError = List<String>.generate(
        200,
        (i) => 'Verbose error line $i: something went wrong',
      ).join('\n');
      final event = ErrorBoyaEvent(
        id: 'err-large',
        sequenceNumber: 6,
        timestampUtc: DateTime.utc(2026, 12, 27, 12, 0, 5),
        level: BoyaEventLevel.error,
        error: verboseError,
        stackTrace: '#0 main (file.dart:42)',
        source: BoyaErrorSource.flutterError,
      );

      await tester.pumpWidget(_wrapDetail(event));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Stack Trace'), findsOneWidget);
      expect(find.textContaining('#0 main (file.dart:42)'), findsOneWidget);
    });

    testWidgets(
        'StateDetailView renders targetName, eventName, and side-by-side states at >=720dp',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(900, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final event = StateBoyaEvent(
        id: 'st-1',
        sequenceNumber: 3,
        timestampUtc: DateTime.utc(2026, 12, 27, 12, 0, 2),
        level: BoyaEventLevel.info,
        observerType: BoyaStateObserverType.bloc,
        targetName: 'AuthBloc',
        eventName: 'LoginRequested',
        previousState: 'AuthInitial()',
        nextState: 'AuthLoaded(token: [REDACTED])',
      );

      await tester.pumpWidget(_wrapDetail(event));
      await tester.pumpAndSettle();

      expect(find.textContaining('AuthBloc'), findsOneWidget);
      expect(find.textContaining('LoginRequested'), findsOneWidget);
      expect(find.textContaining('AuthInitial()'), findsOneWidget);
      expect(
          find.textContaining('AuthLoaded(token: [REDACTED])'), findsOneWidget);
      expect(find.byKey(const Key('boya_state_side_by_side')), findsOneWidget);
    });

    testWidgets(
        'RouteDetailView renders action, routeType, navigatorScope, transition, and arguments',
        (tester) async {
      final event = RouteBoyaEvent(
        id: 'rt-1',
        sequenceNumber: 4,
        timestampUtc: DateTime.utc(2026, 12, 27, 12, 0, 3),
        level: BoyaEventLevel.info,
        action: BoyaRouteAction.push,
        routeType: BoyaRouteType.popup,
        navigatorScope: 'branch-orders',
        previousRouteName: '/orders',
        routeName: '/confirm-dialog',
        arguments: '{token: [REDACTED], id: 99}',
      );

      await tester.pumpWidget(_wrapDetail(event));
      await tester.pumpAndSettle();

      expect(find.text('PUSH'), findsOneWidget);
      expect(find.text('POPUP'), findsOneWidget);
      expect(find.textContaining('branch-orders'), findsOneWidget);
      expect(find.textContaining('/orders → /confirm-dialog'), findsOneWidget);
      expect(
          find.textContaining('{token: [REDACTED], id: 99}'), findsOneWidget);
    });

    testWidgets('LogDetailView renders tag, message, and redacted metadata',
        (tester) async {
      final event = LogBoyaEvent(
        id: 'lg-1',
        sequenceNumber: 5,
        timestampUtc: DateTime.utc(2026, 12, 27, 12, 0, 4),
        level: BoyaEventLevel.warning,
        tag: 'auth',
        message: 'Token refresh slow',
        metadata: const <String, dynamic>{
          'accessToken': '[REDACTED]',
          'attempt': 2,
        },
      );

      await tester.pumpWidget(_wrapDetail(event));
      await tester.pumpAndSettle();

      expect(find.text('WARNING'), findsOneWidget);
      expect(find.textContaining('auth'), findsOneWidget);
      expect(find.textContaining('Token refresh slow'), findsOneWidget);
      expect(find.textContaining('accessToken'), findsOneWidget);
      expect(find.textContaining('[REDACTED]'), findsOneWidget);
      expect(find.textContaining('2'), findsWidgets);
    });
  });
}
