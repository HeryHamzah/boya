// Keep `flutter/material.dart` while supporting Flutter >=3.27.0 (v3.47+ moved
// Material widgets to `package:material_ui/material_ui.dart`).
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Launches the placeholder Boya example application.
void main() {
  runApp(const BoyaExampleApp());
}

/// Placeholder root widget for the integrated Boya example application.
class BoyaExampleApp extends StatelessWidget {
  /// Creates a [BoyaExampleApp].
  const BoyaExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      home: Scaffold(
        body: Center(
          child: Text('Boya Example'),
        ),
      ),
    );
  }
}
