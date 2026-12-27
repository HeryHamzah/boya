import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:boya_core/boya_core.dart';
import 'package:boya_dio/boya_dio.dart';
import 'package:dio/dio.dart';

/// Offline-safe mock [Dio] client demonstrating Boya HTTP capture scenarios.
///
/// Uses an in-memory [HttpClientAdapter] with zero network calls or `dart:io`
/// imports so every scenario runs identically on mobile simulators, desktop,
/// and Chrome (Web).
final class DemoApi {
  /// Creates a demo API client with [BoyaDioInterceptor] registered last.
  ///
  /// [slowDelay] defaults to `2200ms` so slow requests exceed Boya's default
  /// `2s` threshold during manual testing.
  DemoApi({
    this.slowDelay = const Duration(milliseconds: 2200),
    BoyaController? controller,
  }) : dio = Dio(
          BaseOptions(
            baseUrl: 'https://api.boya.dev',
            connectTimeout: const Duration(seconds: 5),
            receiveTimeout: const Duration(seconds: 10),
          ),
        ) {
    dio.httpClientAdapter = _DemoMockHttpClientAdapter(
      slowDelay: slowDelay,
      largeJsonProvider: _getLargeJsonPayload,
    );

    // Register auth/header interceptors before BoyaDioInterceptor so Boya
    // captures the finalized outgoing headers.
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          options.headers.putIfAbsent(
            'Authorization',
            () => 'Bearer demo-interceptor-token',
          );
          options.headers.putIfAbsent('X-Demo-Client', () => 'boya_example');
          handler.next(options);
        },
      ),
    );
    dio.interceptors.add(BoyaDioInterceptor(controller: controller));
  }

  /// Configured [Dio] instance backed by an offline mock adapter.
  final Dio dio;

  /// Delay applied to the slow-request demo endpoint.
  final Duration slowDelay;

  String? _cachedLargeJson;

  String _getLargeJsonPayload() {
    return _cachedLargeJson ??= buildLargeJsonPayload();
  }

  /// Builds a valid JSON string at or above [targetMinBytes] containing nested
  /// sensitive keys (`access_token`, `refresh_token`, and `password`).
  static String buildLargeJsonPayload({int targetMinBytes = 500 * 1024}) {
    final items = <Map<String, Object?>>[];
    const padding =
        'Boya offline catalog entry used to verify isolate redaction and lazy '
        'tree rendering without blocking frames across mobile and web targets.';
    var estimatedBytes = 64;
    var index = 0;

    while (estimatedBytes < targetMinBytes) {
      final entry = <String, Object?>{
        'id': index,
        'sku': 'BOYA-${index.toString().padLeft(5, '0')}',
        'name': 'Demo Item $index',
        'price': 9.99 + (index % 50),
        'inStock': index.isEven,
        'description': padding,
        'auth': <String, Object?>{
          'access_token': 'large-nested-access-token-$index',
          'refresh_token': 'large-nested-refresh-token-$index',
          'password': 'large-nested-password-$index',
          'scope': 'read:catalog',
        },
      };
      items.add(entry);
      estimatedBytes += 410;
      index++;
    }

    var encoded = jsonEncode(<String, Object?>{
      'meta': <String, Object?>{
        'generatedAt': '2026-12-27T00:00:00Z',
        'itemCount': items.length,
        'password': 'root-level-secret-password',
      },
      'items': items,
    });

    if (utf8ByteLength(encoded) < targetMinBytes) {
      final deficit = targetMinBytes - utf8ByteLength(encoded) + 64;
      encoded = jsonEncode(<String, Object?>{
        'meta': <String, Object?>{
          'generatedAt': '2026-12-27T00:00:00Z',
          'itemCount': items.length,
          'password': 'root-level-secret-password',
          'padding': 'x' * deficit,
        },
        'items': items,
      });
    }

    return encoded;
  }

  /// Sends a `GET /v1/users/profile` request returning `200 OK`.
  Future<String> fetchOk() async {
    final response = await dio.get<Map<String, dynamic>>('/v1/users/profile');
    return 'HTTP ${response.statusCode}: ${response.data?['name'] ?? 'OK'}';
  }

  /// Sends a request returning `401`, then retries with a refreshed token to
  /// receive `200 OK` as a distinct Boya HTTP event.
  Future<String> fetchWith401Retry() async {
    try {
      await dio.get<Map<String, dynamic>>(
        '/v1/orders',
        options: Options(
          headers: <String, Object?>{'Authorization': 'Bearer expired-token'},
        ),
      );
      return 'Unexpected 200 on first attempt';
    } on DioException catch (error) {
      if (error.response?.statusCode != 401) {
        rethrow;
      }
      final retryResponse = await dio.get<Map<String, dynamic>>(
        '/v1/orders',
        options: Options(
          headers: <String, Object?>{'Authorization': 'Bearer refreshed-token'},
        ),
      );
      return '401 -> retried -> HTTP ${retryResponse.statusCode}';
    }
  }

  /// Sends a `GET /v1/reports/crash` request returning `500`.
  Future<String> fetchServerError() async {
    try {
      await dio.get<Map<String, dynamic>>('/v1/reports/crash');
      return 'Unexpected success';
    } on DioException catch (error) {
      return 'HTTP ${error.response?.statusCode ?? 'ERR'}: server error captured';
    }
  }

  /// Sends a `GET /v1/analytics/slow` request delayed by [slowDelay].
  Future<String> fetchSlow() async {
    final response = await dio.get<Map<String, dynamic>>('/v1/analytics/slow');
    return 'HTTP ${response.statusCode}: slow request (${slowDelay.inMilliseconds}ms)';
  }

  /// Sends a `GET /v1/catalog/large` request returning a `~500 KB` JSON body.
  Future<String> fetchLargeJson() async {
    final response = await dio.get<String>(
      '/v1/catalog/large',
      options: Options(responseType: ResponseType.plain),
    );
    final sizeKb = (utf8ByteLength(response.data ?? '') / 1024).round();
    return 'HTTP ${response.statusCode}: $sizeKb KB JSON captured';
  }

  /// Sends a `ResponseType.stream` SSE request verifying binary/stream bypass.
  Future<String> fetchStreamBypass() async {
    final response = await dio.get<ResponseBody>(
      '/v1/events/stream',
      options: Options(responseType: ResponseType.stream),
    );
    await response.data?.stream.drain<void>();
    return 'HTTP ${response.statusCode}: SSE stream bypassed';
  }

  /// Sends an `image/png` binary response verifying binary payload bypass.
  Future<String> fetchImageBypass() async {
    final response = await dio.get<List<int>>(
      '/v1/media/avatar.png',
      options: Options(responseType: ResponseType.bytes),
    );
    final byteCount = response.data?.length ?? 0;
    return 'HTTP ${response.statusCode}: image/png bypassed ($byteCount B)';
  }

  /// Uploads a `FormData` payload containing sensitive fields and file metadata.
  Future<String> uploadFormData() async {
    final formData = FormData.fromMap(<String, Object?>{
      'title': 'Profile Avatar',
      'password': 'form-secret-password',
      'api_key': 'form-secret-api-key',
      'file': MultipartFile.fromBytes(
        _samplePngBytes,
        filename: 'avatar.png',
        contentType: DioMediaType('image', 'png'),
      ),
    });
    final response = await dio.post<Map<String, dynamic>>(
      '/v1/upload',
      data: formData,
    );
    return 'HTTP ${response.statusCode}: FormData metadata captured';
  }

  /// Sends a request with sensitive userinfo, query parameters, headers, and body.
  Future<String> fetchSensitiveRequest() async {
    final response = await dio.post<Map<String, dynamic>>(
      'https://alice:hunter2@api.boya.dev/v1/secrets'
      '?access_token=query-secret-token&api_key=query-secret-key&page=2',
      data: <String, Object?>{
        'username': 'alice',
        'password': 'body-secret-password',
        'nested': <String, Object?>{
          'client_secret': 'nested-client-secret',
          'cvv': '999',
        },
      },
      options: Options(
        headers: <String, Object?>{
          'Authorization': 'Bearer header-secret-token',
          'X-Api-Key': 'header-secret-api-key',
          'Cookie': 'session=secret-cookie-value',
        },
      ),
    );
    return 'HTTP ${response.statusCode}: sensitive request redacted';
  }

  /// Closes the underlying [Dio] adapter.
  void close({bool force = false}) {
    dio.close(force: force);
  }
}

