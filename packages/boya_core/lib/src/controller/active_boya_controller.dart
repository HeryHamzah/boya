import '../models/boya_config.dart';
import '../models/boya_event.dart';
import '../redaction/boya_redactor.dart';
import '../storage/boya_storage.dart';
import '../storage/in_memory_ring_buffer_storage.dart';
import '../utils/boya_id_generator.dart';
import 'boya_controller.dart';

/// Active [BoyaController] that runs pre-storage redaction and persists events.
final class ActiveBoyaController implements BoyaController {
  /// Creates an active controller backed by [storage] or a default ring buffer.
  ActiveBoyaController({
    this.config = const BoyaConfig(),
    BoyaStorage? storage,
  })  : storage = storage ??
            InMemoryRingBufferStorage(
              maxCapacity: config.maxCapacity,
              maxTotalBytes: config.maxTotalBytes,
            ),
        redactor = BoyaRedactor(config.redaction);

  final BoyaIdGenerator _idGenerator = BoyaIdGenerator();
  int _sequence = 0;

  @override
  bool get isEnabled => true;

  @override
  final BoyaConfig config;

  @override
  final BoyaStorage storage;

  @override
  final BoyaRedactor redactor;

  @override
  String generateId() => _idGenerator.nextId();

  @override
  int nextSequence() => ++_sequence;

  @override
  void record(BoyaEvent event) {
    storage.add(_sanitizeEvent(event));
  }

  @override
  void recordRoute({
    required BoyaRouteAction action,
    required BoyaRouteType routeType,
    String? navigatorScope,
    String? routeName,
    String? previousRouteName,
    Object? arguments,
  }) {
    storage.add(
      RouteBoyaEvent(
        id: generateId(),
        sequenceNumber: nextSequence(),
        timestampUtc: DateTime.now().toUtc(),
        level: BoyaEventLevel.debug,
        action: action,
        routeType: routeType,
        navigatorScope: navigatorScope,
        routeName: routeName,
        previousRouteName: previousRouteName,
        arguments: redactor.redactRouteArguments(
          arguments,
          maxBytes: config.maxNonHttpTextBytes,
        ),
      ),
    );
  }

  @override
  void recordError(
    Object error, {
    StackTrace? stackTrace,
    BoyaErrorSource source = BoyaErrorSource.manual,
  }) {
    storage.add(
      ErrorBoyaEvent(
        id: generateId(),
        sequenceNumber: nextSequence(),
        timestampUtc: DateTime.now().toUtc(),
        level: BoyaEventLevel.error,
        error: redactor.redactText(
          error.toString(),
          maxBytes: config.maxNonHttpTextBytes,
        ),
        stackTrace: stackTrace == null
            ? null
            : redactor.redactText(
                stackTrace.toString(),
                maxBytes: config.maxNonHttpTextBytes,
              ),
        source: source,
      ),
    );
  }

  @override
  void recordState({
    required BoyaStateObserverType observerType,
    required String targetName,
    String? eventName,
    String? previousState,
    String? nextState,
  }) {
    storage.add(
      StateBoyaEvent(
        id: generateId(),
        sequenceNumber: nextSequence(),
        timestampUtc: DateTime.now().toUtc(),
        level: BoyaEventLevel.debug,
        observerType: observerType,
        targetName: targetName,
        eventName: eventName,
        previousState: previousState == null
            ? null
            : redactor.redactText(
                previousState,
                maxBytes: config.maxNonHttpTextBytes,
              ),
        nextState: nextState == null
            ? null
            : redactor.redactText(
                nextState,
                maxBytes: config.maxNonHttpTextBytes,
              ),
      ),
    );
  }

  @override
  void debug(String message, {String? tag, Map<String, dynamic>? metadata}) {
    _recordLog(BoyaEventLevel.debug, message, tag: tag, metadata: metadata);
  }

  @override
  void info(String message, {String? tag, Map<String, dynamic>? metadata}) {
    _recordLog(BoyaEventLevel.info, message, tag: tag, metadata: metadata);
  }

  @override
  void warning(String message, {String? tag, Map<String, dynamic>? metadata}) {
    _recordLog(BoyaEventLevel.warning, message, tag: tag, metadata: metadata);
  }

