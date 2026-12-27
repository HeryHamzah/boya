import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:boya_core/boya_core.dart';
import 'package:dio/dio.dart';

import 'boya_dio_normalizer.dart';

const String _extraEventIdKey = '_boya_id';

final class _DecodeBytesRequest {
  const _DecodeBytesRequest({
    required this.bytes,
    required this.contentType,
    required this.redactionConfig,
    required this.maxBodyBytes,
    required this.jsonCeilingBytes,
  });

  final Uint8List bytes;
  final String? contentType;
  final BoyaRedactionConfig redactionConfig;
  final int maxBodyBytes;
  final int jsonCeilingBytes;
}

String _decodeUtf8Bytes(Uint8List bytes) {
  return utf8.decode(bytes, allowMalformed: true);
}

BoyaPayload _decodeAndProcessBytes(_DecodeBytesRequest request) {
  final decoded = utf8.decode(request.bytes, allowMalformed: true);
  return BoyaRedactor(request.redactionConfig).redactBody(
    decoded,
    contentType: request.contentType,
    maxBodyBytes: request.maxBodyBytes,
    jsonCeilingBytes: request.jsonCeilingBytes,
  );
}

/// Signature used internally to process large sendable payloads asynchronously.
typedef BoyaBodyProcessor = Future<BoyaPayload> Function({
  required Object? rawBody,
  String? contentType,
  required BoyaRedactionConfig redactionConfig,
  required int maxBodyBytes,
  required int jsonCeilingBytes,
});

/// Creates a [BoyaDioInterceptor] with a custom [processBody] hook for tests.
///
/// This helper is intentionally omitted from the public `boya_dio.dart` barrel.
BoyaDioInterceptor createBoyaDioInterceptorForTesting({
  BoyaController? controller,
  required BoyaBodyProcessor processBody,
}) {
  return BoyaDioInterceptor._(
    controller: controller,
    processBody: processBody,
  );
}

/// Dio [Interceptor] that captures HTTP requests, responses, and errors into a
/// [BoyaController] with pre-storage redaction and race-safe async offload.
///
/// Register this interceptor after header-injecting auth interceptors so
/// outgoing headers are captured (and before retry interceptors that resolve
/// errors via `handler.resolve`, or re-redacted headers are still updated on
/// response and error callbacks).
final class BoyaDioInterceptor extends Interceptor {
  /// Creates an interceptor reporting to [controller], or resolving
  /// [Boya.instance] lazily when [controller] is omitted.
  BoyaDioInterceptor({BoyaController? controller})
      : _controller = controller,
        _processBody = BoyaCompute.processBody;

  BoyaDioInterceptor._({
    required BoyaController? controller,
    required BoyaBodyProcessor processBody,
  })  : _controller = controller,
        _processBody = processBody;

  final BoyaController? _controller;
  final BoyaBodyProcessor _processBody;
  final Expando<Stopwatch> _stopwatches = Expando<Stopwatch>(
    'boya_dio_stopwatch',
  );

  BoyaController get _activeController => _controller ?? Boya.instance;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final controller = _activeController;
    if (!controller.isEnabled) {
      handler.next(options);
      return;
    }

    final eventId = controller.generateId();
    options.extra[_extraEventIdKey] = eventId;

    final stopwatch = Stopwatch()..start();
    _stopwatches[options] = stopwatch;

    final redactor = controller.redactor;
    final config = controller.config;
    final normalized = BoyaDioNormalizer.normalizeRequestBody(
      options,
      redactor: redactor,
      isolateThresholdBytes: config.isolateThresholdBytes,
      maxBodyBytes: config.maxBodyBytes,
      jsonCeilingBytes: config.maxJsonParseCeilingBytes,
      maxErrorReasonBytes: config.maxNonHttpTextBytes,
    );

    final BoyaPayload? requestBody;
    final NormalizedPendingCompute? pendingCompute;
    switch (normalized) {
      case NormalizedImmediate(:final payload):
        requestBody = _mapNullBodySentinel(payload);
        pendingCompute = null;
      case NormalizedPendingCompute():
        requestBody = BoyaPayload.pending(
          contentType: normalized.contentType,
          originalByteLength: normalized.originalByteLength,
        );
        pendingCompute = normalized;
    }

    controller.record(
      HttpBoyaEvent(
        id: eventId,
        sequenceNumber: controller.nextSequence(),
        timestampUtc: DateTime.now().toUtc(),
        level: BoyaEventLevel.info,
        method: options.method.toUpperCase(),
        url: redactor.redactUri(options.uri),
        requestHeaders: redactor.redactHeaders(options.headers),
        responseHeaders: const <String, dynamic>{},
        requestBody: requestBody,
        isCompleted: false,
      ),
    );

    if (pendingCompute != null) {
      unawaited(
        _patchPendingBody(
          controller: controller,
          eventId: eventId,
          pending: pendingCompute,
          isRequest: true,
        ),
      );
    }

