import 'package:flutter/foundation.dart';

/// Controls the open/closed visibility and unread error badge of `BoyaOverlay`.
final class BoyaOverlayController extends ChangeNotifier {
  /// Creates a [BoyaOverlayController] starting closed with no unread errors.
  BoyaOverlayController();

  bool _isOpen = false;
  bool _hasUnreadErrors = false;

  /// Whether the Boya inspector overlay is currently visible.
  bool get isOpen => _isOpen;

  /// Whether an unread error or HTTP `5xx` event occurred while closed.
  bool get hasUnreadErrors => _hasUnreadErrors;

  /// Opens the inspector and clears any unread error indicator.
  void open() {
    if (_isOpen && !_hasUnreadErrors) {
      return;
    }
    _isOpen = true;
    _hasUnreadErrors = false;
    notifyListeners();
  }

  /// Closes the inspector and reveals the floating bubble again.
  void close() {
    if (!_isOpen) {
      return;
    }
    _isOpen = false;
    notifyListeners();
  }

  /// Toggles the inspector between open and closed states.
  void toggle() {
    if (_isOpen) {
      close();
    } else {
      open();
    }
  }

  /// Clears the unread error badge without changing [isOpen].
  void markErrorSeen() {
    if (!_hasUnreadErrors) {
      return;
    }
    _hasUnreadErrors = false;
    notifyListeners();
  }

  /// Marks that a new error or HTTP `5xx` event arrived.
  ///
  /// Ignored while the inspector is already open.
  void notifyError() {
    if (_isOpen || _hasUnreadErrors) {
      return;
    }
    _hasUnreadErrors = true;
    notifyListeners();
  }
}
