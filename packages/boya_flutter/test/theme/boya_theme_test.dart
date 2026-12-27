import 'package:boya_core/boya_core.dart';
import 'package:boya_flutter/boya_flutter.dart';
import 'package:boya_flutter/src/utils/boya_formatters.dart';
// ignore: deprecated_member_use, keeps compatibility with flutter: '>=3.27.0'.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BoyaColors', () {
    test('dark theme exposes exact DESIGN.md semantic tokens', () {
      final theme = BoyaTheme.dark();
      final colors = theme.extension<BoyaColors>();

      expect(theme.brightness, Brightness.dark);
      expect(theme.useMaterial3, isTrue);
      expect(theme.visualDensity, VisualDensity.compact);
      expect(colors, isNotNull);

      expect(colors!.httpSuccess, const Color(0xFF4ADE80));
      expect(colors.httpRedirect, const Color(0xFF60A5FA));
      expect(colors.httpClientError, const Color(0xFFFBBF24));
      expect(colors.httpServerError, const Color(0xFFF87171));
      expect(colors.httpPending, const Color(0xFF94A3B8));

      expect(colors.categoryHttp, const Color(0xFF38BDF8));
      expect(colors.categoryError, const Color(0xFFF87171));
      expect(colors.categoryState, const Color(0xFFC084FC));
      expect(colors.categoryRoute, const Color(0xFF2DD4BF));
      expect(colors.categoryLog, const Color(0xFF94A3B8));

      expect(colors.jsonKey, isA<Color>());
      expect(colors.jsonString, isA<Color>());
      expect(colors.jsonNumber, isA<Color>());
      expect(colors.jsonLiteral, isA<Color>());
      expect(colors.redactedMuted, isA<Color>());
    });

    test('light theme exposes exact DESIGN.md semantic tokens', () {
      final theme = BoyaTheme.light();
      final colors = theme.extension<BoyaColors>();

      expect(theme.brightness, Brightness.light);
      expect(theme.useMaterial3, isTrue);
      expect(theme.visualDensity, VisualDensity.compact);
      expect(colors, isNotNull);

      expect(colors!.httpSuccess, const Color(0xFF15803D));
      expect(colors.httpRedirect, const Color(0xFF1D4ED8));
      expect(colors.httpClientError, const Color(0xFFB45309));
      expect(colors.httpServerError, const Color(0xFFB91C1C));
      expect(colors.httpPending, const Color(0xFF475569));

      expect(colors.categoryHttp, const Color(0xFF38BDF8));
      expect(colors.categoryError, const Color(0xFFF87171));
      expect(colors.categoryState, const Color(0xFFC084FC));
      expect(colors.categoryRoute, const Color(0xFF2DD4BF));
      expect(colors.categoryLog, const Color(0xFF94A3B8));
    });

    test('copyWith and lerp update colors accurately', () {
      const dark = BoyaColors.dark();
      const light = BoyaColors.light();
      final copied = dark.copyWith(httpSuccess: const Color(0xFF00FF00));

      expect(copied.httpSuccess, const Color(0xFF00FF00));
      expect(copied.httpRedirect, dark.httpRedirect);

      final lerpedStart = dark.lerp(light, 0);
      final lerpedEnd = dark.lerp(light, 1);
      final lerpedNull = dark.lerp(null, 0.5);

      expect(lerpedStart.httpSuccess, dark.httpSuccess);
      expect(lerpedEnd.httpSuccess, light.httpSuccess);
      expect(lerpedNull, same(dark));
    });
  });

  group('BoyaTheme.monoStyle', () {
    testWidgets('returns monospace style with tabular figures and height 1.4',
        (tester) async {
      late TextStyle style;
      await tester.pumpWidget(
        MaterialApp(
          theme: BoyaTheme.dark(),
          home: Builder(
            builder: (context) {
              style = BoyaTheme.monoStyle(
                context,
                color: const Color(0xFF4ADE80),
                fontSize: 13,
                fontWeight: FontWeight.w600,
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(style.fontFamily, 'monospace');
      expect(style.fontSize, 13);
      expect(style.height, 1.4);
      expect(style.color, const Color(0xFF4ADE80));
      expect(style.fontWeight, FontWeight.w600);
      expect(style.fontFeatures, contains(const FontFeature.tabularFigures()));
    });
  });

  group('boya_formatters', () {
    test('formatTimestamp formats UTC timestamp as local HH:mm:ss.SSS', () {
      final utc = DateTime.utc(2026, 12, 27, 9, 5, 3, 7);
      final local = utc.toLocal();
      final expected = '${local.hour.toString().padLeft(2, '0')}:'
          '${local.minute.toString().padLeft(2, '0')}:'
          '${local.second.toString().padLeft(2, '0')}.'
          '${local.millisecond.toString().padLeft(3, '0')}';

      expect(formatTimestamp(utc), expected);
    });

    test('formatDuration handles null and millisecond values', () {
      expect(formatDuration(null), '—');
      expect(formatDuration(0), '0 ms');
      expect(formatDuration(42), '42 ms');
      expect(formatDuration(1250), '1250 ms');
    });

    test('formatBytes formats binary units cleanly', () {
      expect(formatBytes(null), '—');
      expect(formatBytes(0), '0 B');
      expect(formatBytes(512), '512 B');
      expect(formatBytes(1024), '1.0 KiB');
      expect(formatBytes(1536), '1.5 KiB');
      expect(formatBytes(1024 * 1024), '1.0 MiB');
      expect(formatBytes(1024 * 1024 * 1024), '1.0 GiB');
    });

    test('decodeRedactedQueryValue decodes encoded redacted marker', () {
      expect(decodeRedactedQueryValue('%5BREDACTED%5D'), '[REDACTED]');
      expect(decodeRedactedQueryValue('%5bREDACTED%5d'), '[REDACTED]');
      expect(
        decodeRedactedQueryValue('token=%5BREDACTED%5D&page=2'),
        'token=[REDACTED]&page=2',
      );
      expect(decodeRedactedQueryValue('plain'), 'plain');
    });

    test('bodyStatusLabel returns concise label for every BoyaBodyStatus', () {
      for (final status in BoyaBodyStatus.values) {
        expect(bodyStatusLabel(status), isNotEmpty);
      }
      expect(bodyStatusLabel(BoyaBodyStatus.pending), 'Pending');
      expect(bodyStatusLabel(BoyaBodyStatus.captured), 'Captured');
      expect(bodyStatusLabel(BoyaBodyStatus.skippedBinary), 'Skipped (binary)');
      expect(bodyStatusLabel(BoyaBodyStatus.failed), 'Failed');
    });
  });
}
