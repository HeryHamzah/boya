import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:boya_core/boya_core.dart';
import 'package:boya_dio/boya_dio.dart';
import 'package:boya_dio/src/boya_dio_interceptor.dart'
    show createBoyaDioInterceptorForTesting;
import 'package:dio/dio.dart';
import 'package:test/test.dart';

typedef _AdapterHandler = Future<ResponseBody> Function(
  RequestOptions options,
  Stream<Uint8List>? requestStream,
  Future<void>? cancelFuture,
);

class _MockAdapter implements HttpClientAdapter {
  _MockAdapter(this._handler);

  final _AdapterHandler _handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return _handler(options, requestStream, cancelFuture);
  }

  @override
  void close({bool force = false}) {}
}

class _CapturingResponseHandler extends ResponseInterceptorHandler {
  Response<dynamic>? captured;

  @override
  void next(Response<dynamic> response) {
    captured = response;
  }
}

class _CapturingErrorHandler extends ErrorInterceptorHandler {
  DioException? captured;

  @override
  void next(DioException err) {
    captured = err;
  }
}

class _CapturingRequestHandler extends RequestInterceptorHandler {
  RequestOptions? captured;

  @override
  void next(RequestOptions requestOptions) {
    captured = requestOptions;
  }
}

ResponseBody _jsonBody(
  Object data, {
  int statusCode = 200,
  Map<String, List<String>>? headers,
}) {
  return ResponseBody.fromString(
    jsonEncode(data),
    statusCode,
    headers: {
      Headers.contentTypeHeader: ['application/json'],
      ...?headers,
    },
  );
}

