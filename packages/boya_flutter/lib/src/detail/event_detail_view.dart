import 'package:boya_core/boya_core.dart';
// ignore: deprecated_member_use, keeps compatibility with flutter: '>=3.27.0'.
import 'package:flutter/material.dart';

import 'http_detail_screen.dart';
import 'non_http_detail_screens.dart';

/// Dispatches any sealed [BoyaEvent] to its matching inspector detail view.
final class EventDetailView extends StatelessWidget {
  /// Creates a detail view for [event].
  const EventDetailView({
    required this.event,
    super.key,
  });

  /// Event to inspect.
  final BoyaEvent event;

  @override
  Widget build(BuildContext context) {
    return switch (event) {
      final HttpBoyaEvent http => HttpDetailScreen(event: http),
      final ErrorBoyaEvent error => ErrorDetailView(event: error),
      final StateBoyaEvent state => StateDetailView(event: state),
      final RouteBoyaEvent route => RouteDetailView(event: route),
      final LogBoyaEvent log => LogDetailView(event: log),
    };
  }
}
