import 'dart:convert';

import 'package:boya_core/boya_core.dart';
import 'package:boya_flutter/boya_flutter.dart';
// ignore: deprecated_member_use, keeps compatibility with flutter: '>=3.27.0'.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

final class _ToJsonSpy {
  _ToJsonSpy(this.onToJson);

  final VoidCallback onToJson;

  Map<String, dynamic> toJson() {
    onToJson();
    return const <String, dynamic>{'ok': true};
  }
}

Widget _wrapViewer(BoyaPayload? payload) {
  return MaterialApp(
    theme: BoyaTheme.dark(),
    home: Scaffold(
      body: BoyaJsonViewer(payload: payload),
    ),
  );
}

void main() {
  group('BoyaJsonViewer status banners', () {
    testWidgets('null payload renders No body', (tester) async {
      await tester.pumpWidget(_wrapViewer(null));
      expect(find.text('No body'), findsOneWidget);
    });

    testWidgets('pending payload renders Redacting payload and spinner',
        (tester) async {
      await tester.pumpWidget(
        _wrapViewer(const BoyaPayload.pending(contentType: 'application/json')),
      );
      expect(find.text('Redacting payload...'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('No body'), findsNothing);
    });

    testWidgets('failed payload renders error banner with errorReason',
        (tester) async {
      await tester.pumpWidget(
        _wrapViewer(
          const BoyaPayload.failed(errorReason: 'circular object graph'),
        ),
      );
      expect(find.textContaining('circular object graph'), findsOneWidget);
      expect(find.text('No body'), findsNothing);
    });

    testWidgets(
        'skippedBinary renders MIME type and Content-Length without Image',
        (tester) async {
      await tester.pumpWidget(
        _wrapViewer(
          const BoyaPayload.skippedBinary(
            contentType: 'image/png',
            originalByteLength: 2048,
          ),
        ),
      );
      expect(find.textContaining('image/png'), findsOneWidget);
      expect(find.textContaining('2.0 KiB'), findsOneWidget);
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('truncated payload renders yellow warning banner',
        (tester) async {
      await tester.pumpWidget(
        _wrapViewer(
          const BoyaPayload.captured(
            data: '{"partial":"truncated',
            capturedByteLength: 1024 * 1024,
            originalByteLength: 2 * 1024 * 1024,
            isTruncated: true,
            contentType: 'application/json',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('1.0 MiB'), findsOneWidget);
      expect(find.textContaining('2.0 MiB'), findsOneWidget);
    });
  });

  group('BoyaJsonViewer tree, raw, and clipboard', () {
    testWidgets(
        'renders lazy ListView.builder tree, expands/collapses nodes, and toggles Raw Text',
        (tester) async {
      final raw = jsonEncode(<String, dynamic>{
        'user': <String, dynamic>{'name': 'Alice', 'role': 'admin'},
        'tags': <String>['alpha', 'beta', 'gamma'],
        'count': 42,
        'active': true,
      });
      await tester.pumpWidget(
        _wrapViewer(
          BoyaPayload.captured(
            data: raw,
            capturedByteLength: raw.length,
            originalByteLength: raw.length,
            contentType: 'application/json',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tree view uses lazy ListView.builder.
      expect(find.byType(ListView), findsOneWidget);
      expect(find.textContaining('{ 2 keys }'), findsOneWidget);
      expect(find.textContaining('[ 3 items ]'), findsOneWidget);
      expect(find.textContaining('Alice'), findsNothing);

      // Expand nested object.
      await tester.tap(find.textContaining('{ 2 keys }'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Alice'), findsOneWidget);

      // Collapse nested object again.
      await tester.tap(find.textContaining('{ 2 keys }'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Alice'), findsNothing);

      // Expand array.
      await tester.tap(find.textContaining('[ 3 items ]'));
      await tester.pumpAndSettle();
      expect(find.textContaining('alpha'), findsOneWidget);

      // Toggle Raw Text (wrapped in SelectionArea).
      await tester.tap(find.byKey(const Key('boya_json_raw_toggle')));
      await tester.pumpAndSettle();
      expect(find.byType(SelectionArea), findsOneWidget);
      expect(find.textContaining('"name": "Alice"'), findsOneWidget);
    });

    testWidgets('falls back cleanly to Raw Text for non-JSON payloads',
        (tester) async {
      const xml = '<root><item>hello</item></root>';
      await tester.pumpWidget(
        _wrapViewer(
          const BoyaPayload.captured(
            data: xml,
            capturedByteLength: xml.length,
            originalByteLength: xml.length,
            contentType: 'application/xml',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SelectionArea), findsOneWidget);
      expect(find.textContaining('<item>hello</item>'), findsOneWidget);
    });

    testWidgets('Copy Node and Copy All write valid JSON to clipboard',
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

      final raw = jsonEncode(<String, dynamic>{
        'user': <String, dynamic>{'name': 'Alice'},
      });
      await tester.pumpWidget(
        _wrapViewer(
          BoyaPayload.captured(
            data: raw,
            capturedByteLength: raw.length,
            originalByteLength: raw.length,
            contentType: 'application/json',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Copy nested 'user' node.
      await tester.tap(find.byKey(const Key('boya_json_copy_node_\$.user')));
      await tester.pump();
      expect(copiedText, '{"name":"Alice"}');

      // Copy All.
      await tester.tap(find.byKey(const Key('boya_json_copy_all')));
      await tester.pump();
      expect(copiedText, raw);
    });

    testWidgets('parses >50 KiB JSON via BoyaCompute lazily', (tester) async {
      final items = List<Map<String, dynamic>>.generate(
        600,
        (i) => <String, dynamic>{
          'id': i,
          'payload': 'x' * 80,
        },
      );
      final raw = jsonEncode(<String, dynamic>{'items': items});
      expect(raw.length, greaterThan(BoyaConstants.isolateThresholdBytes));

      await tester.pumpWidget(
        _wrapViewer(
          BoyaPayload.captured(
            data: raw,
            capturedByteLength: raw.length,
            originalByteLength: raw.length,
            contentType: 'application/json',
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('[ 600 items ]'), findsOneWidget);
      // Expand the 600-item array and verify ListView.builder only renders visible rows.
      await tester.tap(find.textContaining('[ 600 items ]'));
      await tester.pumpAndSettle();
      expect(find.byType(ListView), findsOneWidget);
      expect(
        find.byKey(const Key('boya_json_copy_node_\$.items[599]')),
        findsNothing,
      );
    });

    testWidgets(
        'skips eager jsonEncode on large Map payloads during initial build',
        (tester) async {
      var encodeCalls = 0;
      final spy = _ToJsonSpy(() => encodeCalls++);
      final data = <String, dynamic>{
        'nested': <String, dynamic>{'spy': spy},
      };

      await tester.pumpWidget(
        _wrapViewer(
          BoyaPayload.captured(
            data: data,
            capturedByteLength: 64 * 1024,
            originalByteLength: 64 * 1024,
            contentType: 'application/json',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('{ 1 keys }'), findsNWidgets(2));
      expect(encodeCalls, 0);
    });

    testWidgets(
        'escapes dotted and bracketed keys so sibling paths do not collide',
        (tester) async {
      final raw = jsonEncode(<String, dynamic>{
        'a.b': 1,
        'a': <String, dynamic>{'b': 2},
        'c[0]': 3,
        'c': <int>[4],
      });

      await tester.pumpWidget(
        _wrapViewer(
          BoyaPayload.captured(
            data: raw,
            capturedByteLength: raw.length,
            originalByteLength: raw.length,
            contentType: 'application/json',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Expand nested 'a' object and 'c' list so both dotted/bracketed pairs are visible.
      await tester.tap(find.textContaining('{ 1 keys }'));
      await tester.tap(find.textContaining('[ 1 items ]'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
          find.byKey(const Key('boya_json_copy_node_\$.a~1b')), findsOneWidget);
      expect(
          find.byKey(const Key('boya_json_copy_node_\$.a.b')), findsOneWidget);
      expect(
        find.byKey(const Key('boya_json_copy_node_\$.c~20~3')),
        findsOneWidget,
      );
      expect(
          find.byKey(const Key('boya_json_copy_node_\$.c[0]')), findsOneWidget);
    });
  });
}
