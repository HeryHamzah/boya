import 'dart:async';
import 'dart:convert';

import 'package:boya_core/boya_core.dart';
// ignore: deprecated_member_use, keeps compatibility with flutter: '>=3.27.0'.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/boya_theme.dart';
import '../utils/boya_formatters.dart';

Object? _tryDecodeJsonContainer(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) {
    return null;
  }
  final first = trimmed.codeUnitAt(0);
  if (first != 0x7B /* { */ && first != 0x5B /* [ */) {
    return null;
  }
  try {
    final decoded = jsonDecode(trimmed);
    if (decoded is Map<dynamic, dynamic> || decoded is List<dynamic>) {
      return decoded;
    }
  } on FormatException {
    return null;
  }
  return null;
}

String _safeJsonEncode(Object? value) {
  try {
    return jsonEncode(value);
  } catch (_) {
    return value.toString();
  }
}

String _escapePathSegment(String key) {
  return key
      .replaceAll('~', '~0')
      .replaceAll('.', '~1')
      .replaceAll('[', '~2')
      .replaceAll(']', '~3');
}

/// Collapsible, lazy-rendered JSON tree and raw text viewer for HTTP bodies.
///
/// Uses [ListView.builder] over only currently expanded nodes so large payloads
/// stay responsive. Strings exceeding [isolateThresholdBytes] are parsed and
/// pretty-printed through [BoyaCompute]. Non-JSON payloads fall back to raw
/// selectable monospace text.
final class BoyaJsonViewer extends StatefulWidget {
  /// Creates a viewer rendering [payload].
  const BoyaJsonViewer({
    required this.payload,
    this.isolateThresholdBytes = BoyaConstants.isolateThresholdBytes,
    super.key,
  });

  /// Payload to render, or `null` when the request or response has no body.
  final BoyaPayload? payload;

  /// Byte threshold above which decoding and pretty-printing use [BoyaCompute].
  final int isolateThresholdBytes;

  @override
  State<BoyaJsonViewer> createState() => _BoyaJsonViewerState();
}

