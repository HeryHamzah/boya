import 'dart:async';

import 'package:boya_core/boya_core.dart';
// ignore: deprecated_member_use, keeps compatibility with flutter: '>=3.27.0'.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/boya_theme.dart';
import '../utils/boya_formatters.dart';
import '../widgets/boya_json_viewer.dart';

/// Detailed inspector screen for an [HttpBoyaEvent].
///
/// Displays a sticky summary header with expandable selectable URL, quick
/// clipboard actions (**Copy cURL**, **Copy URL**, **Copy Summary**), and
/// three tabs: `Overview`, `Request`, and `Response`.
final class HttpDetailScreen extends StatefulWidget {
  /// Creates an HTTP detail screen displaying [event].
  const HttpDetailScreen({
    required this.event,
    super.key,
  });

  /// HTTP event to inspect.
  final HttpBoyaEvent event;

  @override
  State<HttpDetailScreen> createState() => _HttpDetailScreenState();
}

final class _HttpDetailScreenState extends State<HttpDetailScreen> {
  bool _isUrlExpanded = false;

  BoyaColors _colors(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<BoyaColors>() ??
        (theme.brightness == Brightness.dark
            ? const BoyaColors.dark()
            : const BoyaColors.light());
  }

  Color _statusColor(HttpBoyaEvent http, BoyaColors colors) {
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

  Future<void> _copyCurl() async {
    final event = widget.event;
    final curl = await BoyaCompute.buildCurlCommand(event);
    await Clipboard.setData(ClipboardData(text: curl));
    if (!mounted) {
      return;
    }
    final isPending = event.requestBody?.status == BoyaBodyStatus.pending;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          isPending
              ? 'cURL copied (warning: request body pending — -d omitted)'
              : 'cURL copied to clipboard',
        ),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  Future<void> _copyUrl() async {
    await Clipboard.setData(ClipboardData(text: widget.event.url.toString()));
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('URL copied to clipboard'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  Future<void> _copySummary() async {
    final summary =
        await BoyaCompute.buildTextSummary(<BoyaEvent>[widget.event]);
    await Clipboard.setData(ClipboardData(text: summary));
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Summary copied to clipboard'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final event = widget.event;
    final canPop = ModalRoute.of(context)?.canPop ?? false;
    final colors = _colors(context);
    final statusColor = _statusColor(event, colors);

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: canPop
            ? AppBar(
                toolbarHeight: 44,
                title: Text(
                  '${event.method} ${event.url.path.isEmpty ? event.url.host : event.url.path}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: BoyaTheme.monoStyle(context, fontSize: 13),
                ),
              )
            : null,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _buildStickyHeader(context, event, colors, statusColor),
            _buildQuickActions(context),
            const TabBar(
              tabs: <Widget>[
                Tab(height: 36, text: 'Overview'),
                Tab(height: 36, text: 'Request'),
                Tab(height: 36, text: 'Response'),
              ],
            ),
            const Divider(height: 1),
            Expanded(
              child: TabBarView(
                children: <Widget>[
                  _buildOverviewTab(context, event),
                  _buildRequestTab(context, event, colors),
                  _buildResponseTab(context, event, colors),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStickyHeader(
    BuildContext context,
    HttpBoyaEvent event,
    BoyaColors colors,
    Color statusColor,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    final statusLabel =
        event.statusCode?.toString() ?? (event.isCompleted ? 'ERR' : 'PENDING');
    final sizeBytes = event.responseBody?.originalByteLength ??
        event.responseBody?.capturedByteLength;

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.35),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              _HeaderBadge(
                label: event.method,
                background: colors.categoryHttp.withValues(alpha: 0.16),
                foreground: brightness == Brightness.dark
                    ? colors.categoryHttp
                    : scheme.onSurface,
              ),
              _HeaderBadge(
                label: statusLabel,
                background: statusColor.withValues(alpha: 0.18),
                foreground: statusColor,
              ),
              Text(
                formatDuration(event.durationMs),
                style: BoyaTheme.monoStyle(
                  context,
                  fontSize: 11,
                  color: scheme.onSurface.withValues(alpha: 0.78),
                ),
              ),
              Text(
                '• ${formatBytes(sizeBytes)}',
                style: BoyaTheme.monoStyle(
                  context,
                  fontSize: 11,
                  color: scheme.onSurface.withValues(alpha: 0.78),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          InkWell(
            onTap: () => setState(() => _isUrlExpanded = !_isUrlExpanded),
            child: SelectionArea(
              child: Text(
                decodeRedactedQueryValue(event.url.toString()),
                maxLines: _isUrlExpanded ? null : 2,
                overflow: _isUrlExpanded
                    ? TextOverflow.visible
                    : TextOverflow.ellipsis,
                style: BoyaTheme.monoStyle(context, fontSize: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickActions(BuildContext context) {
    final style = TextButton.styleFrom(
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      minimumSize: Size.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: Theme.of(context).dividerColor),
          bottom: BorderSide(color: Theme.of(context).dividerColor),
        ),
      ),
      child: Wrap(
        spacing: 4,
        children: <Widget>[
          TextButton.icon(
            key: const Key('boya_http_copy_curl'),
            style: style,
            onPressed: () => unawaited(_copyCurl()),
            icon: const Icon(Icons.terminal, size: 14),
            label: const Text('Copy cURL', style: TextStyle(fontSize: 12)),
          ),
          TextButton.icon(
            key: const Key('boya_http_copy_url'),
            style: style,
            onPressed: () => unawaited(_copyUrl()),
            icon: const Icon(Icons.link, size: 14),
            label: const Text('Copy URL', style: TextStyle(fontSize: 12)),
          ),
          TextButton.icon(
            key: const Key('boya_http_copy_summary'),
            style: style,
            onPressed: () => unawaited(_copySummary()),
            icon: const Icon(Icons.copy_all_outlined, size: 14),
            label: const Text('Copy Summary', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }

  Widget _buildOverviewTab(BuildContext context, HttpBoyaEvent event) {
    final rows = <(String, String)>[
      ('Method', event.method),
      ('URL', decodeRedactedQueryValue(event.url.toString())),
      (
        'Status',
        event.statusCode?.toString() ??
            (event.isCompleted ? 'Error' : 'Pending'),
      ),
      ('Started', formatTimestamp(event.timestampUtc)),
      ('Duration', formatDuration(event.durationMs)),
      (
        'Request Body',
        event.requestBody == null
            ? 'None'
            : '${bodyStatusLabel(event.requestBody!.status)} '
                '(${formatBytes(event.requestBody!.originalByteLength ?? event.requestBody!.capturedByteLength)})',
      ),
      (
        'Response Body',
        event.responseBody == null
            ? 'None'
            : '${bodyStatusLabel(event.responseBody!.status)} '
                '(${formatBytes(event.responseBody!.originalByteLength ?? event.responseBody!.capturedByteLength)})',
      ),
      if (event.errorMessage != null) ('Error', event.errorMessage!),
    ];

    return SelectionArea(
      child: ListView.separated(
        padding: const EdgeInsets.all(10),
        itemCount: rows.length,
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final (label, value) = rows[index];
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SizedBox(
                  width: 112,
                  child: Text(
                    label,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
                Expanded(
                  child: Text(
                    value,
                    style: BoyaTheme.monoStyle(context, fontSize: 12),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildRequestTab(
    BuildContext context,
    HttpBoyaEvent event,
    BoyaColors colors,
  ) {
    final queryEntries = event.queryParameters.entries
        .map(
          (entry) => MapEntry<String, Object?>(
            entry.key,
            entry.value.length == 1
                ? decodeRedactedQueryValue(entry.value.single)
                : entry.value.map(decodeRedactedQueryValue).toList(),
          ),
        )
        .toList(growable: false);

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (queryEntries.isNotEmpty)
            ExpansionTile(
              initiallyExpanded: true,
              tilePadding: const EdgeInsets.symmetric(horizontal: 10),
              title: Text(
                'Query Parameters (${queryEntries.length})',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              children: <Widget>[
                _KeyValueTable(entries: queryEntries, colors: colors),
              ],
            ),
          ExpansionTile(
            initiallyExpanded: true,
            tilePadding: const EdgeInsets.symmetric(horizontal: 10),
            title: Text(
              'Headers (${event.requestHeaders.length})',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            children: <Widget>[
              _KeyValueTable(
                entries: event.requestHeaders.entries.toList(growable: false),
                colors: colors,
              ),
            ],
          ),
          ExpansionTile(
            initiallyExpanded: true,
            tilePadding: const EdgeInsets.symmetric(horizontal: 10),
            title: const Text(
              'Body',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            children: <Widget>[
              BoyaJsonViewer(payload: event.requestBody),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildResponseTab(
    BuildContext context,
    HttpBoyaEvent event,
    BoyaColors colors,
  ) {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          ExpansionTile(
            initiallyExpanded: true,
            tilePadding: const EdgeInsets.symmetric(horizontal: 10),
            title: Text(
              'Headers (${event.responseHeaders.length})',
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            children: <Widget>[
              _KeyValueTable(
                entries: event.responseHeaders.entries.toList(growable: false),
                colors: colors,
              ),
            ],
          ),
          ExpansionTile(
            initiallyExpanded: true,
            tilePadding: const EdgeInsets.symmetric(horizontal: 10),
            title: const Text(
              'Body',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
            ),
            children: <Widget>[
              BoyaJsonViewer(payload: event.responseBody),
            ],
          ),
        ],
      ),
    );
  }
}

final class _HeaderBadge extends StatelessWidget {
  const _HeaderBadge({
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
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: BoyaTheme.monoStyle(
          context,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: foreground,
        ),
      ),
    );
  }
}

final class _KeyValueTable extends StatelessWidget {
  const _KeyValueTable({
    required this.entries,
    required this.colors,
  });

  final List<MapEntry<String, Object?>> entries;
  final BoyaColors colors;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        child: Text(
          'None',
          style: BoyaTheme.monoStyle(
            context,
            fontSize: 12,
            color:
                Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
          ),
        ),
      );
    }

    return SelectionArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (final entry in entries) ...<Widget>[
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
                      child: _buildValueText(context, entry.value),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildValueText(BuildContext context, Object? value) {
    final stringValue = switch (value) {
      List<dynamic> list => list.join(', '),
      null => 'null',
      _ => value.toString(),
    };
    final isRedacted = stringValue == BoyaConstants.redactedValue;
    return Text(
      stringValue,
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