  @override
  void error(String message, {String? tag, Map<String, dynamic>? metadata}) {
    _recordLog(BoyaEventLevel.error, message, tag: tag, metadata: metadata);
  }

  @override
  bool updateHttp(String id, HttpBoyaEvent updatedEvent) {
    return storage.update(id, _sanitizeHttp(updatedEvent));
  }

  @override
  bool updateHttpWith(
    String id,
    HttpBoyaEvent Function(HttpBoyaEvent current) updater,
  ) {
    final existing = storage.getById(id);
    if (existing is! HttpBoyaEvent) {
      return false;
    }
    return storage.updateWith(
      id,
      (current) => _sanitizeHttp(updater(current as HttpBoyaEvent)),
    );
  }

  @override
  void dispose() {
    storage.dispose();
  }

  void _recordLog(
    BoyaEventLevel level,
    String message, {
    String? tag,
    Map<String, dynamic>? metadata,
  }) {
    storage.add(
      LogBoyaEvent(
        id: generateId(),
        sequenceNumber: nextSequence(),
        timestampUtc: DateTime.now().toUtc(),
        level: level,
        message: redactor.redactText(
          message,
          maxBytes: config.maxNonHttpTextBytes,
        ),
        tag: tag,
        metadata: redactor.redactMetadata(metadata),
      ),
    );
  }

  BoyaEvent _sanitizeEvent(BoyaEvent event) {
    return switch (event) {
      HttpBoyaEvent() => _sanitizeHttp(event),
      ErrorBoyaEvent() => ErrorBoyaEvent(
          id: event.id,
          sequenceNumber: event.sequenceNumber,
          timestampUtc: event.timestampUtc,
          level: event.level,
          error: redactor.redactText(
            event.error,
            maxBytes: config.maxNonHttpTextBytes,
          ),
          stackTrace: event.stackTrace == null
              ? null
              : redactor.redactText(
                  event.stackTrace!,
                  maxBytes: config.maxNonHttpTextBytes,
                ),
          source: event.source,
        ),
      RouteBoyaEvent() => RouteBoyaEvent(
          id: event.id,
          sequenceNumber: event.sequenceNumber,
          timestampUtc: event.timestampUtc,
          level: event.level,
          action: event.action,
          routeType: event.routeType,
          navigatorScope: event.navigatorScope,
          routeName: event.routeName,
          previousRouteName: event.previousRouteName,
          arguments: event.arguments == null
              ? null
              : redactor.redactText(
                  event.arguments!,
                  maxBytes: config.maxNonHttpTextBytes,
                ),
        ),
      StateBoyaEvent() => StateBoyaEvent(
          id: event.id,
          sequenceNumber: event.sequenceNumber,
          timestampUtc: event.timestampUtc,
          level: event.level,
          observerType: event.observerType,
          targetName: event.targetName,
          eventName: event.eventName,
          previousState: event.previousState == null
              ? null
              : redactor.redactText(
                  event.previousState!,
                  maxBytes: config.maxNonHttpTextBytes,
                ),
          nextState: event.nextState == null
              ? null
              : redactor.redactText(
                  event.nextState!,
                  maxBytes: config.maxNonHttpTextBytes,
                ),
        ),
      LogBoyaEvent() => LogBoyaEvent(
          id: event.id,
          sequenceNumber: event.sequenceNumber,
          timestampUtc: event.timestampUtc,
          level: event.level,
          message: redactor.redactText(
            event.message,
            maxBytes: config.maxNonHttpTextBytes,
          ),
          tag: event.tag,
          metadata: redactor.redactMetadata(event.metadata),
        ),
    };
  }

  HttpBoyaEvent _sanitizeHttp(HttpBoyaEvent event) {
    return event.copyWith(
      url: redactor.redactUri(event.url),
      requestHeaders: redactor.redactHeaders(event.requestHeaders),
      responseHeaders: redactor.redactHeaders(event.responseHeaders),
      errorMessage: event.errorMessage == null
          ? null
          : redactor.redactText(
              event.errorMessage!,
              maxBytes: config.maxNonHttpTextBytes,
            ),
    );
  }
}
