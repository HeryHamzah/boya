import 'dart:async';

import 'package:boya_core/boya_core.dart';
// ignore: deprecated_member_use, keeps compatibility with flutter: '>=3.27.0'.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/boya_theme.dart';
import 'event_list_tile.dart';
import 'unified_timeline_controller.dart';

/// Home screen of the Boya inspector showing all captured events chronologically.
///
/// Adapts between a single-pane layout below `720dp` (pushing detail routes onto
/// the dedicated inspector [Navigator]) and a master-detail split view at or
/// above `720dp`.
final class UnifiedTimelineScreen extends StatefulWidget {
  /// Creates the unified timeline screen backed by [controller].
  const UnifiedTimelineScreen({
    required this.controller,
    required this.onClose,
    this.detailBuilder,
    super.key,
  });

  /// Width breakpoint separating mobile single-pane from master-detail layout.
  static const double splitViewBreakpoint = 720.0;

  /// Backing Boya controller supplying event storage and thresholds.
  final BoyaController controller;

  /// Callback invoked when the user taps the close (`X`) button.
  final VoidCallback onClose;

  /// Optional builder rendering the detail view for a selected [BoyaEvent].
  final Widget Function(BuildContext context, BoyaEvent event)? detailBuilder;

  @override
  State<UnifiedTimelineScreen> createState() => _UnifiedTimelineScreenState();
}

final class _UnifiedTimelineScreenState extends State<UnifiedTimelineScreen> {
  late UnifiedTimelineController _timeline;
  final TextEditingController _searchController = TextEditingController();
  bool _isSearchVisible = false;

  @override
  void initState() {
    super.initState();
    _timeline = UnifiedTimelineController(controller: widget.controller);
  }

  @override
  void didUpdateWidget(covariant UnifiedTimelineScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      _timeline.dispose();
      _timeline = UnifiedTimelineController(controller: widget.controller);
      _searchController.clear();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _timeline.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    setState(() {
      _isSearchVisible = !_isSearchVisible;
      if (!_isSearchVisible) {
        _searchController.clear();
        _timeline.setSearchQuery('');
      }
    });
  }

  Future<void> _copySummary() async {
    final summary = await _timeline.buildSummary();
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

  Future<void> _confirmClearAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear all events?'),
        content: const Text(
          'This removes all retained events from the in-memory inspector.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      _timeline.clearAll();
    }
  }

  void _onEventTap(BoyaEvent event, bool isWide) {
    if (isWide) {
      _timeline.selectEvent(event);
      return;
    }
    final detail = _buildDetail(context, event);
    unawaited(
      Navigator.of(context).push<void>(
        MaterialPageRoute<void>(builder: (_) => detail),
      ),
    );
  }

