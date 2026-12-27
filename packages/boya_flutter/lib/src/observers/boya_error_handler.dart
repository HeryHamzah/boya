import 'dart:ui' show ErrorCallback;

import 'package:boya_core/boya_core.dart';
import 'package:flutter/foundation.dart';

/// Idempotent installer capturing Flutter framework and platform errors.
///
/// Chains prior [FlutterError.onError] and [PlatformDispatcher.instance.onError]
/// handlers so crash-reporting SDKs continue working. When [detach] runs after
/// another SDK has wrapped Boya's handlers, Boya leaves the outer chain intact
/// and converts its own wrapper into a pass-through.
abstract final class BoyaErrorHandler {
  static BoyaController? _activeController;
  static FlutterExceptionHandler? _previousFlutterHandler;
  static FlutterExceptionHandler? _flutterWrapper;
  static ErrorCallback? _previousPlatformHandler;
  static ErrorCallback? _platformWrapper;

  /// Whether Boya is actively recording errors from installed global handlers.
  static bool get isInstalled => _activeController != null;

  /// Installs or re-activates Boya error capture for [controller].
  ///
  /// Repeated calls never stack duplicate wrappers. When [controller] is
  /// disabled and no wrapper is already installed, global handlers are left
  /// untouched.
  static void install(BoyaController controller) {
    if (!controller.isEnabled) {
      if (_activeController != null) {
        detach();
      }
      return;
    }
    _activeController = controller;

    if (_flutterWrapper == null) {
      _previousFlutterHandler = FlutterError.onError;
      _flutterWrapper = _handleFlutterError;
      FlutterError.onError = _flutterWrapper;
    }

    if (_platformWrapper == null) {
      _previousPlatformHandler = PlatformDispatcher.instance.onError;
      _platformWrapper = _handlePlatformError;
      PlatformDispatcher.instance.onError = _platformWrapper;
    }
  }

  /// Stops recording errors and restores previous handlers when still outer.
  ///
  /// If another SDK has wrapped [FlutterError.onError] or
  /// [PlatformDispatcher.instance.onError] after [install], that wrapper is
  /// preserved and Boya's inner wrapper becomes a pass-through until [install]
  /// is called again.
  static void detach() {
    _activeController = null;

    final flutterWrapper = _flutterWrapper;
    if (flutterWrapper != null &&
        identical(FlutterError.onError, flutterWrapper)) {
      FlutterError.onError = _previousFlutterHandler;
      _flutterWrapper = null;
      _previousFlutterHandler = null;
    }

    final platformWrapper = _platformWrapper;
    if (platformWrapper != null &&
        identical(PlatformDispatcher.instance.onError, platformWrapper)) {
      PlatformDispatcher.instance.onError = _previousPlatformHandler;
      _platformWrapper = null;
      _previousPlatformHandler = null;
    }
  }

  static void _handleFlutterError(FlutterErrorDetails details) {
    final controller = _activeController;
    if (controller != null && controller.isEnabled) {
      try {
        controller.recordError(
          details.exception,
          stackTrace: details.stack,
          source: BoyaErrorSource.flutterError,
        );
      } catch (_) {
        // Never starve downstream crash reporters if Boya recording fails.
      }
    }
    _previousFlutterHandler?.call(details);
  }

  static bool _handlePlatformError(Object error, StackTrace stack) {
    final controller = _activeController;
    if (controller != null && controller.isEnabled) {
      try {
        controller.recordError(
          error,
          stackTrace: stack,
          source: BoyaErrorSource.platformDispatcher,
        );
      } catch (_) {
        // Never starve downstream crash reporters if Boya recording fails.
      }
    }
    return _previousPlatformHandler?.call(error, stack) ?? false;
  }
}
