import '../models/boya_config.dart';
import '../models/boya_event.dart';
import '../redaction/boya_redactor.dart';
import '../storage/boya_storage.dart';
import 'boya_controller.dart';

final class _NoOpBoyaStorage implements BoyaStorage {
  const _NoOpBoyaStorage();

  @override
  void add(BoyaEvent event) {}

  @override
  void clear() {}

  @override
  void dispose() {}

  @override
  List<BoyaEvent> getAll() => const <BoyaEvent>[];

  @override
  BoyaEvent? getById(String id) => null;

  @override
  bool update(String id, BoyaEvent updatedEvent) => false;

  @override
  bool updateWith(String id, BoyaEvent Function(BoyaEvent current) updater) =>
      false;

  @override
  Stream<BoyaStorageUpdate> get updates =>
      const Stream<BoyaStorageUpdate>.empty();
}

/// Inert [BoyaController] used when Boya is disabled (such as release mode).
///
/// Every method short-circuits immediately without allocating payloads,
/// running redaction, or retaining references to caller objects.
final class NoOpBoyaController implements BoyaController {
  /// Creates an inert controller carrying [config].
  const NoOpBoyaController({
    this.config = const BoyaConfig(enabled: false),
  });

  @override
  bool get isEnabled => false;

  @override
  final BoyaConfig config;

  @override
  BoyaStorage get storage => const _NoOpBoyaStorage();

  @override
  BoyaRedactor get redactor => const BoyaRedactor();

  @override
  String generateId() => '';

  @override
  int nextSequence() => 0;

  @override
  void record(BoyaEvent event) {}

  @override
  void recordRoute({
    required BoyaRouteAction action,
    required BoyaRouteType routeType,
    String? navigatorScope,
    String? routeName,
    String? previousRouteName,
    Object? arguments,
  }) {}

  @override
  void recordError(
    Object error, {
    StackTrace? stackTrace,
    BoyaErrorSource source = BoyaErrorSource.manual,
  }) {}

  @override
  void recordState({
    required BoyaStateObserverType observerType,
    required String targetName,
    String? eventName,
    String? previousState,
    String? nextState,
  }) {}

  @override
  void debug(String message, {String? tag, Map<String, dynamic>? metadata}) {}

  @override
  void info(String message, {String? tag, Map<String, dynamic>? metadata}) {}

  @override
  void warning(String message, {String? tag, Map<String, dynamic>? metadata}) {}

  @override
  void error(String message, {String? tag, Map<String, dynamic>? metadata}) {}

  @override
  bool updateHttp(String id, HttpBoyaEvent updatedEvent) => false;

  @override
  bool updateHttpWith(
    String id,
    HttpBoyaEvent Function(HttpBoyaEvent current) updater,
  ) =>
      false;

  @override
  void dispose() {}
}