void main() {
  tearDown(Boya.reset);

  test('is inert when controller is disabled and leaves extra untouched',
      () async {
    final controller = BoyaController.create(
      config: const BoyaConfig(enabled: false),
    );
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
    dio.httpClientAdapter = _MockAdapter(
      (options, _, __) async => _jsonBody({'ok': true}),
    );
    dio.interceptors.add(BoyaDioInterceptor(controller: controller));

    final options = RequestOptions(
      baseUrl: 'https://api.example.com',
      path: '/ping',
    );
    final response = await dio.fetch<Map<String, dynamic>>(options);

    expect(response.statusCode, 200);
    expect(controller.storage.getAll(), isEmpty);
    expect(options.extra.containsKey('_boya_id'), isFalse);
  });

  test('resolves Boya.instance lazily across Boya.init and Boya.reset',
      () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
    dio.httpClientAdapter = _MockAdapter(
      (options, _, __) async => _jsonBody({'ok': true}),
    );
    dio.interceptors.add(BoyaDioInterceptor());

    await dio.get<Map<String, dynamic>>('/before-init');
    expect(Boya.instance.storage.getAll(), isEmpty);

    final active = Boya.init(config: const BoyaConfig(enabled: true));
    await dio.get<Map<String, dynamic>>('/after-init');
    expect(active.storage.getAll(), hasLength(1));

    Boya.reset();
    await dio.get<Map<String, dynamic>>('/after-reset');
    expect(Boya.instance.isEnabled, isFalse);
  });

  test('retry sharing same RequestOptions creates two distinct events',
      () async {
    final controller = BoyaController.create(
      config: const BoyaConfig(enabled: true),
    );
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
    var attempts = 0;

    dio.httpClientAdapter = _MockAdapter((options, _, __) async {
      attempts++;
      if (attempts == 1) {
        return _jsonBody({'error': 'expired'}, statusCode: 401);
      }
      return _jsonBody({'ok': true}, statusCode: 200);
    });

    dio.interceptors.add(BoyaDioInterceptor(controller: controller));
    dio.interceptors.add(
      InterceptorsWrapper(
        onError: (err, handler) async {
          if (err.response?.statusCode == 401) {
            err.requestOptions.headers['Authorization'] = 'Bearer refreshed';
            final retried = await dio.fetch<dynamic>(err.requestOptions);
            return handler.resolve(retried);
          }
          handler.next(err);
        },
      ),
    );

    final sharedOptions = RequestOptions(
      baseUrl: 'https://api.example.com',
      path: '/secure',
      headers: {'Authorization': 'Bearer old-token'},
    );
    final response = await dio.fetch<dynamic>(sharedOptions);

    expect(response.statusCode, 200);
    final events =
        controller.storage.getAll().whereType<HttpBoyaEvent>().toList();
    expect(events, hasLength(2));
    expect(events[0].id, isNot(equals(events[1].id)));
    expect(events[0].statusCode, 401);
    expect(events[0].level, BoyaEventLevel.error);
    expect(
      events[0].requestHeaders['Authorization'],
      BoyaConstants.redactedValue,
    );
    expect(events[0].durationMs, isNotNull);
    expect(events[1].statusCode, 200);
    expect(events[1].level, BoyaEventLevel.info);
    expect(events[1].durationMs, isNotNull);
    expect(sharedOptions.extra.keys, ['_boya_id']);
    expect(sharedOptions.extra['_boya_id'], isA<String>());
  });

  test('falls back to timestamp delta when RequestOptions is cloned', () {
    final controller = BoyaController.create(
      config: const BoyaConfig(enabled: true),
    );
    final interceptor = BoyaDioInterceptor(controller: controller);
    final original = RequestOptions(
      baseUrl: 'https://api.example.com',
      path: '/cloned',
    );
    final reqHandler = _CapturingRequestHandler();
    interceptor.onRequest(original, reqHandler);

    // Clone without sharing object identity (so Expando has no entry).
    final cloned = original.copyWith();
    expect(identical(cloned, original), isFalse);
    expect(cloned.extra['_boya_id'], original.extra['_boya_id']);

    final respHandler = _CapturingResponseHandler();
    interceptor.onResponse(
      Response<dynamic>(
        requestOptions: cloned,
        statusCode: 200,
        data: {'ok': true},
      ),
      respHandler,
    );

    final event = controller.storage.getAll().single as HttpBoyaEvent;
    expect(event.isCompleted, isTrue);
    expect(event.durationMs, isNotNull);
    expect(event.durationMs!, greaterThanOrEqualTo(0));
  });

  test('handles orphan onResponse and onError with null durationMs', () {
    final controller = BoyaController.create(
      config: const BoyaConfig(enabled: true),
    );
    final interceptor = BoyaDioInterceptor(controller: controller);

    final respOptions = RequestOptions(
      baseUrl: 'https://api.example.com',
      path: '/orphan-ok',
      headers: {'x-api-key': 'secret-1'},
    );
    interceptor.onResponse(
      Response<dynamic>(
        requestOptions: respOptions,
        statusCode: 201,
        data: {'created': true},
      ),
      _CapturingResponseHandler(),
    );

    final errOptions = RequestOptions(
      baseUrl: 'https://api.example.com',
      path: '/orphan-err',
      headers: {'authorization': 'Bearer secret-2'},
    );
    interceptor.onError(
      DioException(
        requestOptions: errOptions,
        type: DioExceptionType.connectionTimeout,
        message: 'timed out with password=abc',
      ),
      _CapturingErrorHandler(),
    );

    final events =
        controller.storage.getAll().whereType<HttpBoyaEvent>().toList();
    expect(events, hasLength(2));

    expect(events[0].isCompleted, isTrue);
    expect(events[0].statusCode, 201);
    expect(events[0].durationMs, isNull);
    expect(events[0].level, BoyaEventLevel.info);
    expect(events[0].requestHeaders['x-api-key'], BoyaConstants.redactedValue);

    expect(events[1].isCompleted, isTrue);
    expect(events[1].statusCode, isNull);
    expect(events[1].durationMs, isNull);
    expect(events[1].level, BoyaEventLevel.error);
    expect(
      events[1].requestHeaders['authorization'],
      BoyaConstants.redactedValue,
    );
    expect(events[1].errorMessage, isNot(contains('abc')));
  });

  test('re-redacts requestHeaders mutated after onRequest', () {
    final controller = BoyaController.create(
      config: const BoyaConfig(enabled: true),
    );
    final interceptor = BoyaDioInterceptor(controller: controller);
    final options = RequestOptions(
      baseUrl: 'https://api.example.com',
      path: '/mutated',
    );
    interceptor.onRequest(options, _CapturingRequestHandler());

    options.headers['X-API-KEY'] = 'injected-after-request';
    interceptor.onResponse(
      Response<dynamic>(
        requestOptions: options,
        statusCode: 200,
        data: {'ok': true},
      ),
      _CapturingResponseHandler(),
    );

    final event = controller.storage.getAll().single as HttpBoyaEvent;
    expect(event.requestHeaders['X-API-KEY'], BoyaConstants.redactedValue);
  });

  test('maps HTTP status codes to info, warning, and error levels', () {
    final controller = BoyaController.create(
      config: const BoyaConfig(enabled: true),
    );
    final interceptor = BoyaDioInterceptor(controller: controller);

    for (final code in [200, 302, 404, 503]) {
      final options = RequestOptions(
        baseUrl: 'https://api.example.com',
        path: '/status/$code',
      );
      interceptor.onRequest(options, _CapturingRequestHandler());
      interceptor.onResponse(
        Response<dynamic>(requestOptions: options, statusCode: code),
        _CapturingResponseHandler(),
      );
    }

    final events =
        controller.storage.getAll().whereType<HttpBoyaEvent>().toList();
    expect(events.map((e) => e.level).toList(), [
      BoyaEventLevel.info,
      BoyaEventLevel.info,
      BoyaEventLevel.warning,
      BoyaEventLevel.error,
    ]);
  });

  test('late onRequest pending patch does not clobber completed response',
      () async {
    final controller = BoyaController.create(
      config: const BoyaConfig(enabled: true),
    );
    final requestCompleter = Completer<BoyaPayload>();
    final interceptor = createBoyaDioInterceptorForTesting(
      controller: controller,
      processBody: ({
        required Object? rawBody,
        String? contentType,
        required BoyaRedactionConfig redactionConfig,
        required int maxBodyBytes,
        required int jsonCeilingBytes,
      }) {
        return requestCompleter.future;
      },
    );

    final largeRequestBody = jsonEncode({
      'password': 'ultra-secret-password',
      'pad': 'x' * (BoyaConstants.isolateThresholdBytes + 2048),
    });
    final options = RequestOptions(
      baseUrl: 'https://api.example.com',
      path: '/upload-json',
      method: 'POST',
      data: largeRequestBody,
      headers: {Headers.contentTypeHeader: 'application/json'},
    );

    interceptor.onRequest(options, _CapturingRequestHandler());
    final initial = controller.storage.getAll().single as HttpBoyaEvent;
    expect(initial.isCompleted, isFalse);
    expect(initial.requestBody?.status, BoyaBodyStatus.pending);

    // Response completes BEFORE the slow onRequest compute resolves.
    interceptor.onResponse(
      Response<dynamic>(
        requestOptions: options,
        statusCode: 200,
        data: {'saved': true},
      ),
      _CapturingResponseHandler(),
    );

    final mid = controller.storage.getAll().single as HttpBoyaEvent;
    expect(mid.isCompleted, isTrue);
    expect(mid.statusCode, 200);
    expect(mid.durationMs, isNotNull);
    expect(mid.requestBody?.status, BoyaBodyStatus.pending);
    expect(mid.responseBody?.status, BoyaBodyStatus.captured);

    // Now finish the slow onRequest compute.
    final redacted = await BoyaCompute.processBody(
      rawBody: largeRequestBody,
      contentType: 'application/json',
    );
    requestCompleter.complete(redacted);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    final finalEvent = controller.storage.getAll().single as HttpBoyaEvent;
    expect(finalEvent.isCompleted, isTrue);
    expect(finalEvent.statusCode, 200);
    expect(finalEvent.durationMs, mid.durationMs);
    expect(finalEvent.responseBody?.status, BoyaBodyStatus.captured);
    expect(finalEvent.responseBody?.data, {'saved': true});
    expect(finalEvent.requestBody?.status, BoyaBodyStatus.captured);
    final reqMap = finalEvent.requestBody!.data as Map<String, dynamic>;
    expect(reqMap['password'], BoyaConstants.redactedValue);
  });

  test('symmetric pending shell on large onResponse and onError bodies',
      () async {
    final controller = BoyaController.create(
      config: const BoyaConfig(enabled: true),
    );
    final responseCompleter = Completer<BoyaPayload>();
    final errorCompleter = Completer<BoyaPayload>();
    var callCount = 0;

    final interceptor = createBoyaDioInterceptorForTesting(
      controller: controller,
      processBody: ({
        required Object? rawBody,
        String? contentType,
        required BoyaRedactionConfig redactionConfig,
        required int maxBodyBytes,
        required int jsonCeilingBytes,
      }) {
        callCount++;
        return callCount == 1
            ? responseCompleter.future
            : errorCompleter.future;
      },
    );

    final largeBody = jsonEncode({
      'token': 'secret-body-token',
      'pad': 'y' * (BoyaConstants.isolateThresholdBytes + 2048),
    });

    // Large onResponse (> 50 KiB)
    final okOptions = RequestOptions(
      baseUrl: 'https://api.example.com',
      path: '/big-ok',
    );
    interceptor.onRequest(okOptions, _CapturingRequestHandler());
    interceptor.onResponse(
      Response<dynamic>(
        requestOptions: okOptions,
        statusCode: 200,
        data: largeBody,
        headers: Headers.fromMap({
          Headers.contentTypeHeader: ['application/json'],
        }),
      ),
      _CapturingResponseHandler(),
    );

    final okShell = controller.storage
        .getById(okOptions.extra['_boya_id'] as String) as HttpBoyaEvent;
    expect(okShell.isCompleted, isTrue);
    expect(okShell.statusCode, 200);
    expect(okShell.durationMs, isNotNull);
    expect(okShell.responseBody?.status, BoyaBodyStatus.pending);

    responseCompleter.complete(
      await BoyaCompute.processBody(
        rawBody: largeBody,
        contentType: 'application/json',
      ),
    );
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    final okFinal = controller.storage
        .getById(okOptions.extra['_boya_id'] as String) as HttpBoyaEvent;
    expect(okFinal.responseBody?.status, BoyaBodyStatus.captured);
    expect(
      (okFinal.responseBody!.data as Map<String, dynamic>)['token'],
      BoyaConstants.redactedValue,
    );

    // Large onError (> 50 KiB)
    final errOptions = RequestOptions(
      baseUrl: 'https://api.example.com',
      path: '/big-err',
    );
    interceptor.onRequest(errOptions, _CapturingRequestHandler());
    interceptor.onError(
      DioException(
        requestOptions: errOptions,
        type: DioExceptionType.badResponse,
        message: 'server error',
        response: Response<dynamic>(
          requestOptions: errOptions,
          statusCode: 500,
          data: largeBody,
          headers: Headers.fromMap({
            Headers.contentTypeHeader: ['application/json'],
          }),
        ),
      ),
      _CapturingErrorHandler(),
    );

    final errShell = controller.storage
        .getById(errOptions.extra['_boya_id'] as String) as HttpBoyaEvent;
    expect(errShell.isCompleted, isTrue);
    expect(errShell.statusCode, 500);
    expect(errShell.level, BoyaEventLevel.error);
    expect(errShell.durationMs, isNotNull);
    expect(errShell.responseBody?.status, BoyaBodyStatus.pending);

    errorCompleter.completeError(StateError('isolate crash'));
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    final errFinal = controller.storage
        .getById(errOptions.extra['_boya_id'] as String) as HttpBoyaEvent;
    expect(errFinal.isCompleted, isTrue);
    expect(errFinal.statusCode, 500);
    expect(errFinal.responseBody?.status, BoyaBodyStatus.failed);
    expect(errFinal.responseBody?.errorReason, contains('isolate crash'));
  });

  test('redacts and caps errorReason when async compute throws sensitive error',
      () async {
    final controller = BoyaController.create(
      config: const BoyaConfig(enabled: true, maxNonHttpTextBytes: 128),
    );
    final failingCompleter = Completer<BoyaPayload>();
    final interceptor = createBoyaDioInterceptorForTesting(
      controller: controller,
      processBody: ({
        required Object? rawBody,
        String? contentType,
        required BoyaRedactionConfig redactionConfig,
        required int maxBodyBytes,
        required int jsonCeilingBytes,
      }) =>
          failingCompleter.future,
    );

    final options = RequestOptions(
      baseUrl: 'https://api.example.com',
      path: '/big-fail',
      method: 'POST',
      data: 'x' * (BoyaConstants.isolateThresholdBytes + 1024),
    );
    interceptor.onRequest(options, _CapturingRequestHandler());

    failingCompleter.completeError(
      StateError('boom password=secret-pass ${'a' * 500}'),
    );
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);

    final event = controller.storage
        .getById(options.extra['_boya_id'] as String) as HttpBoyaEvent;
    expect(event.requestBody?.status, BoyaBodyStatus.failed);
    expect(event.requestBody?.errorReason, isNot(contains('secret-pass')));
    expect(
        event.requestBody?.errorReason, contains(BoyaConstants.redactedValue));
    expect(
      utf8ByteLength(event.requestBody!.errorReason!),
      lessThanOrEqualTo(128),
    );
  });

  test('decodes and redacts large ResponseType.bytes JSON off main thread',
      () async {
    final controller = BoyaController.create(
      config: const BoyaConfig(enabled: true),
    );
    final interceptor = BoyaDioInterceptor(controller: controller);
    final largeJsonBytes = utf8.encode(
      jsonEncode({
        'access_token': 'bytes-secret-token',
        'pad': 'p' * (BoyaConstants.isolateThresholdBytes + 2048),
      }),
    );

    final options = RequestOptions(
      baseUrl: 'https://api.example.com',
      path: '/bytes-large',
      responseType: ResponseType.bytes,
    );
    interceptor.onRequest(options, _CapturingRequestHandler());
    interceptor.onResponse(
      Response<dynamic>(
        requestOptions: options,
        statusCode: 200,
        data: largeJsonBytes,
        headers: Headers.fromMap({
          Headers.contentTypeHeader: ['application/json; charset=utf-8'],
        }),
      ),
      _CapturingResponseHandler(),
    );

    final shell = controller.storage
        .getById(options.extra['_boya_id'] as String) as HttpBoyaEvent;
    expect(shell.isCompleted, isTrue);
    expect(shell.responseBody?.status, BoyaBodyStatus.pending);

    // Wait for isolate compute to complete.
    HttpBoyaEvent resolved = shell;
    for (var i = 0;
        i < 100 && resolved.responseBody?.status == BoyaBodyStatus.pending;
        i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      resolved = controller.storage.getById(options.extra['_boya_id'] as String)
          as HttpBoyaEvent;
    }

    expect(resolved.responseBody?.status, BoyaBodyStatus.captured);
    final data = resolved.responseBody!.data as Map<String, dynamic>;
    expect(data['access_token'], BoyaConstants.redactedValue);
    expect(resolved.responseBody!.originalByteLength, largeJsonBytes.length);
  });

  test('bypasses ResponseType.stream and image/png without reading streams',
      () async {
    final controller = BoyaController.create(
      config: const BoyaConfig(enabled: true),
    );
    final streamController = StreamController<Uint8List>.broadcast();
    addTearDown(streamController.close);

    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.com'));
    dio.httpClientAdapter = _MockAdapter((options, _, __) async {
      if (options.path == '/sse') {
        return ResponseBody(
          streamController.stream,
          200,
          headers: {
            Headers.contentTypeHeader: ['text/event-stream'],
          },
        );
      }
      return ResponseBody.fromBytes(
        [0x89, 0x50, 0x4E, 0x47],
        200,
        headers: {
          Headers.contentTypeHeader: ['image/png'],
        },
      );
    });
    dio.interceptors.add(BoyaDioInterceptor(controller: controller));

    final sseResponse = await dio.get<ResponseBody>(
      '/sse',
      options: Options(responseType: ResponseType.stream),
    );
    // Proves BoyaDioInterceptor did not consume the single-subscription stream
    // returned by Dio (Dio's handleResponseStream wraps the adapter stream).
    final sub = sseResponse.data!.stream.listen((_) {});
    await sub.cancel();

    await dio.get<List<int>>(
      '/img',
      options: Options(responseType: ResponseType.bytes),
    );

    // Directly verify BoyaDioInterceptor never subscribes to ResponseBody.stream.
    var directListened = false;
    final directStream = StreamController<Uint8List>.broadcast(
      onListen: () => directListened = true,
    );
    addTearDown(directStream.close);
    BoyaDioInterceptor(controller: controller).onResponse(
      Response<dynamic>(
        requestOptions: RequestOptions(
          baseUrl: 'https://api.example.com',
          path: '/sse-direct',
          responseType: ResponseType.stream,
        ),
        statusCode: 200,
        data: ResponseBody(
          directStream.stream,
          200,
          headers: {
            Headers.contentTypeHeader: ['text/event-stream'],
          },
        ),
        headers: Headers.fromMap({
          Headers.contentTypeHeader: ['text/event-stream'],
        }),
      ),
      _CapturingResponseHandler(),
    );

    expect(directListened, isFalse);
    final events =
        controller.storage.getAll().whereType<HttpBoyaEvent>().toList();
    expect(events, hasLength(3));
    expect(events[0].responseBody?.status, BoyaBodyStatus.skippedBinary);
    expect(events[1].responseBody?.status, BoyaBodyStatus.skippedBinary);
    expect(events[2].responseBody?.status, BoyaBodyStatus.skippedBinary);
  });

  test('does not resurrect evicted event when onResponse arrives later', () {
    final controller = BoyaController.create(
      config: const BoyaConfig(enabled: true, maxCapacity: 1),
    );
    final interceptor = BoyaDioInterceptor(controller: controller);

    final firstOptions = RequestOptions(
      baseUrl: 'https://api.example.com',
      path: '/first',
    );
    interceptor.onRequest(firstOptions, _CapturingRequestHandler());

    final secondOptions = RequestOptions(
      baseUrl: 'https://api.example.com',
      path: '/second',
    );
    interceptor.onRequest(secondOptions, _CapturingRequestHandler());

    // First event has been evicted by maxCapacity: 1.
    interceptor.onResponse(
      Response<dynamic>(
        requestOptions: firstOptions,
        statusCode: 200,
        data: {'stale': true},
      ),
      _CapturingResponseHandler(),
    );

    final events =
        controller.storage.getAll().whereType<HttpBoyaEvent>().toList();
    expect(events, hasLength(1));
    expect(events.single.url.path, '/second');
  });
}