    handler.next(options);
  }

  @override
  void onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) {
    final controller = _activeController;
    if (!controller.isEnabled) {
      handler.next(response);
      return;
    }

    _recordTerminal(
      controller: controller,
      options: response.requestOptions,
      response: response,
      level: _levelForStatus(response.statusCode),
      errorMessage: null,
    );

    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final controller = _activeController;
    if (!controller.isEnabled) {
      handler.next(err);
      return;
    }

    _recordTerminal(
      controller: controller,
      options: err.requestOptions,
      response: err.response,
      level: BoyaEventLevel.error,
      errorMessage: err.message ?? err.error?.toString() ?? err.type.name,
    );

    handler.next(err);
  }

  void _recordTerminal({
    required BoyaController controller,
    required RequestOptions options,
    required Response<dynamic>? response,
    required BoyaEventLevel level,
    required String? errorMessage,
  }) {
    final redactor = controller.redactor;
    final config = controller.config;
    final nowUtc = DateTime.now().toUtc();
    final rawId = options.extra[_extraEventIdKey];
    final eventId = rawId is String ? rawId : null;
    final statusCode = response?.statusCode;
    final requestHeaders = redactor.redactHeaders(options.headers);
    final responseHeaders = response == null
        ? const <String, dynamic>{}
        : redactor.redactHeaders(response.headers.map);

    BoyaPayload? responseBody;
    NormalizedPendingCompute? pendingCompute;
    if (response != null) {
      final normalized = BoyaDioNormalizer.normalizeResponseBody(
        data: response.data,
        responseType: options.responseType,
        headers: response.headers,
        redactor: redactor,
        isolateThresholdBytes: config.isolateThresholdBytes,
        maxBodyBytes: config.maxBodyBytes,
        jsonCeilingBytes: config.maxJsonParseCeilingBytes,
        maxErrorReasonBytes: config.maxNonHttpTextBytes,
      );
      switch (normalized) {
        case NormalizedImmediate(:final payload):
          responseBody = _mapNullBodySentinel(payload);
        case NormalizedPendingCompute():
          responseBody = BoyaPayload.pending(
            contentType: normalized.contentType,
            originalByteLength: normalized.originalByteLength,
          );
          pendingCompute = normalized;
      }
    }

    if (eventId == null) {
      final orphanId = controller.generateId();
      controller.record(
        HttpBoyaEvent(
          id: orphanId,
          sequenceNumber: controller.nextSequence(),
          timestampUtc: nowUtc,
          level: level,
          method: options.method.toUpperCase(),
          url: redactor.redactUri(options.uri),
          statusCode: statusCode,
          durationMs: null,
          requestHeaders: requestHeaders,
          responseHeaders: responseHeaders,
          responseBody: responseBody,
          isCompleted: true,
          errorMessage: errorMessage,
        ),
      );

      if (pendingCompute != null) {
        unawaited(
          _patchPendingBody(
            controller: controller,
            eventId: orphanId,
            pending: pendingCompute,
            isRequest: false,
          ),
        );
      }
      return;
    }

    final stopwatch = _stopwatches[options];
    if (stopwatch != null) {
      stopwatch.stop();
      _stopwatches[options] = null;
    }

    final updated = controller.updateHttpWith(eventId, (current) {
      final int durationMs;
      if (stopwatch != null) {
        durationMs = stopwatch.elapsedMilliseconds;
      } else {
        final delta = nowUtc.difference(current.timestampUtc).inMilliseconds;
        durationMs = delta < 0 ? 0 : delta;
      }

      return current.copyWith(
        level: level,
        statusCode: statusCode,
        durationMs: durationMs,
        requestHeaders: requestHeaders,
        responseHeaders: responseHeaders,
        responseBody: responseBody,
        isCompleted: true,
        errorMessage: errorMessage,
      );
    });

    if (updated && pendingCompute != null) {
      unawaited(
        _patchPendingBody(
          controller: controller,
          eventId: eventId,
          pending: pendingCompute,
          isRequest: false,
        ),
      );
    }
  }

  Future<void> _patchPendingBody({
    required BoyaController controller,
    required String eventId,
    required NormalizedPendingCompute pending,
    required bool isRequest,
  }) async {
    final config = controller.config;
    BoyaPayload resolved;
    try {
      final rawBody = pending.sendableData;
      if (pending.decodeBytesAsUtf8 && rawBody is Uint8List) {
        if (identical(_processBody, BoyaCompute.processBody)) {
          resolved = await BoyaCompute.run(
            _decodeAndProcessBytes,
            _DecodeBytesRequest(
              bytes: rawBody,
              contentType: pending.contentType,
              redactionConfig: config.redaction,
              maxBodyBytes: config.maxBodyBytes,
              jsonCeilingBytes: config.maxJsonParseCeilingBytes,
            ),
          );
        } else {
          final decoded = await BoyaCompute.run(_decodeUtf8Bytes, rawBody);
          resolved = await _processBody(
            rawBody: decoded,
            contentType: pending.contentType,
            redactionConfig: config.redaction,
            maxBodyBytes: config.maxBodyBytes,
            jsonCeilingBytes: config.maxJsonParseCeilingBytes,
          );
        }
      } else {
        resolved = await _processBody(
          rawBody: rawBody,
          contentType: pending.contentType,
          redactionConfig: config.redaction,
          maxBodyBytes: config.maxBodyBytes,
          jsonCeilingBytes: config.maxJsonParseCeilingBytes,
        );
      }
    } on Object catch (error) {
      resolved = BoyaPayload.failed(
        errorReason: controller.redactor.redactText(
          error.toString(),
          maxBytes: config.maxNonHttpTextBytes,
        ),
        contentType: pending.contentType,
        originalByteLength: pending.originalByteLength,
      );
    }

    controller.updateHttpWith(eventId, (current) {
      return isRequest
          ? current.copyWith(requestBody: resolved)
          : current.copyWith(responseBody: resolved);
    });
  }

  static BoyaPayload? _mapNullBodySentinel(BoyaPayload payload) {
    if (payload.status == BoyaBodyStatus.captured &&
        payload.data == null &&
        payload.originalByteLength == 0) {
      return null;
    }
    return payload;
  }

  static BoyaEventLevel _levelForStatus(int? statusCode) {
    if (statusCode == null) return BoyaEventLevel.info;
    if (statusCode >= 500) return BoyaEventLevel.error;
    if (statusCode >= 400) return BoyaEventLevel.warning;
    return BoyaEventLevel.info;
  }
}
