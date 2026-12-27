import 'dart:async';

import 'package:boya_core/boya_core.dart';
// ignore: deprecated_member_use, keeps compatibility with flutter: '>=3.27.0'.
import 'package:flutter/material.dart';

import 'boya_floating_bubble.dart';
import 'boya_inspector_shell.dart';
import 'boya_overlay_controller.dart';

/// Mounts the Boya floating bubble and isolated inspector overlay above [child].
///
/// Recommended usage is inside `MaterialApp.builder` or
/// `MaterialApp.router`'s `builder` so the overlay mounts before `Router`
/// registers its back-button dispatcher. When the resolved [controller] is
/// disabled, [child] is returned directly with zero overlay widgets or binding
/// observers attached.
final class BoyaOverlay extends StatefulWidget {
  /// Creates a Boya overlay wrapping the host application [child].
  const BoyaOverlay({
    required this.child,
    this.controller,
    this.overlayController,
    this.themeMode,
    this.inspectorBuilder,
    super.key,
  });

  /// Root host widget rendered in a fixed slot without reparenting.
  final Widget child;

  /// Optional controller override; defaults lazily to [Boya.instance].
  final BoyaController? controller;

  /// Optional overlay visibility controller for programmatic control.
  final BoyaOverlayController? overlayController;

  /// Optional override for inspector brightness (`Theme.of(context)` by default).
  final ThemeMode? themeMode;

  /// Optional custom root inspector screen builder.
  final WidgetBuilder? inspectorBuilder;

  /// Opens the nearest ancestor [BoyaOverlay] inspector, if enabled.
  static void open(BuildContext context) {
    context
        .getInheritedWidgetOfExactType<_BoyaOverlayScope>()
        ?.controller
        .open();
  }

  /// Closes the nearest ancestor [BoyaOverlay] inspector, if mounted.
  static void close(BuildContext context) {
    context
        .getInheritedWidgetOfExactType<_BoyaOverlayScope>()
        ?.controller
        .close();
  }

  @override
  State<BoyaOverlay> createState() => _BoyaOverlayState();
}

