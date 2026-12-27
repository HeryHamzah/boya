import 'dart:async';

import 'package:boya_core/boya_core.dart';
import 'package:flutter/foundation.dart';

/// Category filter chips displayed in the Boya unified timeline.
enum BoyaTimelineFilter {
  /// Show all retained events regardless of category.
  all,

  /// Show only [HttpBoyaEvent] entries.
  http,

  /// Show only [ErrorBoyaEvent] entries.
  error,

  /// Show only [StateBoyaEvent] entries.
  state,

  /// Show only [RouteBoyaEvent] entries.
  route,

  /// Show only [LogBoyaEvent] entries.
  log,
}

/// Manages throttled event snapshots, filtering, debounced search, and
/// master-detail selection for the Boya unified timeline.
final class UnifiedTimelineController extends ChangeNotifier {
  /// Creates a timeline controller backed by [controller].
  UnifiedTimelineController({
    required BoyaController controller,
    Duration throttleDuration = const Duration(milliseconds: 100),
    Duration searchDebounceDuration = const Duration(milliseconds: 150),
  })  : _controller = controller,
        _throttleDuration = throttleDuration,
        _searchDebounceDuration = searchDebounceDuration {
    _allEvents = _controller.storage.getAll();
    _recomputeCounts();
    _filteredEvents = _applyFilter(_allEvents, _filter);
    _storageSubscription = _controller.storage.updates.listen((_) {
      _scheduleRefresh();
    });
  }

  final BoyaController _controller;
  final Duration _throttleDuration;
  final Duration _searchDebounceDuration;
  late final StreamSubscription<BoyaStorageUpdate> _storageSubscription;

  Timer? _throttleTimer;
  Timer? _searchDebounceTimer;
  int _refreshGeneration = 0;
  bool _disposed = false;

  List<BoyaEvent> _allEvents = const <BoyaEvent>[];
  List<BoyaEvent> _filteredEvents = const <BoyaEvent>[];
  Map<BoyaTimelineFilter, int> _countsByFilter =
      const <BoyaTimelineFilter, int>{};
  BoyaTimelineFilter _filter = BoyaTimelineFilter.all;
  String _searchQuery = '';
  BoyaEvent? _selectedEvent;

  /// Backing Boya controller providing storage and configuration.
  BoyaController get boyaController => _controller;

  /// Total number of retained events before filter/search narrowing.
  int get totalCount => _allEvents.length;

  /// Maximum capacity configured for the underlying storage.
  int get maxCapacity => _controller.config.maxCapacity;

  /// Filtered oldest-first event snapshot matching [filter] and [searchQuery].
  ///
  /// The timeline list indexes this list in reverse in `O(1)` to display the
  /// newest event first without copying.
  List<BoyaEvent> get events => _filteredEvents;

  /// Currently active category filter.
  BoyaTimelineFilter get filter => _filter;

  /// Event counts grouped by [BoyaTimelineFilter] across all retained events.
  Map<BoyaTimelineFilter, int> get countsByFilter => _countsByFilter;

  /// Currently applied raw search string.
  String get searchQuery => _searchQuery;

  /// Event currently selected in the master-detail split view, if any.
  BoyaEvent? get selectedEvent => _selectedEvent;

  /// Updates the active category filter and refreshes visible events.
  void setFilter(BoyaTimelineFilter nextFilter) {
    if (_filter == nextFilter) {
      return;
    }
    _filter = nextFilter;
    unawaited(_refresh());
  }

  /// Schedules a debounced full-text search across the filtered events.
  void setSearchQuery(String query) {
    if (_searchQuery == query) {
      return;
    }
    _searchQuery = query;
    _searchDebounceTimer?.cancel();
    if (query.trim().isEmpty) {
      _searchDebounceTimer = null;
      unawaited(_refresh());
      return;
    }
    _searchDebounceTimer = Timer(_searchDebounceDuration, () {
      _searchDebounceTimer = null;
      unawaited(_refresh());
    });
  }

