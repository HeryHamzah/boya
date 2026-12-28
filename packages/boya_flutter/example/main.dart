import 'package:boya_core/boya_core.dart';
import 'package:boya_flutter/boya_flutter.dart';
import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use, keeps compatibility with flutter: '>=3.27.0'.
import 'package:flutter/material.dart';

/// Minimal integration example for `boya_flutter`.
void main() {
  final controller = Boya.init(
    config: const BoyaConfig(enabled: kDebugMode),
  );
  BoyaErrorHandler.install(controller);
  runApp(BoyaExampleApp(controller: controller));
}

/// Sample host application wrapped with [BoyaOverlay].
final class BoyaExampleApp extends StatelessWidget {
  /// Creates the sample application.
  const BoyaExampleApp({required this.controller, super.key});

  /// Active Boya controller instance.
  final BoyaController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorObservers: <NavigatorObserver>[
        BoyaRouteObserver(controller: controller, navigatorScope: 'root'),
      ],
      builder: (context, child) => BoyaOverlay(
        controller: controller,
        child: child ?? const SizedBox.shrink(),
      ),
      home: Scaffold(
        appBar: AppBar(title: const Text('Boya Flutter Example')),
        body: Center(
          child: ElevatedButton(
            onPressed: () => controller.info('Button tapped', tag: 'ui'),
            child: const Text('Log Event'),
          ),
        ),
      ),
    );
  }
}
