import 'dart:convert';

import 'package:boya_core/boya_core.dart';
import 'package:test/test.dart';

Map<String, dynamic> _buildNestedSecret(int depth) {
  Map<String, dynamic> current = {'secret': 'top-secret'};
  for (var i = 0; i < depth; i++) {
    current = {'nested': current};
  }
  return current;
}

Object? _descendNested(Map<String, dynamic> root, int steps) {
  Object? current = root;
  for (var i = 0; i < steps; i++) {
    current = (current as Map<String, dynamic>)['nested'];
  }
  return current;
}

void main() {
  const redactor = BoyaRedactor();

  group('BoyaRedactor key matching and headers', () {
    test('uses normalized exact match without false positives', () {
      expect(redactor.isSensitiveKey('x-api-key'), isTrue);
      expect(redactor.isSensitiveKey('X_API_KEY'), isTrue);
      expect(redactor.isSensitiveKey('xApiKey'), isTrue);
      expect(redactor.isSensitiveKey('AccessToken'), isTrue);

      expect(redactor.isSensitiveKey('tokenizer'), isFalse);
      expect(redactor.isSensitiveKey('secretary'), isFalse);
      expect(redactor.isSensitiveKey('monkey'), isFalse);
    });

    test('redacts all 17 default keys and preserves List header shape', () {
      const defaultKeys = [
        'authorization',
        'cookie',
        'set-cookie',
        'x-api-key',
        'api-key',
        'proxy-authorization',
        'password',
        'token',
        'access-token',
        'refresh-token',
        'id-token',
        'secret',
        'client-secret',
        'credit-card',
        'card-number',
        'cvv',
        'ssn',
      ];

      final headers = <String, dynamic>{
        for (final key in defaultKeys)
          key: key == 'set-cookie' ? ['sid=1', 'theme=dark'] : 'sensitive-$key',
        'content-type': 'application/json',
        'x-request-id': ['req-123'],
      };

      final redacted = redactor.redactHeaders(headers);

      for (final key in defaultKeys) {
        if (key == 'set-cookie') {
          expect(redacted[key], ['[REDACTED]'], reason: key);
        } else {
          expect(redacted[key], '[REDACTED]', reason: key);
        }
      }
      expect(redacted['content-type'], 'application/json');
      expect(redacted['x-request-id'], ['req-123']);
    });

    test('respects includeDefaults: false and normalizes additionalKeys', () {
      const custom = BoyaRedactor(
        BoyaRedactionConfig(
          includeDefaults: false,
          additionalKeys: {'x-custom-pin'},
        ),
      );

      expect(custom.isSensitiveKey('xCustomPin'), isTrue);
      expect(custom.isSensitiveKey('X_CUSTOM_PIN'), isTrue);
      expect(custom.isSensitiveKey('password'), isFalse);
      expect(custom.isSensitiveKey('authorization'), isFalse);
    });

    test('catches throwing valueTransform and falls back to [REDACTED]', () {
      final faulty = BoyaRedactor(
        BoyaRedactionConfig(
          valueTransform: (key, value) {
            throw StateError('boom on $key');
          },
        ),
      );

      expect(
        faulty.redactHeaders({'authorization': 'Bearer abc', 'ok': 'yes'}),
        {'authorization': '[REDACTED]', 'ok': 'yes'},
      );
      expect(
        faulty.redactJsonValue({'password': 'pw', 'user': 'alice'}),
        {'password': '[REDACTED]', 'user': 'alice'},
      );
      expect(
        faulty.redactText('password=pw user=alice'),
        'password=[REDACTED] user=alice',
      );
    });
  });

  group('BoyaRedactor URI, metadata, form data, and route arguments', () {
    test(
        'redacts URL userinfo and sensitive query params while preserving others',
        () {
      final uri = Uri.parse(
        'https://alice:hunter2@api.example.com/v1?access_token=abc&page=2&token=x&token=y',
      );
      final redacted = redactor.redactUri(uri);

      expect(redacted.toString(), isNot(contains('alice')));
      expect(redacted.toString(), isNot(contains('hunter2')));
      expect(redacted.toString(), isNot(contains('abc')));
      expect(Uri.decodeComponent(redacted.userInfo), '[REDACTED]');
      expect(redacted.queryParametersAll, {
        'access_token': ['[REDACTED]'],
        'page': ['2'],
        'token': ['[REDACTED]', '[REDACTED]'],
      });
      expect(redacted.toString(), contains('%5BREDACTED%5D'));

      final noQuery = Uri.parse('https://example.com/health');
      expect(
          redactor.redactUri(noQuery).toString(), 'https://example.com/health');
    });

    test('redacts metadata and FormData fields', () {
      expect(redactor.redactMetadata(null), isNull);
      expect(
        redactor.redactMetadata({
          'user': 'alice',
          'nested': {'api_key': 'k123'},
        }),
        {
          'user': 'alice',
          'nested': {'api_key': '[REDACTED]'},
        },
      );
      expect(
        redactor.redactFormDataFields({
          'username': 'alice',
          'password': 'secret',
        }),
        {
          'username': 'alice',
          'password': '[REDACTED]',
        },
      );
    });

    test('redacts Route.arguments structurally for Map and via regex otherwise',
        () {
      expect(redactor.redactRouteArguments(null), isNull);

      final mapArgs = redactor.redactRouteArguments({
        'user': 'bob',
        'accessToken': 'tok999',
        'tokenizer': 'keep-me',
      });
      expect(mapArgs, isNot(contains('tok999')));
      expect(mapArgs, contains('accessToken: [REDACTED]'));
      expect(mapArgs, contains('user: bob'));
      expect(mapArgs, contains('tokenizer: keep-me'));

      final textArgs = redactor.redactRouteArguments(
        'AuthState(accessToken: tok123, password: p@ss, user: bob)',
      );
      expect(
        textArgs,
        'AuthState(accessToken: [REDACTED], password: [REDACTED], user: bob)',
      );

      final longArgs = 'x' * (BoyaConstants.maxNonHttpTextBytes + 100);
      expect(
        utf8ByteLength(redactor.redactRouteArguments(longArgs)!),
        lessThanOrEqualTo(BoyaConstants.maxNonHttpTextBytes),
      );
    });
  });

  group('BoyaRedactor structural guards', () {
    test(
        'detects circular references without flagging shared non-circular DAGs',
        () {
      final cyclic = <String, dynamic>{'name': 'root'};
      cyclic['self'] = cyclic;

      final redactedCyclic =
          redactor.redactJsonValue(cyclic) as Map<String, dynamic>;
      expect(redactedCyclic['name'], 'root');
      expect(redactedCyclic['self'], BoyaConstants.circularRedactedValue);

      final shared = <String, dynamic>{'id': 1, 'token': 'abc'};
      final dag = <String, dynamic>{'first': shared, 'second': shared};
      final redactedDag = redactor.redactJsonValue(dag) as Map<String, dynamic>;
      expect(redactedDag['first'], {'id': 1, 'token': '[REDACTED]'});
      expect(redactedDag['second'], {'id': 1, 'token': '[REDACTED]'});
    });

    test('stops recursion beyond maxDepth without leaking nested secrets', () {
      final atExactDepth =
          _buildNestedSecret(BoyaConstants.maxRedactionDepth - 1);
      final redactedExact =
          redactor.redactJsonValue(atExactDepth) as Map<String, dynamic>;
      expect(
        _descendNested(redactedExact, BoyaConstants.maxRedactionDepth - 1),
        {'secret': '[REDACTED]'},
      );

      final deep = _buildNestedSecret(BoyaConstants.maxRedactionDepth);
      final redacted = redactor.redactJsonValue(deep) as Map<String, dynamic>;

      final atLimit = _descendNested(redacted, BoyaConstants.maxRedactionDepth);
      expect(atLimit, BoyaConstants.maxDepthRedactedValue);
      expect(redacted.toString(), isNot(contains('top-secret')));
    });
  });

  group('BoyaRedactor body redaction and truncation order', () {
    test('redacts nested valid JSON <= 5 MiB before truncating to 1 MiB', () {
      final largePadding = 'a' * (BoyaConstants.maxBodyBytes + 2048);
      final rawJson = jsonEncode({
        'auth': {'refresh_token': 'super-refresh'},
        'padding': largePadding,
        'tail': {'client_secret': 'tail-secret'},
      });
      expect(utf8ByteLength(rawJson), greaterThan(BoyaConstants.maxBodyBytes));
      expect(
        utf8ByteLength(rawJson),
        lessThanOrEqualTo(BoyaConstants.maxJsonParseCeilingBytes),
      );

      final payload = redactor.redactBody(
        rawJson,
        contentType: 'application/json',
      );
      expect(payload.status, BoyaBodyStatus.captured);
      expect(payload.isTruncated, isTrue);
      expect(
        payload.capturedByteLength,
        lessThanOrEqualTo(BoyaConstants.maxBodyBytes),
      );
      expect(payload.data, isA<String>());
      expect(payload.data as String, contains('"refresh_token":"[REDACTED]"'));
      expect(payload.data as String, isNot(contains('super-refresh')));
      expect(payload.data as String, isNot(contains('tail-secret')));
    });

    test('uses regex fallback when JSON exceeds 5 MiB ceiling', () {
      final huge =
          '{"password":"ceiling-secret","pad":"${'b' * BoyaConstants.maxJsonParseCeilingBytes}"}';
      final payload = redactor.redactBody(
        huge,
        contentType: 'application/json',
      );

      expect(payload.status, BoyaBodyStatus.captured);
      expect(payload.isTruncated, isTrue);
      expect(
        payload.capturedByteLength,
        lessThanOrEqualTo(BoyaConstants.maxBodyBytes),
      );
      expect(payload.data as String, isNot(contains('ceiling-secret')));
      expect(payload.data as String, contains('"password":"[REDACTED]"'));
    });

    test('uses regex fallback for invalid JSON and form-urlencoded bodies', () {
      const brokenJson = '{"token": "broken-tok", "unterminated": ';
      final brokenPayload = redactor.redactBody(
        brokenJson,
        contentType: 'application/json',
      );
      expect(brokenPayload.status, BoyaBodyStatus.captured);
      expect(brokenPayload.data as String, isNot(contains('broken-tok')));
      expect(brokenPayload.data as String, contains('"token": "[REDACTED]"'));

      const form = 'username=alice&password=my%20secret&api_key=k999';
      final formPayload = redactor.redactBody(
        form,
        contentType: 'application/x-www-form-urlencoded; charset=utf-8',
      );
      expect(formPayload.status, BoyaBodyStatus.captured);
      expect(
        formPayload.data,
        'username=alice&password=[REDACTED]&api_key=[REDACTED]',
      );
    });

    test('redacts secret straddling 1 MiB truncation boundary', () {
      const target = 'password=supersecretvalue';
      const prefixLength = BoyaConstants.maxBodyBytes - 12;
      final raw = '${'a' * prefixLength}$target&tail=ok';

      final payload = redactor.redactBody(
        raw,
        contentType: 'text/plain',
      );

      expect(payload.status, BoyaBodyStatus.captured);
      expect(payload.isTruncated, isTrue);
      expect(
        payload.capturedByteLength,
        lessThanOrEqualTo(BoyaConstants.maxBodyBytes),
      );
      expect(payload.originalByteLength, utf8ByteLength(raw));
      final text = payload.data as String;
      expect(text, isNot(contains('supersecret')));
      expect(text, isNot(contains('super')));
    });

    test('redacts secrets in JSON, form, Bearer, and Dart toString formats',
        () {
      const text = '{"clientSecret": "cs123"} '
          'password=pw456 '
          'Authorization: Bearer eyJhbGciOiJIUzI1NiJ9.abc.def '
          'AuthState(accessToken: tok123, password: p@ss, user: bob)';
      final redacted = redactor.redactText(text);

      expect(redacted, isNot(contains('cs123')));
      expect(redacted, isNot(contains('pw456')));
      expect(redacted, isNot(contains('eyJhbGciOiJIUzI1NiJ9')));
      expect(redacted, isNot(contains('tok123')));
      expect(redacted, isNot(contains('p@ss')));
      expect(redacted, contains('Authorization: Bearer [REDACTED]'));
      expect(
        redacted,
        contains(
          'AuthState(accessToken: [REDACTED], password: [REDACTED], user: bob)',
        ),
      );
    });

    test('applies custom regex rules', () {
      final custom = BoyaRedactor(
        BoyaRedactionConfig(
          regexRules: [
            BoyaRegexRule(
              RegExp(r'EMP-\d{4}'),
              replacement: '[EMP_ID]',
            ),
          ],
        ),
      );

      expect(custom.redactText('user EMP-1234 logged in'),
          'user [EMP_ID] logged in');
    });

    test('handles 32 KiB adversarial input quickly (anti-ReDoS sanity)', () {
      final adversarial = List.filled(
        400,
        'password: ${' ' * 70}, ',
      ).join();
      expect(
        utf8ByteLength(adversarial),
        greaterThanOrEqualTo(BoyaConstants.maxNonHttpTextBytes),
      );

      final stopwatch = Stopwatch()..start();
      final result = redactor.redactText(adversarial);
      stopwatch.stop();

      expect(
        utf8ByteLength(result),
        lessThanOrEqualTo(BoyaConstants.maxNonHttpTextBytes),
      );
      expect(stopwatch.elapsedMilliseconds, lessThan(200));
    });

    test('redacts Map and null bodies cleanly', () {
      final nullPayload = redactor.redactBody(null);
      expect(nullPayload.status, BoyaBodyStatus.captured);
      expect(nullPayload.data, isNull);
      expect(nullPayload.capturedByteLength, 0);

      final mapPayload = redactor.redactBody(
        {
          'user': 'alice',
          'nested': {'cvv': '123'}
        },
        contentType: 'application/json',
      );
      expect(mapPayload.status, BoyaBodyStatus.captured);
      expect(mapPayload.data, {
        'user': 'alice',
        'nested': {'cvv': '[REDACTED]'}
      });
      expect(mapPayload.isTruncated, isFalse);
    });
  });
}