  Widget _buildDetail(BuildContext context, BoyaEvent event) {
    final builder = widget.detailBuilder;
    if (builder != null) {
      return builder(context, event);
    }
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 48,
        title: const Text('Event Detail'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          'Event ${event.id}',
          style: BoyaTheme.monoStyle(context),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: _buildAppBar(),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isWide =
              constraints.maxWidth >= UnifiedTimelineScreen.splitViewBreakpoint;
          return ListenableBuilder(
            listenable: _timeline,
            builder: (context, _) {
              final listPane = _buildListPane(isWide);
              if (!isWide) {
                return listPane;
              }
              final selected = _timeline.selectedEvent;
              return Row(
                children: <Widget>[
                  SizedBox(width: 400, child: listPane),
                  const VerticalDivider(width: 1),
                  Expanded(
                    child: selected == null
                        ? const Center(
                            child: Text('Select an event to inspect'),
                          )
                        : _buildDetail(context, selected),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return PreferredSize(
      preferredSize: const Size.fromHeight(48),
      child: AppBar(
        toolbarHeight: 48,
        titleSpacing: 12,
        title: ListenableBuilder(
          listenable: _timeline,
          builder: (context, _) {
            return Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Text(
                  'Boya',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(width: 8),
                Text(
                  '${_timeline.totalCount}/${_timeline.maxCapacity}',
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
            );
          },
        ),
        actions: <Widget>[
          IconButton(
            key: const Key('boya_search_toggle'),
            tooltip: _isSearchVisible ? 'Hide search' : 'Search events',
            visualDensity: VisualDensity.compact,
            onPressed: _toggleSearch,
            icon: Icon(_isSearchVisible ? Icons.search_off : Icons.search),
          ),
          IconButton(
            key: const Key('boya_copy_summary'),
            tooltip: 'Copy summary',
            visualDensity: VisualDensity.compact,
            onPressed: () => unawaited(_copySummary()),
            icon: const Icon(Icons.copy_all_outlined),
          ),
          IconButton(
            key: const Key('boya_clear_all'),
            tooltip: 'Clear all events',
            visualDensity: VisualDensity.compact,
            onPressed: () => unawaited(_confirmClearAll()),
            icon: const Icon(Icons.delete_outline),
          ),
          IconButton(
            key: const Key('boya_close_inspector'),
            tooltip: 'Close inspector',
            visualDensity: VisualDensity.compact,
            onPressed: widget.onClose,
            icon: const Icon(Icons.close),
          ),
        ],
      ),
    );
  }

  Widget _buildListPane(bool isWide) {
    final events = _timeline.events;
    final selectedId = _timeline.selectedEvent?.id;
    final threshold = widget.controller.config.slowRequestThreshold;

    return Column(
      children: <Widget>[
        const Divider(height: 1),
        if (_isSearchVisible)
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
            child: TextField(
              key: const Key('boya_search_field'),
              controller: _searchController,
              autofocus: true,
              style: BoyaTheme.monoStyle(context, fontSize: 12),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Search URL, error, state, route, log...',
                prefixIcon: const Icon(Icons.search, size: 16),
                suffixIcon: _searchController.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close, size: 16),
                        onPressed: () {
                          _searchController.clear();
                          _timeline.setSearchQuery('');
                          setState(() {});
                        },
                      ),
                border: const OutlineInputBorder(),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 6,
                ),
              ),
              onChanged: (value) {
                _timeline.setSearchQuery(value);
                setState(() {});
              },
            ),
          ),
        _buildFilterBar(),
        const Divider(height: 1),
        Expanded(
          child: events.isEmpty
              ? Center(
                  child: Text(
                    _timeline.totalCount == 0
                        ? 'No events recorded'
                        : 'No matching events',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                )
              : ListView.builder(
                  itemCount: events.length,
                  itemBuilder: (context, index) {
                    final event = events[events.length - 1 - index];
                    return EventListTile(
                      key: ValueKey<String>(event.id),
                      event: event,
                      slowRequestThreshold: threshold,
                      isSelected: isWide && event.id == selectedId,
                      searchQuery: _timeline.searchQuery,
                      onTap: () => _onEventTap(event, isWide),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildFilterBar() {
    final counts = _timeline.countsByFilter;
    final active = _timeline.filter;
    final colorScheme = Theme.of(context).colorScheme;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        children: <Widget>[
          for (final filter in BoyaTimelineFilter.values) ...<Widget>[
            ChoiceChip(
              label: Text(
                '${_filterLabel(filter)} (${counts[filter] ?? 0})',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight:
                      active == filter ? FontWeight.w700 : FontWeight.w500,
                  color: active == filter
                      ? colorScheme.onPrimary
                      : colorScheme.onSurface,
                ),
              ),
              selected: active == filter,
              selectedColor: colorScheme.primary,
              showCheckmark: false,
              visualDensity: VisualDensity.compact,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              onSelected: (_) => _timeline.setFilter(filter),
            ),
            const SizedBox(width: 6),
          ],
        ],
      ),
    );
  }

  String _filterLabel(BoyaTimelineFilter filter) {
    return switch (filter) {
      BoyaTimelineFilter.all => 'All',
      BoyaTimelineFilter.http => 'HTTP',
      BoyaTimelineFilter.error => 'Error',
      BoyaTimelineFilter.state => 'State',
      BoyaTimelineFilter.route => 'Route',
      BoyaTimelineFilter.log => 'Log',
    };
  }
}
