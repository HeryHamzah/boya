import 'dart:convert';

import 'package:boya_core/boya_core.dart';
import 'package:test/test.dart';

bool _hasUnpairedSurrogate(String value) {
  for (var i = 0; i < value.length; i++) {
    final unit = value.codeUnitAt(i);
    if (unit >= 0xD800 && unit <= 0xDBFF) {
      if (i + 1 >= value.length) return true;
      final next = value.codeUnitAt(i + 1);
      if (next < 0xDC00 || next > 0xDFFF) return true;
      i++;
    } else if (unit >= 0xDC00 && unit <= 0xDFFF) {
      return true;
    }
  }
  return false;
}

void main() {
  group('UTF-8 utilities', () {
    test('utf8ByteLength matches utf8.encode length across rune widths', () {
      const samples = [
        '',
        'hello',
        'café',
        '漢字テスト',
        'a😀é中🚀',
      ];
      for (final sample in samples) {
        expect(
          utf8ByteLength(sample),
          utf8.encode(sample).length,
          reason: sample,
        );
      }
    });

    test('truncates multi-byte UTF-8 without splitting code points', () {
      // 'a' (1B) + '😀' (4B) + 'é' (2B) = 7 bytes
      final r5 = truncateUtf8('a😀é', 5);
      expect(r5.text, 'a😀');
      expect(r5.capturedByteLength, 5);
      expect(r5.originalByteLength, 7);
      expect(r5.isTruncated, isTrue);

      final r4 = truncateUtf8('a😀é', 4);
      expect(r4.text, 'a'); // must NOT split 4-byte emoji
      expect(r4.capturedByteLength, 1);
      expect(r4.originalByteLength, 7);
      expect(r4.isTruncated, isTrue);

      // '中' (3B) + 'é' (2B) = 5 bytes
      final cjk2 = truncateUtf8('中é', 2);
      expect(cjk2.text, '');
      expect(cjk2.capturedByteLength, 0);
      expect(cjk2.originalByteLength, 5);
      expect(cjk2.isTruncated, isTrue);

      final cjk4 = truncateUtf8('中é', 4);
      expect(cjk4.text, '中');
      expect(cjk4.capturedByteLength, 3);
      expect(cjk4.originalByteLength, 5);
      expect(cjk4.isTruncated, isTrue);
    });

    test('truncates cleanly when multi-byte chars straddle 32 KiB and 1 MiB',
        () {
      for (final limit in [
        BoyaConstants.maxNonHttpTextBytes,
        BoyaConstants.maxBodyBytes,
      ]) {
        for (final char in ['é', '中', '😀']) {
          final prefix = 'x' * (limit - 1);
          final input = '$prefix$char tail';
          final result = truncateUtf8(input, limit);

          expect(result.isTruncated, isTrue);
          expect(result.text, prefix);
          expect(result.capturedByteLength, limit - 1);
          expect(result.originalByteLength, utf8.encode(input).length);
          expect(result.text.contains('\uFFFD'), isFalse);
          expect(_hasUnpairedSurrogate(result.text), isFalse);
          expect(utf8.decode(utf8.encode(result.text)), result.text);
        }
      }
    });

    test('handles exact boundary, empty string, and non-positive maxBytes', () {
      const text = 'a😀é'; // 7 bytes
      final exact = truncateUtf8(text, 7);
      expect(exact.text, text);
      expect(exact.capturedByteLength, 7);
      expect(exact.originalByteLength, 7);
      expect(exact.isTruncated, isFalse);

      final empty = truncateUtf8('', 10);
      expect(empty.text, '');
      expect(empty.capturedByteLength, 0);
      expect(empty.originalByteLength, 0);
      expect(empty.isTruncated, isFalse);

      final zero = truncateUtf8(text, 0);
      expect(zero.text, '');
      expect(zero.capturedByteLength, 0);
      expect(zero.originalByteLength, 7);
      expect(zero.isTruncated, isTrue);

      final negative = truncateUtf8(text, -5);
      expect(negative.text, '');
      expect(negative.capturedByteLength, 0);
      expect(negative.originalByteLength, 7);
      expect(negative.isTruncated, isTrue);

      final emptyZero = truncateUtf8('', 0);
      expect(emptyZero.text, '');
      expect(emptyZero.capturedByteLength, 0);
      expect(emptyZero.originalByteLength, 0);
      expect(emptyZero.isTruncated, isFalse);
    });

    test('sliceUtf8Prefix respects rune boundaries without mutating content',
        () {
      expect(sliceUtf8Prefix('a😀é', 0), '');
      expect(sliceUtf8Prefix('a😀é', -1), '');
      expect(sliceUtf8Prefix('a😀é', 4), 'a');
      expect(sliceUtf8Prefix('a😀é', 5), 'a😀');
      expect(sliceUtf8Prefix('a😀é', 100), 'a😀é');
    });
  });

  group('Content-Type classifier', () {
    test('normalizeContentType lowercases and strips parameters', () {
      expect(
        normalizeContentType(' Application/JSON; charset=utf-8 '),
        'application/json',
      );
      expect(normalizeContentType('TEXT/PLAIN'), 'text/plain');
      expect(normalizeContentType('  ; charset=utf-8'), isNull);
      expect(normalizeContentType('   '), isNull);
      expect(normalizeContentType(null), isNull);
    });

    test('classifies binary denylist and bytes text allowlist accurately', () {
      for (final mime in [
        'application/octet-stream',
        'APPLICATION/OCTET-STREAM; name=blob.bin',
        'video/mp4',
        'audio/mpeg',
        'image/png',
        'application/pdf',
        'application/zip',
        'font/woff2',
        'text/event-stream; charset=utf-8',
      ]) {
        expect(isBinaryOrStreamContentType(mime), isTrue, reason: mime);
      }

      for (final mime in [
        null,
        '',
        'application/json',
        'application/problem+json; charset=utf-8',
        'text/plain',
        'application/x-www-form-urlencoded',
      ]) {
        expect(isBinaryOrStreamContentType(mime), isFalse, reason: '$mime');
      }

      expect(
        isTextContentTypeForBytes('application/problem+json; charset=utf-8'),
        isTrue,
      );
      expect(isTextContentTypeForBytes('application/json'), isTrue);
      expect(isTextContentTypeForBytes('application/xml'), isTrue);
      expect(isTextContentTypeForBytes('application/soap+xml'), isTrue);
      expect(isTextContentTypeForBytes('text/plain; charset=utf-8'), isTrue);
      expect(isTextContentTypeForBytes('text/event-stream'), isFalse);
      expect(
        isTextContentTypeForBytes('application/x-www-form-urlencoded'),
        isTrue,
      );
      expect(isTextContentTypeForBytes('application/octet-stream'), isFalse);
      expect(isTextContentTypeForBytes('image/png'), isFalse);
      expect(isTextContentTypeForBytes(null), isFalse);
    });
  });
}
