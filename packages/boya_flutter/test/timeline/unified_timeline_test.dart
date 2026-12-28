import 'package:boya_core/boya_core.dart';
import 'package:boya_flutter/boya_flutter.dart';
import 'package:boya_flutter/src/timeline/event_list_tile.dart';
import 'package:boya_flutter/src/timeline/unified_timeline_controller.dart';
// ignore: deprecated_member_use, keeps compatibility with flutter: '>=3.27.0'.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

HttpBoyaEvent _httpEvent({
  required String id,
  required int seq,
  String method = 'GET',
  String url = 'https://api.example.com/users',
  int? statusCode = 200,
  int? durationMs = 45,
  bool isCompleted = true,
}) {
  return HttpBoyaEvent(
    id: id,
    sequenceNumber: seq,
    timestampUtc: DateTime.utc(2026, 12, 27, 10, 0, seq % 60),
    level: (statusCode ?? 0) >= 500
        ? BoyaEventLevel.error
        : (statusCode ?? 0) >= 400
            ? BoyaEventLevel.warning
            : BoyaEventLevel.info,
    method: method,
    url: Uri.parse(url),
    requestHeaders: const <String, dynamic>{},
    responseHeaders: const <String, dynamic>{},
    statusCode: statusCode,
    durationMs: durationMs,
    isCompleted: isCompleted,
    responseBody: const BoyaPayload.captured(
      data: '{"ok":true}',
      capturedByteLength: 11,
      originalByteLength: 11,
    ),
  );
}

void _seedAllCategories(BoyaController controller) {
  controller.storage.add(
    _httpEvent(
      id: 'h1',
      seq: controller.nextSequence(),
      url: 'https://api.example.com/orders',
      statusCode: 200,
      durationMs: 30,
    ),
  );
  controller.recordError(StateError('unexpected null'));
  controller.recordState(
    observerType: BoyaStateObserverType.bloc,
    targetName: 'AuthBloc',
    eventName: 'LoginSubmitted',
    previousState: 'AuthInitial',
    nextState: 'AuthLoaded',
  );
  controller.recordRoute(
    action: BoyaRouteAction.push,
    routeType: BoyaRouteType.page,
    routeName: '/checkout',
    previousRouteName: '/cart',
  );
  controller.info('Cache warmed', tag: 'cache');
}

Widget _wrapTimeline({
  required BoyaController controller,
  VoidCallback? onClose,
  Widget Function(BuildContext, BoyaEvent)? detailBuilder,
}) {
  return MaterialApp(
    theme: BoyaTheme.dark(),
    home: UnifiedTimelineScreen(
      controller: controller,
      onClose: onClose ?? () {},
      detailBuilder: detailBuilder,
    ),
  );
}

