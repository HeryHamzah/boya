import 'dart:async';

import 'package:boya_core/boya_core.dart';
// ignore: deprecated_member_use, keeps compatibility with flutter: '>=3.27.0'.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/boya_theme.dart';
import '../utils/boya_formatters.dart';

BoyaColors _resolveColors(BuildContext context) {
  final theme = Theme.of(context);
  return theme.extension<BoyaColors>() ??
      (theme.brightness == Brightness.dark
          ? const BoyaColors.dark()
          : const BoyaColors.light());
}

Scaffold _detailScaffold({
  required BuildContext context,
  required String title,
  required Widget body,
}) {
  final canPop = ModalRoute.of(context)?.canPop ?? false;
  return Scaffold(
    appBar: canPop
        ? AppBar(
            toolbarHeight: 44,
            title: Text(
              title,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
          )
        : null,
    body: body,
  );
}

/// Detail view for an [ErrorBoyaEvent].
final class ErrorDetailView extends StatelessWidget {
  /// Creates an error detail view displaying [event].
  const ErrorDetailView({required this.event, super.key});

  /// Error event to render.
  final ErrorBoyaEvent event;

  Future<void> _copyStackTrace(BuildContext context) async {
    final text = event.stackTrace ?? event.error;
    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Stack trace copied to clipboard'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = _resolveColors(context);
    final stack = event.stackTrace;
    return _detailScaffold(
      context: context,
      title: 'Error Detail',
      body: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                _TagBadge(
                  label: 'ERROR',
                  color: colors.httpServerError,
                ),
                _TagBadge(
                  label: event.source.name,
                  color: colors.categoryError,
                ),
                Text(
                  formatTimestamp(event.timestampUtc),
                  style: BoyaTheme.monoStyle(
                    context,
                    fontSize: 11,
                    color: Theme.of(context)
                        .colorScheme
                        .onSurface
                        .withValues(alpha: 0.72),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 160),
              child: SelectionArea(
                child: SingleChildScrollView(
                  child: Text(
                    event.error,
                    style: BoyaTheme.monoStyle(
                      context,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: <Widget>[
                const Text(
                  'Stack Trace',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                TextButton.icon(
                  key: const Key('boya_error_copy_stack'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => unawaited(_copyStackTrace(context)),
                  icon: const Icon(Icons.copy, size: 14),
                  label: const Text(
                    'Copy Stack Trace',
                    style: TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Theme.of(context)
                      .colorScheme
                      .surfaceContainerHighest
                      .withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: SelectionArea(
                  child: SingleChildScrollView(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Text(
                        stack ?? 'No stack trace captured.',
                        style: BoyaTheme.monoStyle(context, fontSize: 12),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Detail view for a [StateBoyaEvent] (stacked narrow, side-by-side wide).
final class StateDetailView extends StatelessWidget {
  /// Creates a state transition detail view displaying [event].
  const StateDetailView({required this.event, super.key});

  /// State transition event to render.
  final StateBoyaEvent event;

  @override
  Widget build(BuildContext context) {
    final colors = _resolveColors(context);
    final prevBlock = _LabeledMonoBlock(
      label: 'Previous State',
      value: event.previousState ?? '—',
    );
    final nextBlock = _LabeledMonoBlock(
      label: 'Next State',
      value: event.nextState ?? '—',
    );

    return _detailScaffold(
      context: context,
      title: event.targetName,
      body: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                _TagBadge(
                  label: event.observerType.name.toUpperCase(),
                  color: colors.categoryState,
                ),
                Text(
                  event.targetName,
                  style: BoyaTheme.monoStyle(
                    context,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  formatTimestamp(event.timestampUtc),
                  style: BoyaTheme.monoStyle(
                    context,
                    fontSize: 11,
                    color: Theme.of(context)
                        .colorScheme
                        .onSurface
                        .withValues(alpha: 0.72),
                  ),
                ),
              ],
            ),
            if (event.eventName != null) ...<Widget>[
              const SizedBox(height: 8),
              _LabeledMonoBlock(
                label: 'Trigger Event',
                value: event.eventName!,
              ),
            ],
            const SizedBox(height: 10),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth >= 720) {
                    return Row(
                      key: const Key('boya_state_side_by_side'),
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Expanded(
                          child: SingleChildScrollView(child: prevBlock),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: SingleChildScrollView(child: nextBlock),
                        ),
                      ],
                    );
                  }
                  return SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        prevBlock,
                        const SizedBox(height: 8),
                        nextBlock,
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Detail view for a [RouteBoyaEvent].
final class RouteDetailView extends StatelessWidget {
  /// Creates a navigation transition detail view displaying [event].
  const RouteDetailView({required this.event, super.key});

  /// Route event to render.
  final RouteBoyaEvent event;

  @override
  Widget build(BuildContext context) {
    final colors = _resolveColors(context);
    final transition =
        '${event.previousRouteName ?? '∅'} → ${event.routeName ?? '∅'}';

    return _detailScaffold(
      context: context,
      title: 'Route Detail',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                _TagBadge(
                  label: event.action.name.toUpperCase(),
                  color: colors.categoryRoute,
                ),
                _TagBadge(
                  label: event.routeType.name.toUpperCase(),
                  color: colors.categoryLog,
                ),
                if (event.navigatorScope != null)
                  _TagBadge(
                    label: event.navigatorScope!,
                    color: colors.categoryHttp,
                  ),
                Text(
                  formatTimestamp(event.timestampUtc),
                  style: BoyaTheme.monoStyle(
                    context,
                    fontSize: 11,
                    color: Theme.of(context)
                        .colorScheme
                        .onSurface
                        .withValues(alpha: 0.72),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _LabeledMonoBlock(label: 'Transition', value: transition),
            if (event.arguments != null) ...<Widget>[
              const SizedBox(height: 8),
              _LabeledMonoBlock(
                label: 'Arguments (Redacted)',
                value: event.arguments!,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Detail view for a [LogBoyaEvent].
final class LogDetailView extends StatelessWidget {
  /// Creates a structured log detail view displaying [event].
  const LogDetailView({required this.event, super.key});

  /// Log event to render.
  final LogBoyaEvent event;

  @override
  Widget build(BuildContext context) {
    final colors = _resolveColors(context);
    final metadata = event.metadata;
    final levelColor = switch (event.level) {
      BoyaEventLevel.error || BoyaEventLevel.critical => colors.httpServerError,
      BoyaEventLevel.warning => colors.httpClientError,
      _ => colors.categoryLog,
    };

    return _detailScaffold(
      context: context,
      title: 'Log Detail',
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                _TagBadge(
                  label: event.level.name.toUpperCase(),
                  color: levelColor,
                ),
                if (event.tag != null)
                  _TagBadge(
                    label: event.tag!,
                    color: colors.categoryHttp,
                  ),
                Text(
                  formatTimestamp(event.timestampUtc),
                  style: BoyaTheme.monoStyle(
                    context,
                    fontSize: 11,
                    color: Theme.of(context)
                        .colorScheme
                        .onSurface
                        .withValues(alpha: 0.72),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _LabeledMonoBlock(label: 'Message', value: event.message),
            if (metadata != null && metadata.isNotEmpty) ...<Widget>[
              const SizedBox(height: 10),
              const Text(
                'Metadata',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              SelectionArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    for (final entry in metadata.entries) ...<Widget>[
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Flexible(
                              flex: 2,
                              child: Text(
                                entry.key,
                                style: BoyaTheme.monoStyle(
                                  context,
                                  fontSize: 12,
                                  color: colors.jsonKey,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 3,
                              child:
                                  _metadataValue(context, entry.value, colors),
                            ),
                          ],
                        ),
                      ),
                      const Divider(height: 1),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _metadataValue(
    BuildContext context,
    Object? value,
    BoyaColors colors,
  ) {
    final text = value?.toString() ?? 'null';
    final isRedacted = text == BoyaConstants.redactedValue;
    return Text(
      text,
      style: BoyaTheme.monoStyle(
        context,
        fontSize: 12,
        color: isRedacted ? colors.redactedMuted : null,
      ).copyWith(
        fontStyle: isRedacted ? FontStyle.italic : FontStyle.normal,
      ),
    );
  }
}

final class _TagBadge extends StatelessWidget {
  const _TagBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: BoyaTheme.monoStyle(
          context,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: isDark ? color : Theme.of(context).colorScheme.onSurface,
        ),
      ),
    );
  }
}

final class _LabeledMonoBlock extends StatelessWidget {
  const _LabeledMonoBlock({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          label,
          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Theme.of(context)
                .colorScheme
                .surfaceContainerHighest
                .withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(6),
          ),
          child: SelectionArea(
            child: Text(
              value,
              style: BoyaTheme.monoStyle(context, fontSize: 12),
            ),
          ),
        ),
      ],
    );
  }
}
