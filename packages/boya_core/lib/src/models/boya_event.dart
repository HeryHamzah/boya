import 'boya_payload.dart';

/// Severity classification assigned to every [BoyaEvent].
enum BoyaEventLevel {
  /// Fine-grained diagnostic event.
  debug,

  /// Informational operational event.
  info,

  /// Potentially unexpected condition that is not fatal.
  warning,

  /// Recoverable or reported error condition.
  error,

  /// Severe failure affecting core application behavior.
  critical,
}

/// Origin from which an [ErrorBoyaEvent] was captured.
enum BoyaErrorSource {
  /// Captured from Flutter framework error reporting.
  flutterError,

  /// Captured from the platform dispatcher uncaught error callback.
  platformDispatcher,

  /// Reported explicitly through the controller API.
  manual,

  /// Captured from an asynchronous Dart zone error handler.
  zone,
}

/// Navigation mutation recorded in a [RouteBoyaEvent].
enum BoyaRouteAction {
  /// A new route was pushed onto the navigator stack.
  push,

  /// A route was popped from the navigator stack.
  pop,

  /// An existing route was replaced by another route.
  replace,

  /// A route was removed directly from the navigator stack.
  remove,
}

/// Route category recorded in a [RouteBoyaEvent].
enum BoyaRouteType {
  /// Full-screen page route.
  page,

  /// Modal dialog, bottom sheet, or popup route.
  popup,

  /// Any other route implementation.
  other,
}

/// State-management observer source recorded in a [StateBoyaEvent].
enum BoyaStateObserverType {
  /// Event-driven BLoC instance.
  bloc,

  /// Method-driven Cubit instance.
  cubit,

  /// Riverpod provider or notifier.
  riverpod,
}

/// Base type for all observable events recorded by Boya.
sealed class BoyaEvent {
  /// Creates a base event with identity, deterministic ordering, and severity.
  const BoyaEvent({
    required this.id,
    required this.sequenceNumber,
    required this.timestampUtc,
    required this.level,
  });

  /// Unique event identifier (for example, UUID v4 or monotonic ID).
  final String id;

  /// Monotonically increasing counter for deterministic oldest-first ordering.
  final int sequenceNumber;

  /// UTC timestamp when the event was created.
  final DateTime timestampUtc;

  /// Severity level of the event.
  final BoyaEventLevel level;
}

/// Captures an HTTP request and its lifecycle through completion or failure.
final class HttpBoyaEvent extends BoyaEvent {
  /// Creates an HTTP event with sanitized metadata and optional payloads.
  const HttpBoyaEvent({
    required super.id,
    required super.sequenceNumber,
    required super.timestampUtc,
    required super.level,
    required this.method,
    required this.url,
    required this.requestHeaders,
    required this.responseHeaders,
    required this.isCompleted,
    this.statusCode,
    this.durationMs,
    this.requestBody,
    this.responseBody,
    this.errorMessage,
  });

  static const Object _unset = Object();

  /// HTTP verb such as `GET` or `POST`.
  final String method;

  /// Sanitized request URI with sensitive userinfo and query params redacted.
  final Uri url;

  /// HTTP response status code, if a response was received.
  final int? statusCode;

  /// Elapsed request duration in milliseconds, if known.
  final int? durationMs;

  /// Redacted request headers.
  final Map<String, dynamic> requestHeaders;

  /// Redacted response headers.
  final Map<String, dynamic> responseHeaders;

  /// Request body payload, or `null` when the request has no body.
  final BoyaPayload? requestBody;

  /// Response body payload, or `null` when the response has no body.
  final BoyaPayload? responseBody;

  /// Whether the HTTP request has reached a terminal response or error state.
  final bool isCompleted;

  /// Redacted error description when the request failed.
  final String? errorMessage;

  /// Query parameters derived directly from [url] without duplicating storage.
  Map<String, List<String>> get queryParameters => url.queryParametersAll;

