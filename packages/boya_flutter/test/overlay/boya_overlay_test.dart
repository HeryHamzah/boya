import 'package:boya_core/boya_core.dart';
import 'package:boya_flutter/boya_flutter.dart';
import 'package:boya_flutter/src/overlay/boya_floating_bubble.dart';
// ignore: deprecated_member_use, keeps compatibility with flutter: '>=3.27.0'.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _StatefulHostCounter extends StatefulWidget {
  const _StatefulHostCounter({super.key});

  @override
  State<_StatefulHostCounter> createState() => _StatefulHostCounterState();
}

class _StatefulHostCounterState extends State<_StatefulHostCounter> {
  int count = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: <Widget>[
          Text('count:$count'),
          ElevatedButton(
            key: const Key('host_increment'),
            onPressed: () => setState(() => count++),
            child: const Text('Increment'),
          ),
          ElevatedButton(
            key: const Key('open_boya'),
            onPressed: () => BoyaOverlay.open(context),
            child: const Text('Open Boya'),
          ),
        ],
      ),
    );
  }
}

void main() {
  group('BoyaOverlayController', () {
    test('tracks open state and unread errors cleanly', () {
      final controller = BoyaOverlayController();
      addTearDown(controller.dispose);
      var notifications = 0;
      controller.addListener(() => notifications++);

      expect(controller.isOpen, isFalse);
      expect(controller.hasUnreadErrors, isFalse);

      controller.notifyError();
      expect(controller.hasUnreadErrors, isTrue);
      expect(notifications, 1);

      // Duplicate notifyError does not spam listeners.
      controller.notifyError();
      expect(notifications, 1);

      // Opening clears unread error badge.
      controller.open();
      expect(controller.isOpen, isTrue);
      expect(controller.hasUnreadErrors, isFalse);
      expect(notifications, 2);

      // Errors arriving while open do not raise unread badge.
      controller.notifyError();
      expect(controller.hasUnreadErrors, isFalse);

      controller.toggle();
      expect(controller.isOpen, isFalse);
      controller.toggle();
      expect(controller.isOpen, isTrue);

      controller.close();
      expect(controller.isOpen, isFalse);
    });
  });

  group('BoyaOverlay', () {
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

    testWidgets('returns child directly without Stack or bubble when disabled',
        (tester) async {
      final disabled = BoyaController.create(
        config: const BoyaConfig(enabled: false),
      );
      const child = Text('host-only', key: Key('host_only'));

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, built) => BoyaOverlay(
            controller: disabled,
            child: built!,
          ),
          home: const Scaffold(body: child),
        ),
      );

      expect(find.byKey(const Key('host_only')), findsOneWidget);
      expect(find.byType(BoyaFloatingBubble), findsNothing);
      expect(
        find.ancestor(
          of: find.byKey(const Key('host_only')),
          matching: find.byType(Stack),
        ),
        findsNothing,
      );
    });

    testWidgets('throws AssertionError on nested BoyaOverlay in debug mode',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: BoyaOverlay(
            controller: controller,
            child: BoyaOverlay(
              controller: controller,
              child: const SizedBox.shrink(),
            ),
          ),
        ),
      );

      expect(tester.takeException(), isA<AssertionError>());
    });

    testWidgets(
        'preserves host State identity and blocks pointer/semantics when open',
        (tester) async {
      final hostKey = GlobalKey<_StatefulHostCounterState>();

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => BoyaOverlay(
            controller: controller,
            inspectorBuilder: (context) => Scaffold(
              body: ElevatedButton(
                key: const Key('close_boya'),
                onPressed: () => BoyaOverlay.close(context),
                child: const Text('Close'),
              ),
            ),
            child: child!,
          ),
          home: _StatefulHostCounter(key: hostKey),
        ),
      );

      final initialState = hostKey.currentState!;
      // Tapping host button works while overlay is closed (bubble doesn't block).
      await tester.tap(find.byKey(const Key('host_increment')));
      await tester.pump();
      expect(find.text('count:1'), findsOneWidget);

      await tester.tap(find.byKey(const Key('open_boya')));
      await tester.pumpAndSettle();

      // Bubble is hidden while Inspector is open.
      expect(find.byType(BoyaFloatingBubble), findsNothing);
      expect(find.byKey(const Key('close_boya')), findsOneWidget);

      // Host State identity is preserved (no reparenting).
      expect(hostKey.currentState, same(initialState));
      expect(initialState.count, 1);

      // Host subtree is shielded by IgnorePointer, ExcludeSemantics, and ExcludeFocus.
      final ignorePointer = tester.widget<IgnorePointer>(
        find.byKey(const Key('boya_host_ignore_pointer')),
      );
      final excludeSemantics = tester.widget<ExcludeSemantics>(
        find.byKey(const Key('boya_host_exclude_semantics')),
      );
      final excludeFocus = tester.widget<ExcludeFocus>(
        find.byKey(const Key('boya_host_exclude_focus')),
      );
      expect(ignorePointer.ignoring, isTrue);
      expect(excludeSemantics.excluding, isTrue);
      expect(excludeFocus.excluding, isTrue);

      await tester.tap(find.byKey(const Key('close_boya')));
      await tester.pumpAndSettle();

      expect(hostKey.currentState, same(initialState));
      expect(find.text('count:1'), findsOneWidget);
      expect(find.byType(BoyaFloatingBubble), findsOneWidget);
    });

    testWidgets(
        'bubble is 48x48, snaps to nearest horizontal edge within safe area, '
        'and shows red badge for errors and HTTP 5xx', (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(400, 800),
            padding: EdgeInsets.only(top: 40, bottom: 24, left: 10, right: 12),
          ),
          child: MaterialApp(
            builder: (context, child) => BoyaOverlay(
              controller: controller,
              inspectorBuilder: (context) => const Scaffold(
                body: Text('inspector-root'),
              ),
              child: child!,
            ),
            home: const Scaffold(body: Text('host')),
          ),
        ),
      );

      final bubbleFinder = find.byKey(const Key('boya_floating_bubble'));
      expect(bubbleFinder, findsOneWidget);
      expect(tester.getSize(bubbleFinder), const Size(48, 48));

      // No unread badge initially.
      expect(find.byKey(const Key('boya_unread_error_badge')), findsNothing);

      // Drag toward the left half and verify it snaps to left safe edge.
      await tester.drag(bubbleFinder, const Offset(-300, -100));
      await tester.pumpAndSettle();
      final leftRect = tester.getRect(bubbleFinder);
      expect(leftRect.left, closeTo(10 + 8, 1.0));
      expect(leftRect.top, greaterThanOrEqualTo(40 + 8));

      // Raise HTTP 500 via storage update -> badge appears.
      controller.storage.add(
        HttpBoyaEvent(
          id: 'err-http',
          sequenceNumber: controller.nextSequence(),
          timestampUtc: DateTime.utc(2026),
          level: BoyaEventLevel.error,
          method: 'GET',
          url: Uri.parse('https://example.com/fail'),
          requestHeaders: const <String, dynamic>{},
          responseHeaders: const <String, dynamic>{},
          statusCode: 500,
          isCompleted: true,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('boya_unread_error_badge')), findsOneWidget);

      // Tapping bubble opens Inspector and clears badge.
      await tester.tap(bubbleFinder);
      await tester.pumpAndSettle();
      expect(find.text('inspector-root'), findsOneWidget);

      // Close via system Back, bubble returns on the snapped left edge with no badge.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('boya_unread_error_badge')), findsNothing);
      expect(tester.getRect(bubbleFinder).left, closeTo(10 + 8, 1.0));

      // ErrorBoyaEvent also raises badge.
      controller.recordError(StateError('boom'));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('boya_unread_error_badge')), findsOneWidget);
    });

    testWidgets('cancelled drag resets bubble and snaps cleanly to edge',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => BoyaOverlay(
            controller: controller,
            child: child!,
          ),
          home: const Scaffold(body: Text('host')),
        ),
      );

      final bubbleFinder = find.byKey(const Key('boya_floating_bubble'));
      final start = tester.getCenter(bubbleFinder);
      final gesture = await tester.startGesture(start);
      await gesture.moveBy(const Offset(-200, -40));
      await tester.pump();
      await gesture.cancel();
      await tester.pumpAndSettle();

      final snappedRect = tester.getRect(bubbleFinder);
      // Either snapped cleanly to an edge (8 or 344), never stuck mid-screen.
      expect(
        snappedRect.left == 8.0 || snappedRect.left == 344.0,
        isTrue,
        reason: 'bubble left=${snappedRect.left} must snap to an edge',
      );
      final opacity = tester.widget<Opacity>(
        find.ancestor(of: bubbleFinder, matching: find.byType(Opacity)).first,
      );
      expect(opacity.opacity, 0.85);
    });

    testWidgets('applies host brightness unless themeMode overrides',
        (tester) async {
      Brightness? capturedBrightness;

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          builder: (context, child) => BoyaOverlay(
            controller: controller,
            inspectorBuilder: (context) {
              capturedBrightness = Theme.of(context).brightness;
              return const Scaffold(body: Text('light-inspector'));
            },
            child: child!,
          ),
          home: const Scaffold(body: Text('host')),
        ),
      );

      await tester.tap(find.byKey(const Key('boya_floating_bubble')));
      await tester.pumpAndSettle();
      expect(capturedBrightness, Brightness.light);

      // Override to dark while host stays light.
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.light(),
          builder: (context, child) => BoyaOverlay(
            controller: controller,
            themeMode: ThemeMode.dark,
            inspectorBuilder: (context) {
              capturedBrightness = Theme.of(context).brightness;
              return const Scaffold(body: Text('dark-inspector'));
            },
            child: child!,
          ),
          home: const Scaffold(body: Text('host')),
        ),
      );
      await tester.pumpAndSettle();
      expect(capturedBrightness, Brightness.dark);
    });

    testWidgets(
        'system Back pops Boya detail, closes Inspector, then delegates to '
        'go_router StatefulShellRoute without losing branch state',
        (tester) async {
      final branch2CounterKey = GlobalKey<_StatefulHostCounterState>();
      final router = GoRouter(
        initialLocation: '/b1',
        routes: <RouteBase>[
          StatefulShellRoute.indexedStack(
            builder: (context, state, navigationShell) {
              return Scaffold(
                body: navigationShell,
                bottomNavigationBar: Row(
                  children: <Widget>[
                    TextButton(
                      key: const Key('tab_b1'),
                      onPressed: () => navigationShell.goBranch(0),
                      child: const Text('B1'),
                    ),
                    TextButton(
                      key: const Key('tab_b2'),
                      onPressed: () => navigationShell.goBranch(1),
                      child: const Text('B2'),
                    ),
                  ],
                ),
              );
            },
            branches: <StatefulShellBranch>[
              StatefulShellBranch(
                routes: <RouteBase>[
                  GoRoute(
                    path: '/b1',
                    builder: (context, state) => ElevatedButton(
                      key: const Key('push_b1_detail'),
                      onPressed: () => context.push('/b1/detail'),
                      child: const Text('Push B1 detail'),
                    ),
                    routes: <RouteBase>[
                      GoRoute(
                        path: 'detail',
                        builder: (context, state) => const Text('b1-detail'),
                      ),
                    ],
                  ),
                ],
              ),
              StatefulShellBranch(
                routes: <RouteBase>[
                  GoRoute(
                    path: '/b2',
                    builder: (context, state) => Column(
                      children: <Widget>[
                        const Text('b2-root'),
                        Expanded(
                          child: _StatefulHostCounter(key: branch2CounterKey),
                        ),
                        ElevatedButton(
                          key: const Key('push_b2_detail'),
                          onPressed: () => context.push('/b2/detail'),
                          child: const Text('Push B2 detail'),
                        ),
                      ],
                    ),
                    routes: <RouteBase>[
                      GoRoute(
                        path: 'detail',
                        builder: (context, state) => const Text('b2-detail'),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => BoyaOverlay(
            controller: controller,
            inspectorBuilder: (context) => Scaffold(
              body: Column(
                children: <Widget>[
                  const Text('boya-timeline-root'),
                  ElevatedButton(
                    key: const Key('push_boya_detail'),
                    onPressed: () {
                      Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) => const Scaffold(
                            body: Text('boya-detail-screen'),
                          ),
                        ),
                      );
                    },
                    child: const Text('Push Boya Detail'),
                  ),
                ],
              ),
            ),
            child: child!,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Push onto Branch 1.
      await tester.tap(find.byKey(const Key('push_b1_detail')));
      await tester.pumpAndSettle();
      expect(find.text('b1-detail'), findsOneWidget);

      // Switch to Branch 2, mutate branch state, and push Branch 2 detail.
      await tester.tap(find.byKey(const Key('tab_b2')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('host_increment')));
      await tester.pump();
      expect(branch2CounterKey.currentState!.count, 1);

      await tester.tap(find.byKey(const Key('push_b2_detail')));
      await tester.pumpAndSettle();
      expect(find.text('b2-detail'), findsOneWidget);

      // Open Boya Inspector and push a detail route inside Boya's Navigator.
      await tester.tap(find.byKey(const Key('boya_floating_bubble')));
      await tester.pumpAndSettle();
      expect(find.text('boya-timeline-root'), findsOneWidget);

      await tester.tap(find.byKey(const Key('push_boya_detail')));
      await tester.pumpAndSettle();
      expect(find.text('boya-detail-screen'), findsOneWidget);

      // 1st Back: pops Boya detail only; Inspector remains open.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('boya-detail-screen'), findsNothing);
      expect(find.text('boya-timeline-root'), findsOneWidget);
      expect(find.text('b2-detail'), findsOneWidget);

      // 2nd Back: closes Boya Inspector; Branch 2 detail remains intact.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('boya-timeline-root'), findsNothing);
      expect(find.byType(BoyaFloatingBubble), findsOneWidget);
      expect(find.text('b2-detail'), findsOneWidget);

      // 3rd Back: unhandled by Boya, so go_router pops Branch 2 detail!
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('b2-detail'), findsNothing);
      expect(find.text('b2-root'), findsOneWidget);
      expect(branch2CounterKey.currentState!.count, 1);
    });
  });
}
