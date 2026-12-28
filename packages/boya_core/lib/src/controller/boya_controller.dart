import '../models/boya_config.dart';
import '../models/boya_event.dart';
import '../redaction/boya_redactor.dart';
import '../storage/boya_storage.dart';
import 'active_boya_controller.dart';
import 'no_op_boya_controller.dart';

/// Primary Boya observability contract supporting DI and singleton usage.
abstract interface class BoyaController {
  /// Creates an [ActiveBoyaController] when `config.enabled` is `true`, or a
  /// zero-allocation [NoOpBoyaController] when `config.enabled` is `false`.
  static BoyaController create({
    BoyaConfig config = const BoyaConfig(),
    BoyaStorage? storage,
  }) {
    if (!config.enabled) {
      return NoOpBoyaController(config: config);
    }
    return ActiveBoyaController(config: config, storage: storage);
  }

  /// Whether event capture is active on this controller.
  bool get isEnabled;

  /// Runtime limits and redaction configuration.
  BoyaConfig get config;

  /// Backing synchronous event storage.
  BoyaStorage get storage;

  /// Pre-storage redactor configured for this controller.
  BoyaRedactor get redactor;

  /// Generates a unique identifier for a new event.
  String generateId();

  /// Returns the next monotonic sequence number for deterministic ordering.
  int nextSequence();

  /// Records a pre-built [BoyaEvent], sanitizing text, URL, and header fields.
  void record(BoyaEvent event);

  /// Records a navigation transition, redacting [arguments] before storage.
  void recordRoute({
    required BoyaRouteAction action,
    required BoyaRouteType routeType,
    String? navigatorScope,
    String? routeName,
    String? previousRouteName,
    Object? arguments,
  });

  /// Records an uncaught or manually reported [error] with redacted text.
  void recordError(
    Object error, {
    StackTrace? stackTrace,
    BoyaErrorSource source = BoyaErrorSource.manual,
  });

  /// Records a state-management transition with redacted state snapshots.
  void recordState({
    required BoyaStateObserverType observerType,
    required String targetName,
    String? eventName,
    String? previousState,
    String? nextState,
  });

  /// Records a [BoyaEventLevel.debug] log entry.
  void debug(String message, {String? tag, Map<String, dynamic>? metadata});

  /// Records a [BoyaEventLevel.info] log entry.
  void info(String message, {String? tag, Map<String, dynamic>? metadata});

  /// Records a [BoyaEventLevel.warning] log entry.
  void warning(String message, {String? tag, Map<String, dynamic>? metadata});

  /// Records a [BoyaEventLevel.error] log entry.
  void error(String message, {String? tag, Map<String, dynamic>? metadata});

  /// Replaces an existing [HttpBoyaEvent] identified by [id].
  bool updateHttp(String id, HttpBoyaEvent updatedEvent);

  /// Atomically updates an existing [HttpBoyaEvent] identified by [id].
  ///
  /// Returns `false` if [id] is missing, evicted, disposed, or not an
  /// [HttpBoyaEvent].
  bool updateHttpWith(
    String id,
    HttpBoyaEvent Function(HttpBoyaEvent current) updater,
  );

  /// Releases controller resources by disposing [storage].
  void dispose();
}