  /// Returns a copy of this event with selected fields replaced.
  ///
  /// Nullable fields use a private sentinel so callers may explicitly pass
  /// `null` to clear a value while omitting a parameter leaves it unchanged.
  HttpBoyaEvent copyWith({
    String? id,
    int? sequenceNumber,
    DateTime? timestampUtc,
    BoyaEventLevel? level,
    String? method,
    Uri? url,
    Object? statusCode = _unset,
    Object? durationMs = _unset,
    Map<String, dynamic>? requestHeaders,
    Map<String, dynamic>? responseHeaders,
    Object? requestBody = _unset,
    Object? responseBody = _unset,
    bool? isCompleted,
    Object? errorMessage = _unset,
  }) {
    return HttpBoyaEvent(
      id: id ?? this.id,
      sequenceNumber: sequenceNumber ?? this.sequenceNumber,
      timestampUtc: timestampUtc ?? this.timestampUtc,
      level: level ?? this.level,
      method: method ?? this.method,
      url: url ?? this.url,
      statusCode:
          identical(statusCode, _unset) ? this.statusCode : statusCode as int?,
      durationMs:
          identical(durationMs, _unset) ? this.durationMs : durationMs as int?,
      requestHeaders: requestHeaders ?? this.requestHeaders,
      responseHeaders: responseHeaders ?? this.responseHeaders,
      requestBody: identical(requestBody, _unset)
          ? this.requestBody
          : requestBody as BoyaPayload?,
      responseBody: identical(responseBody, _unset)
          ? this.responseBody
          : responseBody as BoyaPayload?,
      isCompleted: isCompleted ?? this.isCompleted,
      errorMessage: identical(errorMessage, _unset)
          ? this.errorMessage
          : errorMessage as String?,
    );
  }
}

/// Captures a framework, platform, zone, or manually reported error.
final class ErrorBoyaEvent extends BoyaEvent {
  /// Creates an error event with redacted error text and optional stack trace.
  const ErrorBoyaEvent({
    required super.id,
    required super.sequenceNumber,
    required super.timestampUtc,
    required super.level,
    required this.error,
    required this.source,
    this.stackTrace,
  });

  /// Redacted, length-capped string representation of the error.
  final String error;

  /// Redacted, length-capped stack trace, if available.
  final String? stackTrace;

  /// Origin from which the error was captured.
  final BoyaErrorSource source;
}

/// Captures a navigation transition observed on a navigator.
final class RouteBoyaEvent extends BoyaEvent {
  /// Creates a route transition event.
  const RouteBoyaEvent({
    required super.id,
    required super.sequenceNumber,
    required super.timestampUtc,
    required super.level,
    required this.action,
    required this.routeType,
    this.navigatorScope,
    this.routeName,
    this.previousRouteName,
    this.arguments,
  });

  /// Type of navigation stack mutation.
  final BoyaRouteAction action;

  /// Classification of the affected route.
  final BoyaRouteType routeType;

  /// Optional identifier distinguishing multiple navigators (such as shells).
  final String? navigatorScope;

  /// Name of the route involved in the transition, if set.
  final String? routeName;

  /// Name of the previous route on the stack, if available.
  final String? previousRouteName;

  /// Redacted, length-capped string representation of route arguments.
  final String? arguments;
}

/// Captures a state-management creation, event, transition, or disposal.
final class StateBoyaEvent extends BoyaEvent {
  /// Creates a state-management lifecycle or transition event.
  const StateBoyaEvent({
    required super.id,
    required super.sequenceNumber,
    required super.timestampUtc,
    required super.level,
    required this.observerType,
    required this.targetName,
    this.eventName,
    this.previousState,
    this.nextState,
  });

  /// Kind of state container that emitted the change.
  final BoyaStateObserverType observerType;

  /// Runtime type name of the observed BLoC, Cubit, or provider.
  final String targetName;

  /// Name of the triggering event, if applicable.
  final String? eventName;

  /// Redacted, length-capped string representation of the previous state.
  final String? previousState;

  /// Redacted, length-capped string representation of the next state.
  final String? nextState;
}

/// Captures a structured diagnostic log entry.
final class LogBoyaEvent extends BoyaEvent {
  /// Creates a log event with a redacted message and optional metadata.
  const LogBoyaEvent({
    required super.id,
    required super.sequenceNumber,
    required super.timestampUtc,
    required super.level,
    required this.message,
    this.tag,
    this.metadata,
  });

  /// Redacted, length-capped log message.
  final String message;

  /// Optional category tag used for filtering.
  final String? tag;

  /// Redacted key-value metadata attached to the log entry.
  final Map<String, dynamic>? metadata;
}
