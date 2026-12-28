import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:boya_core/boya_core.dart';
import 'package:boya_dio/src/boya_dio_normalizer.dart';
import 'package:dio/dio.dart';
import 'package:test/test.dart';

class _DtoWithToJson {
  _DtoWithToJson(this.name, this.secret, {this.child});

  final String name;
  final String secret;
  final Object? child;

  Map<String, dynamic> toJson() => {
        'name': name,
        'token': secret,
        if (child != null) 'child': child,
      };
}

class _ThrowingToJson {
  Map<String, dynamic> toJson() => throw StateError('boom');
}

class _CircularToJson {
  Map<String, dynamic> toJson() => {'self': this};
}

class _UnsendableNoToJson {
  final Object marker = Object();
}

void main() {
  const redactor = BoyaRedactor();
  const threshold = BoyaConstants.isolateThresholdBytes;
  const maxBody = BoyaConstants.maxBodyBytes;
  const jsonCeiling = BoyaConstants.maxJsonParseCeilingBytes;

  group('BoyaDioNormalizer.normalizeRequestBody', () {
    test('returns NormalizedImmediate with null data for null body', () {
      final options = RequestOptions(path: '/users');

      final result = BoyaDioNormalizer.normalizeRequestBody(
        options,
        redactor: redactor,
        isolateThresholdBytes: threshold,
        maxBodyBytes: maxBody,
        jsonCeilingBytes: jsonCeiling,
      );

      expect(result, isA<NormalizedImmediate>());
      final payload = (result as NormalizedImmediate).payload;
      expect(payload.status, BoyaBodyStatus.captured);
      expect(payload.data, isNull);
      expect(payload.originalByteLength, 0);
      expect(payload.capturedByteLength, 0);
    });

    test('bypasses Stream<List<int>> without subscribing', () {
      var listened = false;
      final controller = StreamController<List<int>>.broadcast(
        onListen: () => listened = true,
      );
      addTearDown(controller.close);

      final options = RequestOptions(
        path: '/upload',
        data: controller.stream,
        headers: {
          Headers.contentTypeHeader: 'application/octet-stream',
          Headers.contentLengthHeader: '2048',
        },
      );

      final result = BoyaDioNormalizer.normalizeRequestBody(
        options,
        redactor: redactor,
        isolateThresholdBytes: threshold,
        maxBodyBytes: maxBody,
        jsonCeilingBytes: jsonCeiling,
      );

      expect(listened, isFalse);
      expect(result, isA<NormalizedImmediate>());
      final payload = (result as NormalizedImmediate).payload;
      expect(payload.status, BoyaBodyStatus.skippedBinary);
      expect(payload.contentType, 'application/octet-stream');
      expect(payload.originalByteLength, 2048);
    });

    test('bypasses binary content types and raw bytes without text MIME', () {
      final pdfOptions = RequestOptions(
        path: '/doc',
        data: 'binary-ish',
        headers: {Headers.contentTypeHeader: 'application/pdf; charset=utf-8'},
      );
      final pdfResult = BoyaDioNormalizer.normalizeRequestBody(
        pdfOptions,
        redactor: redactor,
        isolateThresholdBytes: threshold,
        maxBodyBytes: maxBody,
        jsonCeilingBytes: jsonCeiling,
      );
      expect((pdfResult as NormalizedImmediate).payload.status,
          BoyaBodyStatus.skippedBinary);

      final rawBytesOptions = RequestOptions(
        path: '/raw',
        data: Uint8List.fromList([1, 2, 3, 4]),
      );
      final rawBytesResult = BoyaDioNormalizer.normalizeRequestBody(
        rawBytesOptions,
        redactor: redactor,
        isolateThresholdBytes: threshold,
        maxBodyBytes: maxBody,
        jsonCeilingBytes: jsonCeiling,
      );
      final rawPayload = (rawBytesResult as NormalizedImmediate).payload;
      expect(rawPayload.status, BoyaBodyStatus.skippedBinary);
      expect(rawPayload.originalByteLength, 4);
    });

    test('extracts redacted FormData metadata without reading file streams',
        () {
      var streamListened = false;
      final fileStream = StreamController<List<int>>.broadcast(
        onListen: () => streamListened = true,
      );
      addTearDown(fileStream.close);

      final formData = FormData()
        ..fields.addAll(const [
          MapEntry('username', 'alice'),
          MapEntry('password', 'hunter2'),
          MapEntry('tag', 'a'),
          MapEntry('tag', 'b'),
          MapEntry('token', 'tok-1'),
          MapEntry('token', 'tok-2'),
        ])
        ..files.add(
          MapEntry(
            'avatar',
            MultipartFile.fromStream(
              () => fileStream.stream,
              1234,
              filename: 'avatar.png',
              contentType: DioMediaType('image', 'png'),
            ),
          ),
        );

      final options = RequestOptions(
        path: '/profile',
        data: formData,
        contentType: Headers.multipartFormDataContentType,
      );

      final result = BoyaDioNormalizer.normalizeRequestBody(
        options,
        redactor: redactor,
        isolateThresholdBytes: threshold,
        maxBodyBytes: maxBody,
        jsonCeilingBytes: jsonCeiling,
      );

      expect(streamListened, isFalse);
      expect(result, isA<NormalizedImmediate>());
      final payload = (result as NormalizedImmediate).payload;
      expect(payload.status, BoyaBodyStatus.captured);
      final data = payload.data as Map<String, dynamic>;
      final fields = data['fields'] as Map<String, dynamic>;
      expect(fields['username'], 'alice');
      expect(fields['password'], BoyaConstants.redactedValue);
      expect(fields['tag'], ['a', 'b']);
      expect(fields['token'], [
        BoyaConstants.redactedValue,
        BoyaConstants.redactedValue,
      ]);
      final files = data['files'] as List<dynamic>;
      expect(files, [
        {
          'field': 'avatar',
          'filename': 'avatar.png',
          'contentType': 'image/png',
          'length': 1234,
        },
      ]);
    });

    test('recursively normalizes custom objects with toJson()', () {
      final options = RequestOptions(
        path: '/items',
        data: _DtoWithToJson(
          'parent',
          'secret-parent',
          child: [_DtoWithToJson('child', 'secret-child')],
        ),
        contentType: Headers.jsonContentType,
      );

      final result = BoyaDioNormalizer.normalizeRequestBody(
        options,
        redactor: redactor,
        isolateThresholdBytes: threshold,
        maxBodyBytes: maxBody,
        jsonCeilingBytes: jsonCeiling,
      );

      expect(result, isA<NormalizedImmediate>());
      final payload = (result as NormalizedImmediate).payload;
      expect(payload.status, BoyaBodyStatus.captured);
      expect(payload.data, {
        'name': 'parent',
        'token': BoyaConstants.redactedValue,
        'child': [
          {
            'name': 'child',
            'token': BoyaConstants.redactedValue,
          },
        ],
      });
    });

    test(
        'returns BoyaPayload.failed for throwing, circular, or unsendable body',
        () {
      for (final badBody in [
        _ThrowingToJson(),
        _CircularToJson(),
        _UnsendableNoToJson(),
      ]) {
        final options = RequestOptions(
          path: '/bad',
          data: badBody,
          contentType: Headers.jsonContentType,
        );
        final result = BoyaDioNormalizer.normalizeRequestBody(
          options,
          redactor: redactor,
          isolateThresholdBytes: threshold,
          maxBodyBytes: maxBody,
          jsonCeilingBytes: jsonCeiling,
        );
        expect(result, isA<NormalizedImmediate>());
        final payload = (result as NormalizedImmediate).payload;
        expect(payload.status, BoyaBodyStatus.failed);
        expect(payload.errorReason, isNotNull);
        expect(payload.errorReason, isNotEmpty);
      }

      final circularMap = <String, dynamic>{};
      circularMap['self'] = circularMap;
      final mapResult = BoyaDioNormalizer.normalizeRequestBody(
        RequestOptions(path: '/cycle', data: circularMap),
        redactor: redactor,
        isolateThresholdBytes: threshold,
        maxBodyBytes: maxBody,
        jsonCeilingBytes: jsonCeiling,
      );
      expect(
        (mapResult as NormalizedImmediate).payload.status,
        BoyaBodyStatus.failed,
      );
    });

    test('returns NormalizedPendingCompute for payloads larger than 50 KiB',
        () {
      final largeDto = _DtoWithToJson('x' * (threshold + 4096), 'top-secret');
      final options = RequestOptions(
        path: '/large',
        data: largeDto,
        headers: {
          'Content-Type': 'application/json',
          'Content-Length': '${threshold + 5000}',
        },
      );

      final result = BoyaDioNormalizer.normalizeRequestBody(
        options,
        redactor: redactor,
        isolateThresholdBytes: threshold,
        maxBodyBytes: maxBody,
        jsonCeilingBytes: jsonCeiling,
      );

      expect(result, isA<NormalizedPendingCompute>());
      final pending = result as NormalizedPendingCompute;
      expect(pending.contentType, 'application/json');
      expect(pending.originalByteLength, threshold + 5000);
      expect(pending.sendableData, isA<Map<String, dynamic>>());
      final sendableMap = pending.sendableData! as Map<String, dynamic>;
      expect(sendableMap['token'], 'top-secret');
    });

    test('reads request content-type case-insensitively and preserves empty',
        () {
      final listHeader = RequestOptions(
        path: '/list-ct',
        data: {'password': 'pw'},
        headers: {
          'CONTENT-TYPE': ['application/json; charset=utf-8'],
        },
      );
      final result = BoyaDioNormalizer.normalizeRequestBody(
        listHeader,
        redactor: redactor,
        isolateThresholdBytes: threshold,
        maxBodyBytes: maxBody,
        jsonCeilingBytes: jsonCeiling,
      );
      final payload = (result as NormalizedImmediate).payload;
      expect(payload.status, BoyaBodyStatus.captured);
      expect(payload.contentType, 'application/json; charset=utf-8');
      expect(payload.data, {'password': BoyaConstants.redactedValue});
    });

    test('handles deeply nested objects using maxDepth marker without throwing',
        () {
      Map<String, dynamic> node = {'token': 'deep-secret'};
      for (var i = 0; i < BoyaConstants.maxRedactionDepth + 5; i++) {
        node = {'nested': node};
      }
      final result = BoyaDioNormalizer.normalizeRequestBody(
        RequestOptions(path: '/deep', data: node),
        redactor: redactor,
        isolateThresholdBytes: threshold,
        maxBodyBytes: maxBody,
        jsonCeilingBytes: jsonCeiling,
      );
      expect(result, isA<NormalizedImmediate>());
      final payload = (result as NormalizedImmediate).payload;
      expect(payload.status, BoyaBodyStatus.captured);
      expect(payload.data.toString(),
          contains(BoyaConstants.maxDepthRedactedValue));
      expect(payload.data.toString(), isNot(contains('deep-secret')));
    });

    test('decodes text bytes request body and handles large FormData pending',
        () {
      final jsonBytes = utf8.encode('{"secret":"abc"}');
      final textBytesResult = BoyaDioNormalizer.normalizeRequestBody(
        RequestOptions(
          path: '/bytes-json',
          data: Uint8List.fromList(jsonBytes),
          headers: {Headers.contentTypeHeader: 'application/json'},
        ),
        redactor: redactor,
        isolateThresholdBytes: threshold,
        maxBodyBytes: maxBody,
        jsonCeilingBytes: jsonCeiling,
      );
      final textPayload = (textBytesResult as NormalizedImmediate).payload;
      expect(textPayload.status, BoyaBodyStatus.captured);
      expect(textPayload.data, {'secret': BoyaConstants.redactedValue});

      final largeForm = FormData()
        ..fields.add(MapEntry('blob', 'a' * (threshold + 1024)));
      final formResult = BoyaDioNormalizer.normalizeRequestBody(
        RequestOptions(
          path: '/big-form',
          data: largeForm,
          contentType: Headers.multipartFormDataContentType,
        ),
        redactor: redactor,
        isolateThresholdBytes: threshold,
        maxBodyBytes: maxBody,
        jsonCeilingBytes: jsonCeiling,
      );
      expect(formResult, isA<NormalizedPendingCompute>());
    });
  });

  group('BoyaDioNormalizer.normalizeResponseBody', () {
    test('always bypasses ResponseType.stream without subscribing', () {
      var listened = false;
      final stream = StreamController<Uint8List>.broadcast(
        onListen: () => listened = true,
      );
      addTearDown(stream.close);

      final result = BoyaDioNormalizer.normalizeResponseBody(
        data: ResponseBody(stream.stream, 200),
        responseType: ResponseType.stream,
        headers: Headers.fromMap({
          Headers.contentTypeHeader: ['text/event-stream'],
          Headers.contentLengthHeader: ['512'],
        }),
        redactor: redactor,
        isolateThresholdBytes: threshold,
        maxBodyBytes: maxBody,
        jsonCeilingBytes: jsonCeiling,
      );

      expect(listened, isFalse);
      final payload = (result as NormalizedImmediate).payload;
      expect(payload.status, BoyaBodyStatus.skippedBinary);
      expect(payload.contentType, 'text/event-stream');
      expect(payload.originalByteLength, 512);
    });

    test('ResponseType.bytes skips image/png and decodes application/json', () {
      final pngResult = BoyaDioNormalizer.normalizeResponseBody(
        data: Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]),
        responseType: ResponseType.bytes,
        headers: Headers.fromMap({
          Headers.contentTypeHeader: ['image/png'],
        }),
        redactor: redactor,
        isolateThresholdBytes: threshold,
        maxBodyBytes: maxBody,
        jsonCeilingBytes: jsonCeiling,
      );
      final pngPayload = (pngResult as NormalizedImmediate).payload;
      expect(pngPayload.status, BoyaBodyStatus.skippedBinary);
      expect(pngPayload.originalByteLength, 4);

      final jsonBytes = utf8.encode('{"access_token":"xyz","ok":true}');
      final jsonResult = BoyaDioNormalizer.normalizeResponseBody(
        data: Uint8List.fromList(jsonBytes),
        responseType: ResponseType.bytes,
        headers: Headers.fromMap({
          Headers.contentTypeHeader: ['application/json; charset=utf-8'],
        }),
        redactor: redactor,
        isolateThresholdBytes: threshold,
        maxBodyBytes: maxBody,
        jsonCeilingBytes: jsonCeiling,
      );
      final jsonPayload = (jsonResult as NormalizedImmediate).payload;
      expect(jsonPayload.status, BoyaBodyStatus.captured);
      expect(jsonPayload.data, {
        'access_token': BoyaConstants.redactedValue,
        'ok': true,
      });
    });

    test('json/plain bypasses binary denylist and captures empty Content-Type',
        () {
      for (final mime in [
        'application/pdf',
        'video/mp4',
        'text/event-stream',
        'application/octet-stream',
      ]) {
        final result = BoyaDioNormalizer.normalizeResponseBody(
          data: 'ignored',
          responseType: ResponseType.plain,
          headers: Headers.fromMap({
            Headers.contentTypeHeader: [mime],
          }),
          redactor: redactor,
          isolateThresholdBytes: threshold,
          maxBodyBytes: maxBody,
          jsonCeilingBytes: jsonCeiling,
        );
        expect(
          (result as NormalizedImmediate).payload.status,
          BoyaBodyStatus.skippedBinary,
          reason: mime,
        );
      }

      final emptyCtResult = BoyaDioNormalizer.normalizeResponseBody(
        data: '{"secret":"hide-me"}',
        responseType: ResponseType.json,
        headers: Headers(),
        redactor: redactor,
        isolateThresholdBytes: threshold,
        maxBodyBytes: maxBody,
        jsonCeilingBytes: jsonCeiling,
      );
      final payload = (emptyCtResult as NormalizedImmediate).payload;
      expect(payload.status, BoyaBodyStatus.captured);
      expect(payload.data, {'secret': BoyaConstants.redactedValue});
    });

    test('returns NormalizedPendingCompute for large json/text/bytes response',
        () {
      final largeString = jsonEncode({
        'token': 'super-secret',
        'items': List<String>.filled(2000, 'value-padding-1234567890'),
      });
      final result = BoyaDioNormalizer.normalizeResponseBody(
        data: largeString,
        responseType: ResponseType.json,
        headers: Headers.fromMap({
          Headers.contentTypeHeader: ['application/json'],
          Headers.contentLengthHeader: ['${largeString.length}'],
        }),
        redactor: redactor,
        isolateThresholdBytes: threshold,
        maxBodyBytes: maxBody,
        jsonCeilingBytes: jsonCeiling,
      );

      expect(result, isA<NormalizedPendingCompute>());
      final pending = result as NormalizedPendingCompute;
      expect(pending.sendableData, largeString);
      expect(pending.contentType, 'application/json');
      expect(pending.originalByteLength, largeString.length);

      final largeBytes = utf8.encode(largeString);
      final bytesResult = BoyaDioNormalizer.normalizeResponseBody(
        data: largeBytes,
        responseType: ResponseType.bytes,
        headers: Headers.fromMap({
          Headers.contentTypeHeader: ['application/json'],
        }),
        redactor: redactor,
        isolateThresholdBytes: threshold,
        maxBodyBytes: maxBody,
        jsonCeilingBytes: jsonCeiling,
      );
      expect(bytesResult, isA<NormalizedPendingCompute>());
      final pendingBytes = bytesResult as NormalizedPendingCompute;
      expect(pendingBytes.sendableData, isA<Uint8List>());
      expect(pendingBytes.decodeBytesAsUtf8, isTrue);
      expect(pendingBytes.originalByteLength, largeBytes.length);
    });

    test('handles duplicate and empty response Content-Type/Length headers',
        () {
      final duplicateResult = BoyaDioNormalizer.normalizeResponseBody(
        data: '{"secret":"pw"}',
        responseType: ResponseType.json,
        headers: Headers.fromMap({
          Headers.contentTypeHeader: ['application/json', 'text/plain'],
          Headers.contentLengthHeader: ['15', '15'],
        }),
        redactor: redactor,
        isolateThresholdBytes: threshold,
        maxBodyBytes: maxBody,
        jsonCeilingBytes: jsonCeiling,
      );
      final dupPayload = (duplicateResult as NormalizedImmediate).payload;
      expect(dupPayload.status, BoyaBodyStatus.captured);
      expect(dupPayload.contentType, 'application/json');
      expect(dupPayload.data, {'secret': BoyaConstants.redactedValue});

      final emptyListResult = BoyaDioNormalizer.normalizeResponseBody(
        data: '{"ok":true}',
        responseType: ResponseType.json,
        headers: Headers.fromMap({
          Headers.contentTypeHeader: <String>[],
          Headers.contentLengthHeader: <String>[],
        }),
        redactor: redactor,
        isolateThresholdBytes: threshold,
        maxBodyBytes: maxBody,
        jsonCeilingBytes: jsonCeiling,
      );
      final emptyPayload = (emptyListResult as NormalizedImmediate).payload;
      expect(emptyPayload.status, BoyaBodyStatus.captured);
      expect(emptyPayload.contentType, isNull);
    });

    test('redacts and caps errorReason when toJson throws sensitive error', () {
      final leaking = _SecretThrowingToJson(
        'bad token=super-secret-value ${'z' * 40000}',
      );
      final result = BoyaDioNormalizer.normalizeRequestBody(
        RequestOptions(path: '/leak', data: leaking),
        redactor: redactor,
        isolateThresholdBytes: threshold,
        maxBodyBytes: maxBody,
        jsonCeilingBytes: jsonCeiling,
        maxErrorReasonBytes: BoyaConstants.maxNonHttpTextBytes,
      );
      final payload = (result as NormalizedImmediate).payload;
      expect(payload.status, BoyaBodyStatus.failed);
      expect(payload.errorReason, isNotNull);
      expect(payload.errorReason, isNot(contains('super-secret-value')));
      expect(payload.errorReason, contains(BoyaConstants.redactedValue));
      expect(
        utf8ByteLength(payload.errorReason!),
        lessThanOrEqualTo(BoyaConstants.maxNonHttpTextBytes),
      );
    });

    test(
        'large FormData defers redaction without invoking valueTransform twice',
        () {
      var transformCalls = 0;
      final countingRedactor = BoyaRedactor(
        BoyaRedactionConfig(
          valueTransform: (key, value) {
            transformCalls++;
            return 'masked:$value';
          },
        ),
      );
      final largeForm = FormData()
        ..fields.addAll([
          const MapEntry('password', 'raw-pass'),
          MapEntry('blob', 'a' * (threshold + 1024)),
        ]);

      final result = BoyaDioNormalizer.normalizeRequestBody(
        RequestOptions(
          path: '/big-form-once',
          data: largeForm,
          contentType: Headers.multipartFormDataContentType,
        ),
        redactor: countingRedactor,
        isolateThresholdBytes: threshold,
        maxBodyBytes: maxBody,
        jsonCeilingBytes: jsonCeiling,
      );

      expect(result, isA<NormalizedPendingCompute>());
      expect(transformCalls, 0);
      final pending = result as NormalizedPendingCompute;
      final processed = countingRedactor.redactBody(
        pending.sendableData,
        contentType: pending.contentType,
        maxBodyBytes: maxBody,
        jsonCeilingBytes: jsonCeiling,
      );
      expect(transformCalls, 1);
      final fields = (processed.data as Map<String, dynamic>)['fields']
          as Map<String, dynamic>;
      expect(fields['password'], 'masked:raw-pass');
    });
  });
}

class _SecretThrowingToJson {
  _SecretThrowingToJson(this.message);

  final String message;

  Map<String, dynamic> toJson() => throw FormatException(message);
}