final class _BoyaJsonViewerState extends State<BoyaJsonViewer> {
  final Set<String> _expandedPaths = <String>{r'$'};
  Object? _parsedRoot;
  String? _rawText;
  String? _prettyText;
  bool _isLargeStructured = false;
  bool _isParsing = false;
  bool _isFormattingRaw = false;
  bool _showRaw = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _loadPayload();
  }

  @override
  void didUpdateWidget(covariant BoyaJsonViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.payload, widget.payload) ||
        oldWidget.isolateThresholdBytes != widget.isolateThresholdBytes) {
      _expandedPaths
        ..clear()
        ..add(r'$');
      _loadPayload();
    }
  }

  void _loadPayload() {
    final generation = ++_generation;
    _parsedRoot = null;
    _prettyText = null;
    _rawText = null;
    _isLargeStructured = false;
    _isParsing = false;
    _isFormattingRaw = false;
    _showRaw = false;

    final payload = widget.payload;
    if (payload == null || payload.status != BoyaBodyStatus.captured) {
      return;
    }

    final data = payload.data;
    if (data == null) {
      _rawText = (payload.originalByteLength ?? 0) == 0 ? '' : 'null';
      _showRaw = true;
      return;
    }

    if (data is Map<dynamic, dynamic> || data is List<dynamic>) {
      _parsedRoot = data;
      final byteHint = payload.originalByteLength ?? payload.capturedByteLength;
      _isLargeStructured = byteHint > widget.isolateThresholdBytes;
      // Encode lazily on Raw toggle or Copy All to avoid main-thread stalls.
      return;
    }

    final text = data is String ? data : data.toString();
    _rawText = text;
    final byteLength = utf8ByteLength(text);
    _isLargeStructured = byteLength > widget.isolateThresholdBytes;

    if (!_isLargeStructured) {
      final decoded = _tryDecodeJsonContainer(text);
      if (decoded != null) {
        _parsedRoot = decoded;
        _prettyText = const JsonEncoder.withIndent('  ').convert(decoded);
      } else {
        _showRaw = true;
      }
      return;
    }

    _isParsing = true;
    unawaited(_parseLargePayload(generation, text));
  }

  Future<void> _parseLargePayload(int generation, String text) async {
    final decoded = await BoyaCompute.run<String, Object?>(
      _tryDecodeJsonContainer,
      text,
    );
    if (!mounted || generation != _generation) {
      return;
    }
    setState(() {
      _isParsing = false;
      _parsedRoot = decoded;
      if (decoded == null) {
        _showRaw = true;
      }
    });
  }

  Future<void> _ensurePrettyText() async {
    final parsed = _parsedRoot;
    if (parsed == null || _prettyText != null || _isFormattingRaw) {
      return;
    }
    final generation = _generation;
    if (!_isLargeStructured) {
      setState(() {
        try {
          _prettyText = const JsonEncoder.withIndent('  ').convert(parsed);
        } catch (_) {
          _prettyText = parsed.toString();
        }
      });
      return;
    }
    setState(() => _isFormattingRaw = true);
    final formatted = await BoyaCompute.buildPrettyJson(parsed);
    if (!mounted || generation != _generation) {
      return;
    }
    setState(() {
      _isFormattingRaw = false;
      _prettyText = formatted;
    });
  }

  Future<void> _copyAll() async {
    final cached = _rawText;
    final String text;
    if (cached != null) {
      text = cached;
    } else if (_parsedRoot != null) {
      if (_isLargeStructured) {
        text = await BoyaCompute.run<Object?, String>(
          _safeJsonEncode,
          _parsedRoot,
        );
      } else {
        text = _safeJsonEncode(_parsedRoot);
      }
      _rawText = text;
    } else {
      text = '';
    }
    await _copyText(text, 'Body');
  }

  void _toggleExpand(String path) {
    setState(() {
      if (!_expandedPaths.remove(path)) {
        _expandedPaths.add(path);
      }
    });
  }

  Future<void> _copyText(String value, String label) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label copied'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  String _encodeNodeValue(Object? value) {
    if (value is String) {
      return value;
    }
    try {
      return jsonEncode(value);
    } catch (_) {
      return value.toString();
    }
  }

  List<_JsonTreeRow> _flattenTree(Object? root) {
    final rows = <_JsonTreeRow>[];

    void visit(String path, String? keyLabel, Object? value, int depth) {
      if (value is Map<dynamic, dynamic>) {
        final isExpanded = _expandedPaths.contains(path);
        rows.add(
          _JsonTreeRow(
            path: path,
            keyLabel: keyLabel,
            value: value,
            depth: depth,
            isContainer: true,
            isExpanded: isExpanded,
            summary: '{ ${value.length} keys }',
          ),
        );
        if (isExpanded) {
          for (final entry in value.entries) {
            final childKey = entry.key.toString();
            visit(
              '$path.${_escapePathSegment(childKey)}',
              childKey,
              entry.value,
              depth + 1,
            );
          }
        }
        return;
      }

      if (value is List<dynamic>) {
        final isExpanded = _expandedPaths.contains(path);
        rows.add(
          _JsonTreeRow(
            path: path,
            keyLabel: keyLabel,
            value: value,
            depth: depth,
            isContainer: true,
            isExpanded: isExpanded,
            summary: '[ ${value.length} items ]',
          ),
        );
        if (isExpanded) {
          for (var i = 0; i < value.length; i++) {
            visit('$path[$i]', '[$i]', value[i], depth + 1);
          }
        }
        return;
      }

      rows.add(
        _JsonTreeRow(
          path: path,
          keyLabel: keyLabel,
          value: value,
          depth: depth,
          isContainer: false,
          isExpanded: false,
        ),
      );
    }

    visit(r'$', null, root, 0);
    return rows;
  }

  BoyaColors _colors(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<BoyaColors>() ??
        (theme.brightness == Brightness.dark
            ? const BoyaColors.dark()
            : const BoyaColors.light());
  }

  @override
  Widget build(BuildContext context) {
    final payload = widget.payload;
    if (payload == null) {
      return const _MutedMessage(label: 'No body');
    }

    return switch (payload.status) {
      BoyaBodyStatus.pending => const _PendingBanner(),
      BoyaBodyStatus.failed => _ErrorBanner(
          reason: payload.errorReason ?? 'Unknown error',
        ),
      BoyaBodyStatus.skippedBinary => _SkippedBinaryBanner(
          contentType: payload.contentType,
          originalByteLength: payload.originalByteLength,
        ),
      BoyaBodyStatus.captured => _buildCaptured(context, payload),
    };
  }

  Widget _buildCaptured(BuildContext context, BoyaPayload payload) {
    if (payload.data == null && (payload.originalByteLength ?? 0) == 0) {
      return const _MutedMessage(label: 'No body');
    }

    final colors = _colors(context);
    final hasTree = _parsedRoot != null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final content = _isParsing
            ? const _PendingBanner(label: 'Parsing payload...')
            : (_showRaw || !hasTree
                ? _buildRawView(context)
                : _buildTreeView(context, colors));

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: constraints.hasBoundedHeight
              ? MainAxisSize.max
              : MainAxisSize.min,
          children: <Widget>[
            if (payload.isTruncated)
              _TruncationWarningBanner(
                capturedByteLength: payload.capturedByteLength,
                originalByteLength: payload.originalByteLength,
              ),
            _buildToolbar(context, hasTree: hasTree),
            if (constraints.hasBoundedHeight)
              Expanded(child: content)
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 420),
                child: content,
              ),
          ],
        );
      },
    );
  }

  Widget _buildToolbar(BuildContext context, {required bool hasTree}) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        border: Border(
          bottom: BorderSide(color: Theme.of(context).dividerColor),
        ),
      ),
      child: Row(
        children: <Widget>[
          if (hasTree) ...<Widget>[
            _ModeToggleChip(
              key: const Key('boya_json_tree_toggle'),
              label: 'Tree',
              selected: !_showRaw,
              onTap: () => setState(() => _showRaw = false),
            ),
            const SizedBox(width: 6),
            _ModeToggleChip(
              key: const Key('boya_json_raw_toggle'),
              label: 'Raw',
              selected: _showRaw,
              onTap: () {
                setState(() => _showRaw = true);
                unawaited(_ensurePrettyText());
              },
            ),
          ] else
            Text(
              'Raw Text',
              style: BoyaTheme.monoStyle(
                context,
                fontSize: 11,
                color: colorScheme.onSurface.withValues(alpha: 0.72),
              ),
            ),
          const Spacer(),
          TextButton.icon(
            key: const Key('boya_json_copy_all'),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            onPressed: () => unawaited(_copyAll()),
            icon: const Icon(Icons.copy_all, size: 14),
            label: const Text('Copy All', style: TextStyle(fontSize: 11)),
          ),
        ],
      ),
    );
  }

  Widget _buildTreeView(BuildContext context, BoyaColors colors) {
    final rows = _flattenTree(_parsedRoot);
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 4),
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final row = rows[index];
        return _JsonTreeRowTile(
          row: row,
          colors: colors,
          onToggle: row.isContainer ? () => _toggleExpand(row.path) : null,
          onCopy: () => unawaited(
            _copyText(_encodeNodeValue(row.value), 'Node value'),
          ),
        );
      },
    );
  }

  Widget _buildRawView(BuildContext context) {
    final displayText = _prettyText ?? _rawText ?? '';
    return SelectionArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (_isFormattingRaw)
              const Padding(
                padding: EdgeInsets.only(bottom: 6),
                child: LinearProgressIndicator(minHeight: 2),
              ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Text(
                displayText,
                style: BoyaTheme.monoStyle(context, fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

final class _JsonTreeRow {
  const _JsonTreeRow({
    required this.path,
    required this.keyLabel,
    required this.value,
    required this.depth,
    required this.isContainer,
    required this.isExpanded,
    this.summary,
  });

  final String path;
  final String? keyLabel;
  final Object? value;
  final int depth;
  final bool isContainer;
  final bool isExpanded;
  final String? summary;
}

final class _JsonTreeRowTile extends StatelessWidget {
  const _JsonTreeRowTile({
    required this.row,
    required this.colors,
    required this.onCopy,
    this.onToggle,
  });

  final _JsonTreeRow row;
  final BoyaColors colors;
  final VoidCallback? onToggle;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final indent = row.depth * 14.0;
    final baseStyle = BoyaTheme.monoStyle(context, fontSize: 12);

    return InkWell(
      onTap: onToggle,
      onLongPress: onCopy,
      child: Padding(
        padding: EdgeInsets.fromLTRB(6 + indent, 2, 6, 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SizedBox(
              width: 16,
              child: row.isContainer
                  ? Icon(
                      row.isExpanded
                          ? Icons.arrow_drop_down
                          : Icons.arrow_right,
                      size: 16,
                      color: Theme.of(context)
                          .colorScheme
                          .onSurface
                          .withValues(alpha: 0.72),
                    )
                  : null,
            ),
            Expanded(
              child: Text.rich(
                TextSpan(
                  style: baseStyle,
                  children: <InlineSpan>[
                    if (row.keyLabel != null) ...<InlineSpan>[
                      TextSpan(
                        text: row.keyLabel,
                        style: TextStyle(color: colors.jsonKey),
                      ),
                      const TextSpan(text: ': '),
                    ],
                    if (row.isContainer)
                      TextSpan(
                        text: row.summary,
                        style: TextStyle(
                          color: Theme.of(context)
                              .colorScheme
                              .onSurface
                              .withValues(alpha: 0.72),
                          fontStyle: FontStyle.italic,
                        ),
                      )
                    else
                      _valueSpan(row.value),
                  ],
                ),
              ),
            ),
            IconButton(
              key: Key('boya_json_copy_node_${row.path}'),
              tooltip: 'Copy value',
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.all(2),
              constraints: const BoxConstraints(minWidth: 22, minHeight: 22),
              onPressed: onCopy,
              icon: const Icon(Icons.copy, size: 13),
            ),
          ],
        ),
      ),
    );
  }

  TextSpan _valueSpan(Object? value) {
    if (value == null) {
      return TextSpan(
        text: 'null',
        style: TextStyle(
          color: colors.jsonLiteral,
          fontStyle: FontStyle.italic,
        ),
      );
    }
    if (value is bool) {
      return TextSpan(
        text: value.toString(),
        style: TextStyle(
          color: colors.jsonLiteral,
          fontStyle: FontStyle.italic,
        ),
      );
    }
    if (value is num) {
      return TextSpan(
        text: value.toString(),
        style: TextStyle(color: colors.jsonNumber),
      );
    }
    if (value is String) {
      if (value == BoyaConstants.redactedValue) {
        return TextSpan(
          text: value,
          style: TextStyle(
            color: colors.redactedMuted,
            fontStyle: FontStyle.italic,
          ),
        );
      }
      return TextSpan(
        text: '"$value"',
        style: TextStyle(color: colors.jsonString),
      );
    }
    return TextSpan(text: value.toString());
  }
}

final class _ModeToggleChip extends StatelessWidget {
  const _ModeToggleChip({
    required this.label,
    required this.selected,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: selected ? scheme.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(
            color: selected ? scheme.primary : scheme.outlineVariant,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? scheme.onPrimary : scheme.onSurface,
          ),
        ),
      ),
    );
  }
}

