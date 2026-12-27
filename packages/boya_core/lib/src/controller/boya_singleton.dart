import '../models/boya_config.dart';
import '../storage/boya_storage.dart';
import 'boya_controller.dart';
import 'no_op_boya_controller.dart';

/// Optional global convenience singleton wrapping a [BoyaController].
///
/// Defaults safely to [NoOpBoyaController] before [init] is called so unit
/// tests and release builds never throw `StateError`.
final class Boya {
  const Boya._();

  static BoyaController _instance = const NoOpBoyaController();

  /// Current active or no-op global [BoyaController] instance.
  static BoyaController get instance => _instance;

  /// Disposes any previously active controller and installs a new instance.
  static BoyaController init({
    BoyaConfig config = const BoyaConfig(),
    BoyaStorage? storage,
  }) {
    _instance.dispose();
    final next = BoyaController.create(config: config, storage: storage);
    _instance = next;
    return next;
  }

  /// Disposes the active controller and restores [instance] to a no-op stub.
  static void reset() {
    _instance.dispose();
    _instance = const NoOpBoyaController();
  }
}