  /// Selects or clears the active event for master-detail inspection.
  void selectEvent(BoyaEvent? event) {
    if (identical(_selectedEvent, event)) {
      return;
    }
    _selectedEvent = event;
    _notifySafely();
  }

  /// Clears all events from storage and immediately resets the timeline view.
  void clearAll() {
    _throttleTimer?.cancel();
    _throttleTimer = null;
    _controller.storage.clear();
    _selectedEvent = null;
    unawaited(_refresh());
  }

  /// Builds a concise redacted text summary of the currently visible events.
  Future<String> buildSummary() {
    return BoyaCompute.buildTextSummary(_filteredEvents);
  }

  void _scheduleRefresh() {
    if (_disposed || (_throttleTimer?.isActive ?? false)) {
      return;
    }
    _throttleTimer = Timer(_throttleDuration, () {
      _throttleTimer = null;
      unawaited(_refresh());
    });
  }

  Future<void> _refresh() async {
    if (_disposed) {
      return;
    }
    final generation = ++_refreshGeneration;
    final all = _controller.storage.getAll();
    final byFilter = _applyFilter(all, _filter);
    final query = _searchQuery.trim();

    final List<BoyaEvent> resolved;
    if (query.isEmpty) {
      resolved = byFilter;
    } else {
      resolved = await BoyaCompute.searchEvents(byFilter, query);
      if (_disposed || generation != _refreshGeneration) {
        return;
      }
    }

    _allEvents = all;
    _recomputeCounts();
    _filteredEvents = resolved;
    _syncSelection();
    _notifySafely();
  }

  void _syncSelection() {
    final current = _selectedEvent;
    if (current == null) {
      return;
    }
    _selectedEvent = _controller.storage.getById(current.id);
  }

  void _recomputeCounts() {
    var httpCount = 0;
    var errorCount = 0;
    var stateCount = 0;
    var routeCount = 0;
    var logCount = 0;
    for (final event in _allEvents) {
      switch (event) {
        case HttpBoyaEvent():
          httpCount++;
        case ErrorBoyaEvent():
          errorCount++;
        case StateBoyaEvent():
          stateCount++;
        case RouteBoyaEvent():
          routeCount++;
        case LogBoyaEvent():
          logCount++;
      }
    }
    _countsByFilter = Map<BoyaTimelineFilter, int>.unmodifiable(
      <BoyaTimelineFilter, int>{
        BoyaTimelineFilter.all: _allEvents.length,
        BoyaTimelineFilter.http: httpCount,
        BoyaTimelineFilter.error: errorCount,
        BoyaTimelineFilter.state: stateCount,
        BoyaTimelineFilter.route: routeCount,
        BoyaTimelineFilter.log: logCount,
      },
    );
  }

  List<BoyaEvent> _applyFilter(
    List<BoyaEvent> source,
    BoyaTimelineFilter filter,
  ) {
    if (filter == BoyaTimelineFilter.all) {
      return source;
    }
    return source
        .where((event) => _matchesFilter(event, filter))
        .toList(growable: false);
  }

  bool _matchesFilter(BoyaEvent event, BoyaTimelineFilter filter) {
    return switch ((event, filter)) {
      (_, BoyaTimelineFilter.all) => true,
      (HttpBoyaEvent(), BoyaTimelineFilter.http) => true,
      (ErrorBoyaEvent(), BoyaTimelineFilter.error) => true,
      (StateBoyaEvent(), BoyaTimelineFilter.state) => true,
      (RouteBoyaEvent(), BoyaTimelineFilter.route) => true,
      (LogBoyaEvent(), BoyaTimelineFilter.log) => true,
      _ => false,
    };
  }

  void _notifySafely() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _throttleTimer?.cancel();
    _searchDebounceTimer?.cancel();
    unawaited(_storageSubscription.cancel());
    super.dispose();
  }
}
