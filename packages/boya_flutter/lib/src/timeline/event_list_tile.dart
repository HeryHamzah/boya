import 'package:boya_core/boya_core.dart';
// ignore: deprecated_member_use, keeps compatibility with flutter: '>=3.27.0'.
import 'package:flutter/material.dart';

import '../theme/boya_theme.dart';
import '../utils/boya_formatters.dart';

/// Compact 2-row timeline entry with a `3dp` left category accent bar.
final class EventListTile extends StatelessWidget {
  /// Creates a dense timeline list item for [event].
  const EventListTile({
    required this.event,
    required this.slowRequestThreshold,
    required this.onTap,
    this.isSelected = false,
    this.searchQuery = '',
    super.key,
  });

  /// Event rendered by this row.
  final BoyaEvent event;

  /// Threshold above which completed HTTP requests display an amber clock icon.
  final Duration slowRequestThreshold;

  /// Callback invoked when the user taps the row.
  final VoidCallback onTap;

  /// Whether this row is currently selected in master-detail split mode.
  final bool isSelected;

  /// Active search term highlighted inside the row title.
  final String searchQuery;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<BoyaColors>() ??
        (theme.brightness == Brightness.dark
            ? const BoyaColors.dark()
            : const BoyaColors.light());
    final colorScheme = theme.colorScheme;
    final muted = colorScheme.onSurface.withValues(alpha: 0.68);
    final accent = _categoryAccent(event, colors);

    final rowBg = isSelected
        ? colorScheme.primary.withValues(alpha: 0.14)
        : Colors.transparent;