void main() {
  group('UnifiedTimelineController', () {
    late BoyaController controller;

    setUp(() {
      controller = BoyaController.create(
        config: const BoyaConfig(enabled: true),
      );
    });

    tearDown(() {
      controller.dispose();
    });

    test(
        'throttles a burst of 50 events within 20ms to at most 2 notifications',
        () async {
      final timeline = UnifiedTimelineController(controller: controller);
      addTearDown(timeline.dispose);
      var notifications = 0;
      timeline.addListener(() => notifications++);

      for (var i = 0; i < 50; i++) {
        controller.info('burst-$i');
        if (i == 25) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      }

      // Wait past the 100ms trailing throttle window.
      await Future<void>.delayed(const Duration(milliseconds: 130));
      expect(notifications, inInclusiveRange(1, 2));
      expect(timeline.events, hasLength(50));
      expect(timeline.countsByFilter[BoyaTimelineFilter.log], 50);
    });
  });

  group('UnifiedTimelineScreen', () {
    late BoyaController controller;

    setUp(() {
      controller = BoyaController.create(
        config: const BoyaConfig(enabled: true),
      );
    });

    tearDown(() {
      controller.dispose();
    });

    testWidgets('filter chips show accurate counts and filter visible rows',
        (tester) async {
      _seedAllCategories(controller);
      await tester.pumpWidget(_wrapTimeline(controller: controller));
      await tester.pump();

      expect(find.text('5/500'), findsOneWidget);
      expect(find.text('All (5)'), findsOneWidget);
      expect(find.text('HTTP (1)'), findsOneWidget);
      expect(find.text('Error (1)'), findsOneWidget);
      expect(find.text('State (1)'), findsOneWidget);
      expect(find.text('Route (1)'), findsOneWidget);
      expect(find.text('Log (1)'), findsOneWidget);

      await tester.tap(find.text('HTTP (1)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('/orders'), findsOneWidget);
      expect(find.textContaining('AuthBloc'), findsNothing);
      expect(find.textContaining('Cache warmed'), findsNothing);

      await tester.ensureVisible(find.text('State (1)'));
      await tester.tap(find.text('State (1)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('AuthBloc'), findsOneWidget);
      expect(find.textContaining('/orders'), findsNothing);

      await tester.ensureVisible(find.text('Error (1)'));
      await tester.tap(find.text('Error (1)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('unexpected null'), findsOneWidget);

      await tester.ensureVisible(find.text('Route (1)'));
      await tester.tap(find.text('Route (1)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('/checkout'), findsOneWidget);

      await tester.ensureVisible(find.text('Log (1)'));
      await tester.tap(find.text('Log (1)'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Cache warmed'), findsOneWidget);
    });

    testWidgets('search debounces 150ms and matches across event categories',
        (tester) async {
      _seedAllCategories(controller);
      await tester.pumpWidget(_wrapTimeline(controller: controller));
      await tester.pump();

      await tester.tap(find.byKey(const Key('boya_search_toggle')));
      await tester.pump();

      await tester.enterText(
        find.byKey(const Key('boya_search_field')),
        'AuthBloc',
      );
      // Before 150ms debounce elapses, other rows are still visible.
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.textContaining('/orders'), findsOneWidget);

      // After debounce elapses, wait for BoyaCompute isolate and check rows.
      await tester.pump(const Duration(milliseconds: 200));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(EventListTile),
          matching: find.textContaining('AuthBloc'),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('/orders'), findsNothing);
    });

    testWidgets(
        'renders amber schedule icon for slow requests and spinner for pending',
        (tester) async {
      controller.storage
        ..add(
          _httpEvent(
            id: 'slow',
            seq: controller.nextSequence(),
            url: 'https://api.example.com/slow',
            durationMs: 3500,
          ),
        )
        ..add(
          _httpEvent(
            id: 'inflight',
            seq: controller.nextSequence(),
            url: 'https://api.example.com/loading',
            statusCode: null,
            durationMs: null,
            isCompleted: false,
          ),
        );

      await tester.pumpWidget(_wrapTimeline(controller: controller));
      await tester.pump();

      final scheduleIcon = tester.widget<Icon>(find.byIcon(Icons.schedule));
      expect(scheduleIcon.color, const BoyaColors.dark().httpClientError);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('clear all confirms via dialog and updates counter to 0/500',
        (tester) async {
      _seedAllCategories(controller);
      await tester.pumpWidget(_wrapTimeline(controller: controller));
      await tester.pump();

      expect(find.text('5/500'), findsOneWidget);

      await tester.tap(find.byKey(const Key('boya_clear_all')));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);

      // Cancel keeps events intact.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('5/500'), findsOneWidget);

      // Confirm clears storage.
      await tester.tap(find.byKey(const Key('boya_clear_all')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();

      expect(controller.storage.getAll(), isEmpty);
      expect(find.text('0/500'), findsOneWidget);
    });

    testWidgets('copy summary writes text summary to clipboard',
        (tester) async {
      String? copiedText;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          final args = call.arguments as Map<dynamic, dynamic>;
          copiedText = args['text'] as String?;
        }
        return null;
      });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );

      _seedAllCategories(controller);
      await tester.pumpWidget(_wrapTimeline(controller: controller));
      await tester.pump();

      await tester.tap(find.byKey(const Key('boya_copy_summary')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      expect(copiedText, isNotNull);
      expect(copiedText, contains('/orders'));
      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('pushes detail route on mobile (<720dp) width', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      _seedAllCategories(controller);
      await tester.pumpWidget(
        _wrapTimeline(
          controller: controller,
          detailBuilder: (context, event) => Scaffold(
            body: Text('DETAIL:${event.id}'),
          ),
        ),
      );
      await tester.pump();

      // Master-detail placeholder not visible on narrow mobile layout.
      expect(find.text('Select an event to inspect'), findsNothing);

      await tester.tap(find.textContaining('/orders'));
      await tester.pumpAndSettle();
      expect(find.text('DETAIL:h1'), findsOneWidget);
    });

    testWidgets('renders master-detail split view on wide (>=720dp) width',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(1024, 768));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      _seedAllCategories(controller);
      await tester.pumpWidget(
        _wrapTimeline(
          controller: controller,
          detailBuilder: (context, event) => Text('SPLIT_DETAIL:${event.id}'),
        ),
      );
      await tester.pump();

      expect(find.text('Select an event to inspect'), findsOneWidget);
      await tester.tap(find.textContaining('/orders'));
      await tester.pumpAndSettle();

      // Both timeline list and detail pane are visible simultaneously.
      expect(find.textContaining('AuthBloc'), findsOneWidget);
      expect(find.text('SPLIT_DETAIL:h1'), findsOneWidget);
    });
  });
}
