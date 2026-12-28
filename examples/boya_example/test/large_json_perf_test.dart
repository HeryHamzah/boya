import 'dart:async';
import 'dart:convert';

import 'package:boya_core/boya_core.dart';
import 'package:boya_example/demo_api.dart';
import 'package:boya_flutter/boya_flutter.dart';
// ignore: deprecated_member_use, keeps compatibility with flutter: '>=3.27.0'.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      '500 KB JSON records pending shell, redacts off-thread, and renders lazily',
      (tester) async {
    final controller = BoyaController.create(
      config: const BoyaConfig(enabled: true),
    );
    final api = DemoApi(controller: controller);

    addTearDown(() {
      api.close();
      controller.dispose();
    });

    final result = await tester.runAsync<Map<String, Object?>>(() async {
      final pendingShellCompleter = Completer<HttpBoyaEvent>();
      final capturedCompleter = Completer<HttpBoyaEvent>();
      // Subscribe inside runAsync so broadcast(sync: false) delivers microtasks
      // in the real async zone instead of waiting on FakeAsync.
      final subscription = controller.storage.updates.listen((update) {
        if (update is! BoyaStorageUpdated) {
          return;
        }
        final event = update.event;
        if (event is! HttpBoyaEvent || !event.isCompleted) {
          return;
        }
        if (!pendingShellCompleter.isCompleted &&
            event.responseBody?.status == BoyaBodyStatus.pending) {
          pendingShellCompleter.complete(event);
        }
        if (!capturedCompleter.isCompleted &&
            event.responseBody?.status == BoyaBodyStatus.captured) {
          capturedCompleter.complete(event);
        }
      });

      try {
        final rawResponseSize = utf8ByteLength(DemoApi.buildLargeJsonPayload());
        expect(rawResponseSize, greaterThanOrEqualTo(500 * 1024));

        await api.fetchLargeJson();

        final pendingEvent = await pendingShellCompleter.future.timeout(
          const Duration(seconds: 5),
        );
        expect(pendingEvent.statusCode, 200);
        expect(pendingEvent.durationMs, isNotNull);
        expect(pendingEvent.durationMs, greaterThanOrEqualTo(0));
        expect(pendingEvent.responseBody?.status, BoyaBodyStatus.pending);

        final capturedEvent = await capturedCompleter.future.timeout(
          const Duration(seconds: 15),
        );
        final payload = capturedEvent.responseBody!;
        expect(payload.status, BoyaBodyStatus.captured);
        expect(payload.originalByteLength, greaterThanOrEqualTo(500 * 1024));

        final serialized = payload.data is String
            ? payload.data! as String
            : jsonEncode(payload.data);
        return <String, Object?>{
          'payload': payload,
          'serialized': serialized,
        };
      } finally {
        await subscription.cancel();
      }
    });

    final payload = result!['payload']! as BoyaPayload;
    final serialized = result['serialized']! as String;

    // Zero secret leakage after off-thread redaction.
    expect(serialized, contains('[REDACTED]'));
    expect(serialized, isNot(contains('large-nested-access-token')));
    expect(serialized, isNot(contains('large-nested-refresh-token')));
    expect(serialized, isNot(contains('large-nested-password')));
    expect(serialized, isNot(contains('root-level-secret-password')));

    await tester.binding.setSurfaceSize(const Size(430, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: BoyaTheme.dark(),
        home: Scaffold(
          body: SizedBox(
            height: 600,
            child: BoyaJsonViewer(payload: payload),
          ),
        ),
      ),
    );

    // Wait for async large-payload parsing if the payload arrived as String.
    final parseDeadline = DateTime.now().add(const Duration(seconds: 10));
    while (DateTime.now().isBefore(parseDeadline) &&
        find.byKey(const Key('boya_json_raw_toggle')).evaluate().isEmpty) {
      await tester.runAsync<void>(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
    }

    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('boya_json_raw_toggle')), findsOneWidget);
    // Root starts expanded, child containers stay collapsed -> bounded tile count.
    expect(find.byIcon(Icons.copy).evaluate().length, lessThanOrEqualTo(10));

    // Expand `items` and verify ListView.builder keeps rendered nodes bounded.
    final itemsRow = find.textContaining('items');
    expect(itemsRow, findsOneWidget);
    await tester.tap(itemsRow);
    await tester.pump();
    expect(find.byIcon(Icons.copy).evaluate().length, lessThanOrEqualTo(40));

    // Toggle to Raw Text view and wait for lazy pretty-printing to complete.
    await tester.tap(find.byKey(const Key('boya_json_raw_toggle')));
    await tester.pump();
    final rawDeadline = DateTime.now().add(const Duration(seconds: 15));
    while (DateTime.now().isBefore(rawDeadline) &&
        find.byType(LinearProgressIndicator).evaluate().isNotEmpty) {
      await tester.runAsync<void>(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
    }

    expect(tester.takeException(), isNull);
    expect(find.byType(SelectionArea), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });
}