final List<int> _samplePngBytes = Uint8List.fromList(const <int>[
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0A,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x63,
  0x00,
  0x01,
  0x00,
  0x00,
  0x05,
  0x00,
  0x01,
  0x0D,
  0x0A,
  0x2D,
  0xB4,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
]);

final class _DemoMockHttpClientAdapter implements HttpClientAdapter {
  _DemoMockHttpClientAdapter({
    required this.slowDelay,
    required this.largeJsonProvider,
  });

  final Duration slowDelay;
  final String Function() largeJsonProvider;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;

    switch (path) {
      case '/v1/users/profile':
        return _jsonResponse(<String, Object?>{
          'id': 'usr_42',
          'name': 'Alice Example',
          'role': 'developer',
        });

      case '/v1/orders':
        final auth = options.headers['Authorization']?.toString() ?? '';
        if (auth.contains('expired-token')) {
          return _jsonResponse(
            <String, Object?>{
              'error': 'token_expired',
              'message': 'Please refresh the access token.',
            },
            statusCode: 401,
          );
        }
        return _jsonResponse(<String, Object?>{
          'orders': const <String>['ORD-1001', 'ORD-1002'],
          'total': 2,
        });

      case '/v1/reports/crash':
        return _jsonResponse(
          <String, Object?>{
            'error': 'internal_server_error',
            'traceId': 'tr_demo_500',
          },
          statusCode: 500,
        );

      case '/v1/analytics/slow':
        await Future<void>.delayed(slowDelay);
        return _jsonResponse(<String, Object?>{
          'latencyMs': slowDelay.inMilliseconds,
          'status': 'completed',
        });

      case '/v1/catalog/large':
        return ResponseBody.fromString(
          largeJsonProvider(),
          200,
          headers: const <String, List<String>>{
            Headers.contentTypeHeader: <String>['application/json'],
          },
        );

      case '/v1/events/stream':
        final sse = utf8.encode('event: ping\ndata: {"ok":true}\n\n');
        return ResponseBody(
          Stream<Uint8List>.value(Uint8List.fromList(sse)),
          200,
          headers: const <String, List<String>>{
            Headers.contentTypeHeader: <String>['text/event-stream'],
          },
        );

      case '/v1/media/avatar.png':
        return ResponseBody.fromBytes(
          _samplePngBytes,
          200,
          headers: <String, List<String>>{
            Headers.contentTypeHeader: <String>['image/png'],
            Headers.contentLengthHeader: <String>[
              _samplePngBytes.length.toString(),
            ],
          },
        );

      case '/v1/upload':
        return _jsonResponse(<String, Object?>{
          'uploaded': true,
          'fileName': 'avatar.png',
        });

      case '/v1/secrets':
        return _jsonResponse(
          <String, Object?>{
            'status': 'ok',
            'refresh_token': 'resp-secret-refresh-token',
            'credit_card': '4111-1111-1111-1111',
            'ssn': '123-45-6789',
          },
          headers: const <String, List<String>>{
            'set-cookie': <String>['sid=resp-secret-cookie; HttpOnly'],
          },
        );

      default:
        return _jsonResponse(
          <String, Object?>{'error': 'not_found', 'path': path},
          statusCode: 404,
        );
    }
  }

  ResponseBody _jsonResponse(
    Map<String, Object?> payload, {
    int statusCode = 200,
    Map<String, List<String>>? headers,
  }) {
    return ResponseBody.fromString(
      jsonEncode(payload),
      statusCode,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json'],
        ...?headers,
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
