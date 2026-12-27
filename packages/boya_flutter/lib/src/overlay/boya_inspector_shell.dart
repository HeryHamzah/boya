// ignore: deprecated_member_use, keeps compatibility with flutter: '>=3.27.0'.
import 'package:flutter/material.dart';

import '../theme/boya_theme.dart';

/// Isolated shell hosting the dedicated Boya [Navigator] and theme.
///
/// Wraps the inspector navigator in [MediaQuery], [Theme], [FocusScope], and
/// [ScaffoldMessenger] so snackbars, focus traversal, keyboard insets, and
/// internal route transitions remain isolated from the host application.
final class BoyaInspectorShell extends StatefulWidget {
  /// Creates an isolated inspector shell.
  const BoyaInspectorShell({
    required this.navigatorKey,
    required this.hostBrightness,
    required this.hostMediaQuery,
    required this.inspectorBuilder,
    this.themeMode,
    super.key,
  });

  /// Navigator key controlling the inspector's internal route stack.
  final GlobalKey<NavigatorState> navigatorKey;

  /// Optional theme mode overriding [hostBrightness].
  final ThemeMode? themeMode;

  /// Brightness inherited from the host application's [Theme].
  final Brightness hostBrightness;

  /// MediaQuery snapshot forwarded from the host application.
  final MediaQueryData hostMediaQuery;

  /// Builder producing the root screen inside the inspector navigator.
  final WidgetBuilder inspectorBuilder;

  @override
  State<BoyaInspectorShell> createState() => _BoyaInspectorShellState();
}

final class _BoyaInspectorShellState extends State<BoyaInspectorShell> {
  final FocusScopeNode _focusScopeNode = FocusScopeNode(
    debugLabel: 'BoyaInspectorFocusScope',
  );

  @override
  void dispose() {
    _focusScopeNode.dispose();
    super.dispose();
  }

  ThemeData _resolveTheme() {
    final brightness = switch (widget.themeMode) {
      ThemeMode.dark => Brightness.dark,
      ThemeMode.light => Brightness.light,
      ThemeMode.system => widget.hostMediaQuery.platformBrightness,
      null => widget.hostBrightness,
    };
    return brightness == Brightness.dark ? BoyaTheme.dark() : BoyaTheme.light();
  }

  @override
  Widget build(BuildContext context) {
    return MediaQuery(
      data: widget.hostMediaQuery,
      child: Theme(
        data: _resolveTheme(),
        child: FocusScope(
          node: _focusScopeNode,
          autofocus: true,
          child: ScaffoldMessenger(
            child: HeroControllerScope.none(
              child: Navigator(
                key: widget.navigatorKey,
                onGenerateRoute: (settings) {
                  return MaterialPageRoute<void>(
                    settings: settings,
                    builder: widget.inspectorBuilder,
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