    return Material(
      color: rowBg,
      child: InkWell(
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: accent, width: 3),
              bottom: BorderSide(color: theme.dividerColor, width: 1),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    _buildPrimaryBadge(context, colors, accent),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _HighlightedText(
                        text: _primaryTitle(event),
                        query: searchQuery,
                        style: BoyaTheme.monoStyle(
                          context,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    ..._trailingAnomalies(colors),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  _secondarySummary(event),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: BoyaTheme.monoStyle(
                    context,
                    fontSize: 11,
                    color: muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Color _categoryAccent(BoyaEvent event, BoyaColors colors) {
    return switch (event) {
      HttpBoyaEvent() => colors.categoryHttp,
      ErrorBoyaEvent() => colors.categoryError,
      StateBoyaEvent() => colors.categoryState,
      RouteBoyaEvent() => colors.categoryRoute,
      LogBoyaEvent() => colors.categoryLog,
    };
  }

  Widget _buildPrimaryBadge(
    BuildContext context,
    BoyaColors colors,
    Color categoryAccent,
  ) {
    final brightness = Theme.of(context).brightness;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    if (event case final HttpBoyaEvent http) {
      final statusColor = _httpStatusColor(http, colors);
      final statusLabel =
          http.statusCode?.toString() ?? (http.isCompleted ? 'ERR' : '...');
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _BadgePill(
            label: http.method,
            background: categoryAccent.withValues(alpha: 0.16),
            foreground:
                brightness == Brightness.dark ? categoryAccent : onSurface,
          ),
          const SizedBox(width: 4),
          _BadgePill(
            label: statusLabel,
            background: statusColor.withValues(alpha: 0.18),
            foreground: statusColor,
          ),
        ],
      );
    }

    final label = switch (event) {
      ErrorBoyaEvent() => 'ERROR',
      StateBoyaEvent() => 'STATE',
      RouteBoyaEvent(:final action) => action.name.toUpperCase(),
      LogBoyaEvent(:final level) => level.name.toUpperCase(),
      HttpBoyaEvent() => 'HTTP',
    };
    final foreground = brightness == Brightness.dark
        ? categoryAccent
        : (event is ErrorBoyaEvent ? colors.httpServerError : onSurface);
    return _BadgePill(
      label: label,
      background: categoryAccent.withValues(alpha: 0.16),
      foreground: foreground,
    );
  }

  Color _httpStatusColor(HttpBoyaEvent http, BoyaColors colors) {
    if (!http.isCompleted) {
      return colors.httpPending;
    }
    final code = http.statusCode;
    if (code == null || code >= 500) {
      return colors.httpServerError;
    }
    if (code >= 400) {
      return colors.httpClientError;
    }
    if (code >= 300) {
      return colors.httpRedirect;
    }
    return colors.httpSuccess;
  }

  List<Widget> _trailingAnomalies(BoyaColors colors) {
    if (event case final HttpBoyaEvent http) {
      if (!http.isCompleted) {
        return const <Widget>[
          SizedBox(width: 6),
          SizedBox(
            width: 12,
            height: 12,
            child: CircularProgressIndicator(strokeWidth: 1.5),
          ),
        ];
      }
      final duration = http.durationMs;
      if (duration != null && duration > slowRequestThreshold.inMilliseconds) {
        return <Widget>[
          const SizedBox(width: 6),
          Icon(
            Icons.schedule,
            size: 14,
            color: colors.httpClientError,
          ),
        ];
      }
    }
    return const <Widget>[];
  }

  String _primaryTitle(BoyaEvent event) {
    return switch (event) {
      HttpBoyaEvent(:final url) => url.path.isEmpty
          ? url.host
          : '${url.path}${url.hasQuery ? '?${decodeRedactedQueryValue(url.query)}' : ''}',
      ErrorBoyaEvent(:final error) => _singleLine(error),
      StateBoyaEvent(:final targetName, :final eventName) =>
        eventName == null ? targetName : '$targetName • $eventName',
      RouteBoyaEvent(:final routeName, :final previousRouteName) =>
        '${previousRouteName ?? '∅'} → ${routeName ?? '∅'}',
      LogBoyaEvent(:final message) => _singleLine(message),
    };
  }

  String _secondarySummary(BoyaEvent event) {
    final ts = formatTimestamp(event.timestampUtc);
    return switch (event) {
      HttpBoyaEvent(
        :final durationMs,
        :final responseBody,
        :final url,
      ) =>
        '$ts • ${formatDuration(durationMs)} • '
            '${formatBytes(responseBody?.originalByteLength ?? responseBody?.capturedByteLength)}'
            '${url.host.isNotEmpty ? ' • ${url.host}' : ''}',
      ErrorBoyaEvent(:final source) => '$ts • ${source.name}',
      StateBoyaEvent(:final previousState, :final nextState) =>
        '$ts • ${_singleLine(previousState ?? '∅')} → ${_singleLine(nextState ?? '∅')}',
      RouteBoyaEvent(:final routeType, :final navigatorScope) =>
        '$ts • ${routeType.name.toUpperCase()}'
            '${navigatorScope == null ? '' : ' • $navigatorScope'}',
      LogBoyaEvent(:final tag) => tag == null ? ts : '$ts • $tag',
    };
  }

  String _singleLine(String value) {
    return value.replaceAll('\n', ' ').trim();
  }
}

final class _BadgePill extends StatelessWidget {
  const _BadgePill({
    required this.label,
    required this.background,
    required this.foreground,
  });

  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: BoyaTheme.monoStyle(
          context,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: foreground,
        ),
      ),
    );
  }
}

final class _HighlightedText extends StatelessWidget {
  const _HighlightedText({
    required this.text,
    required this.query,
    required this.style,
  });

  final String text;
  final String query;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) {
      return Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }

    final lower = text.toLowerCase();
    final spans = <TextSpan>[];
    final highlightColor =
        Theme.of(context).colorScheme.primary.withValues(alpha: 0.30);
    var start = 0;

    while (start < text.length) {
      final index = lower.indexOf(needle, start);
      if (index < 0) {
        spans.add(TextSpan(text: text.substring(start)));
        break;
      }
      if (index > start) {
        spans.add(TextSpan(text: text.substring(start, index)));
      }
      final matchEnd = index + needle.length;
      spans.add(
        TextSpan(
          text: text.substring(index, matchEnd),
          style: TextStyle(
            backgroundColor: highlightColor,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
      start = matchEnd;
    }

    return Text.rich(
      TextSpan(style: style, children: spans),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}