final class _BoyaOverlayState extends State<BoyaOverlay>
    with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  late BoyaOverlayController _overlayController;
  late bool _ownsOverlayController;
  StreamSubscription<BoyaStorageUpdate>? _storageSubscription;
  BoyaController? _subscribedController;
  bool _observerRegistered = false;
  BoyaBubblePosition _bubblePosition = const BoyaBubblePosition();

  BoyaController get _controller => widget.controller ?? Boya.instance;

  @override
  void initState() {
    super.initState();
    _initOverlayController();
    _syncBindings();
  }

  @override
  void didUpdateWidget(covariant BoyaOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.overlayController, widget.overlayController)) {
      if (_ownsOverlayController) {
        _overlayController.dispose();
      }
      _initOverlayController();
    }
    _syncBindings();
  }

  @override
  void dispose() {
    unawaited(_storageSubscription?.cancel());
    _storageSubscription = null;
    if (_observerRegistered) {
      WidgetsBinding.instance.removeObserver(this);
      _observerRegistered = false;
    }
    if (_ownsOverlayController) {
      _overlayController.dispose();
    }
    super.dispose();
  }

  void _initOverlayController() {
    final external = widget.overlayController;
    if (external != null) {
      _overlayController = external;
      _ownsOverlayController = false;
    } else {
      _overlayController = BoyaOverlayController();
      _ownsOverlayController = true;
    }
  }

  void _syncBindings() {
    final controller = _controller;
    if (controller.isEnabled) {
      if (!_observerRegistered) {
        WidgetsBinding.instance.addObserver(this);
        _observerRegistered = true;
      }
      if (!identical(_subscribedController, controller)) {
        unawaited(_storageSubscription?.cancel());
        _subscribedController = controller;
        _storageSubscription =
            controller.storage.updates.listen(_handleStorageUpdate);
      }
    } else {
      if (_observerRegistered) {
        WidgetsBinding.instance.removeObserver(this);
        _observerRegistered = false;
      }
      if (_storageSubscription != null) {
        unawaited(_storageSubscription!.cancel());
        _storageSubscription = null;
        _subscribedController = null;
      }
    }
  }

  void _handleStorageUpdate(BoyaStorageUpdate update) {
    final event = switch (update) {
      BoyaStorageAdded(:final event) => event,
      BoyaStorageUpdated(:final event) => event,
      BoyaStorageCleared() => null,
    };
    if (event == null) {
      if (update is BoyaStorageCleared) {
        _overlayController.markErrorSeen();
      }
      return;
    }
    final isError = switch (event) {
      ErrorBoyaEvent() => true,
      HttpBoyaEvent(:final statusCode) => (statusCode ?? 0) >= 500,
      _ => false,
    };
    if (isError) {
      _overlayController.notifyError();
    }
  }

  @override
  Future<bool> didPopRoute() async {
    if (!_overlayController.isOpen) {
      return false;
    }
    final navigator = _navigatorKey.currentState;
    if (navigator != null && await navigator.maybePop()) {
      return true;
    }
    if (mounted) {
      _overlayController.close();
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    assert(
      context.getInheritedWidgetOfExactType<_BoyaOverlayScope>() == null,
      'Nested BoyaOverlay detected. Mount BoyaOverlay once in MaterialApp.builder.',
    );

    if (!_controller.isEnabled) {
      return widget.child;
    }

    return _BoyaOverlayScope(
      controller: _overlayController,
      child: ListenableBuilder(
        listenable: _overlayController,
        builder: (context, _) {
          final isOpen = _overlayController.isOpen;
          final hostMediaQuery = MediaQuery.of(context);
          final hostBrightness = Theme.of(context).brightness;
          return Stack(
            fit: StackFit.expand,
            children: <Widget>[
              // Fixed slot keeps host State and Router intact when toggling.
              ExcludeFocus(
                key: const Key('boya_host_exclude_focus'),
                excluding: isOpen,
                child: ExcludeSemantics(
                  key: const Key('boya_host_exclude_semantics'),
                  excluding: isOpen,
                  child: IgnorePointer(
                    key: const Key('boya_host_ignore_pointer'),
                    ignoring: isOpen,
                    child: widget.child,
                  ),
                ),
              ),
              if (!isOpen)
                BoyaFloatingBubble(
                  hasUnreadErrors: _overlayController.hasUnreadErrors,
                  initialPosition: _bubblePosition,
                  onPositionChanged: (position) => _bubblePosition = position,
                  onTap: _overlayController.open,
                ),
              if (isOpen)
                BoyaInspectorShell(
                  navigatorKey: _navigatorKey,
                  themeMode: widget.themeMode,
                  hostBrightness: hostBrightness,
                  hostMediaQuery: hostMediaQuery,
                  inspectorBuilder: widget.inspectorBuilder ??
                      (context) => _DefaultInspectorPlaceholder(
                            onClose: _overlayController.close,
                          ),
                ),
            ],
          );
        },
      ),
    );
  }
}

final class _BoyaOverlayScope extends InheritedWidget {
  const _BoyaOverlayScope({
    required this.controller,
    required super.child,
  });

  final BoyaOverlayController controller;

  @override
  bool updateShouldNotify(covariant _BoyaOverlayScope oldWidget) =>
      !identical(controller, oldWidget.controller);
}

final class _DefaultInspectorPlaceholder extends StatelessWidget {
  const _DefaultInspectorPlaceholder({required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 48,
        title: const Text('Boya'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Close Inspector',
            onPressed: onClose,
            icon: const Icon(Icons.close),
          ),
        ],
      ),
      body: const Center(
        child: Text('Boya Inspector'),
      ),
    );
  }
}