final class _MutedMessage extends StatelessWidget {
  const _MutedMessage({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Text(
        label,
        style: BoyaTheme.monoStyle(
          context,
          fontSize: 12,
          color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
        ),
      ),
    );
  }
}

final class _PendingBanner extends StatelessWidget {
  const _PendingBanner({this.label = 'Redacting payload...'});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(10),
      child: Row(
        children: <Widget>[
          const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 8),
          Text(label, style: BoyaTheme.monoStyle(context, fontSize: 12)),
        ],
      ),
    );
  }
}

final class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.reason});

  final String reason;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.all(8),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: scheme.error.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: scheme.error.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(Icons.error_outline, size: 16, color: scheme.error),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'Failed to capture payload: $reason',
              style: BoyaTheme.monoStyle(
                context,
                fontSize: 12,
                color: scheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

final class _SkippedBinaryBanner extends StatelessWidget {
  const _SkippedBinaryBanner({
    required this.contentType,
    required this.originalByteLength,
  });

  final String? contentType;
  final int? originalByteLength;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final mime = contentType ?? 'unknown MIME type';
    final sizeLabel = formatBytes(originalByteLength);
    return Container(
      margin: const EdgeInsets.all(8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: <Widget>[
          Icon(
            Icons.insert_drive_file_outlined,
            size: 18,
            color: scheme.onSurface.withValues(alpha: 0.72),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Binary / stream payload skipped ($mime, Content-Length: $sizeLabel)',
              style: BoyaTheme.monoStyle(context, fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }
}

final class _TruncationWarningBanner extends StatelessWidget {
  const _TruncationWarningBanner({
    required this.capturedByteLength,
    required this.originalByteLength,
  });

  final int capturedByteLength;
  final int? originalByteLength;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<BoyaColors>() ??
        (theme.brightness == Brightness.dark
            ? const BoyaColors.dark()
            : const BoyaColors.light());
    final shown = formatBytes(capturedByteLength);
    final total = formatBytes(originalByteLength);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      color: colors.httpClientError.withValues(alpha: 0.16),
      child: Row(
        children: <Widget>[
          Icon(Icons.warning_amber_rounded,
              size: 16, color: colors.httpClientError),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'Payload terpotong (menampilkan $shown dari total $total)',
              style: BoyaTheme.monoStyle(
                context,
                fontSize: 11,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
