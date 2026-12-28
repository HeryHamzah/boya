import 'dart:async';
import 'dart:collection';

import '../constants.dart';
import '../models/boya_event.dart';
import '../models/boya_payload.dart';
import 'boya_storage.dart';

final class _StoredEntry {
  _StoredEntry({required this.event, required this.estimatedBytes});

  final BoyaEvent event;
  final int estimatedBytes;
}

/// Bounded pure-Dart ring-buffer [BoyaStorage] backed by [LinkedHashMap].
///
/// Enforces both [maxCapacity] (event count) and [maxTotalBytes] (estimated
/// retained byte budget) with FIFO eviction of oldest entries. Updates protect
/// the target event ID from self-eviction so at least one event may exceed
/// [maxTotalBytes].
final class InMemoryRingBufferStorage implements BoyaStorage {
  /// Creates an in-memory ring-buffer storage with hybrid memory caps.
  InMemoryRingBufferStorage({
    this.maxCapacity = BoyaConstants.maxCapacity,
    this.maxTotalBytes = BoyaConstants.maxTotalBytes,
  }) {
    if (maxCapacity < 1) {
      throw ArgumentError.value(maxCapacity, 'maxCapacity', 'must be >= 1');
    }
    if (maxTotalBytes < 0) {
      throw ArgumentError.value(maxTotalBytes, 'maxTotalBytes', 'must be >= 0');
    }
  }

  /// Maximum number of events retained simultaneously.
  final int maxCapacity;

  /// Maximum estimated memory budget across retained events in bytes.
  final int maxTotalBytes;

  final LinkedHashMap<String, _StoredEntry> _entries =
      LinkedHashMap<String, _StoredEntry>();
  final StreamController<BoyaStorageUpdate> _updatesController =
      StreamController<BoyaStorageUpdate>.broadcast(sync: false);

  int _currentTotalBytes = 0;
  bool _isDisposed = false;

  @override
  Stream<BoyaStorageUpdate> get updates => _updatesController.stream;

  @override
  void add(BoyaEvent event) {
    if (_isDisposed) return;

    final existing = _entries[event.id];
    if (existing != null) {
      _currentTotalBytes -= existing.estimatedBytes;
    }

    final estimatedBytes = _estimateEventBytes(event);
    _entries[event.id] = _StoredEntry(
      event: event,
      estimatedBytes: estimatedBytes,
    );
    _currentTotalBytes += estimatedBytes;

    final evictedCount = _evictIfNeeded(protectedId: event.id);
    _updatesController.add(BoyaStorageAdded(event, evictedCount: evictedCount));
  }

  @override
  bool update(String id, BoyaEvent updatedEvent) {
    if (_isDisposed) return false;
    final existing = _entries[id];
    if (existing == null) return false;
    return _applyUpdate(id, existing, updatedEvent);
  }

  @override
  bool updateWith(String id, BoyaEvent Function(BoyaEvent current) updater) {
    if (_isDisposed) return false;
    final existing = _entries[id];
    if (existing == null) return false;
    final updatedEvent = updater(existing.event);
    return _applyUpdate(id, existing, updatedEvent);
  }

  bool _applyUpdate(String id, _StoredEntry existing, BoyaEvent candidate) {
    if (candidate.id != id) {
      throw ArgumentError.value(
        candidate.id,
        'updatedEvent.id',
        'must match target id "$id"',
      );
    }

    final preserved = _preserveOriginalMetadata(existing.event, candidate);
    final newBytes = _estimateEventBytes(preserved);
    final delta = newBytes - existing.estimatedBytes;

    _entries[id] = _StoredEntry(event: preserved, estimatedBytes: newBytes);
    _currentTotalBytes += delta;

    final evictedCount = delta > 0 ? _evictIfNeeded(protectedId: id) : 0;
    _updatesController.add(
      BoyaStorageUpdated(preserved, evictedCount: evictedCount),
    );
    return true;
  }

  int _evictIfNeeded({required String protectedId}) {
    var evictedCount = 0;

    while (_entries.length > maxCapacity) {
      final victimKey = _findOldestEvictableKey(protectedId);
      if (victimKey == null) break;
      final removed = _entries.remove(victimKey);
      if (removed != null) {
        _currentTotalBytes -= removed.estimatedBytes;
        evictedCount++;
      }
    }

    while (_currentTotalBytes > maxTotalBytes && _entries.length > 1) {
      final victimKey = _findOldestEvictableKey(protectedId);
      if (victimKey == null) break;
      final removed = _entries.remove(victimKey);
      if (removed != null) {
        _currentTotalBytes -= removed.estimatedBytes;
        evictedCount++;
      }
    }

    return evictedCount;
  }

  String? _findOldestEvictableKey(String protectedId) {
    for (final key in _entries.keys) {
      if (key != protectedId) {
        return key;
      }
    }
    return null;
  }

  @override
  List<BoyaEvent> getAll() {
    if (_isDisposed) {
      return List<BoyaEvent>.unmodifiable(const <BoyaEvent>[]);
    }
    return List<BoyaEvent>.unmodifiable(
      _entries.values.map((entry) => entry.event),
    );
  }

  @override
  BoyaEvent? getById(String id) {
    if (_isDisposed) return null;
    return _entries[id]?.event;
  }

  @override
  void clear() {
    if (_isDisposed) return;
    final clearedCount = _entries.length;
    _entries.clear();
    _currentTotalBytes = 0;
    _updatesController.add(BoyaStorageCleared(evictedCount: clearedCount));
  }

  @override
  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    _entries.clear();
    _currentTotalBytes = 0;
    unawaited(_updatesController.close());
  }

  BoyaEvent _preserveOriginalMetadata(BoyaEvent original, BoyaEvent updated) {
    return switch (updated) {
      HttpBoyaEvent() => updated.copyWith(
          id: original.id,
          sequenceNumber: original.sequenceNumber,
          timestampUtc: original.timestampUtc,
        ),
      ErrorBoyaEvent() => ErrorBoyaEvent(
          id: original.id,
          sequenceNumber: original.sequenceNumber,
          timestampUtc: original.timestampUtc,
          level: updated.level,
          error: updated.error,
          stackTrace: updated.stackTrace,
          source: updated.source,
        ),
      RouteBoyaEvent() => RouteBoyaEvent(
          id: original.id,
          sequenceNumber: original.sequenceNumber,
          timestampUtc: original.timestampUtc,
          level: updated.level,
          action: updated.action,
          routeType: updated.routeType,
          navigatorScope: updated.navigatorScope,
          routeName: updated.routeName,
          previousRouteName: updated.previousRouteName,
          arguments: updated.arguments,
        ),
      StateBoyaEvent() => StateBoyaEvent(
          id: original.id,
          sequenceNumber: original.sequenceNumber,
          timestampUtc: original.timestampUtc,
          level: updated.level,
          observerType: updated.observerType,
          targetName: updated.targetName,
          eventName: updated.eventName,
          previousState: updated.previousState,
          nextState: updated.nextState,
        ),
      LogBoyaEvent() => LogBoyaEvent(
          id: original.id,
          sequenceNumber: original.sequenceNumber,
          timestampUtc: original.timestampUtc,
          level: updated.level,
          message: updated.message,
          tag: updated.tag,
          metadata: updated.metadata,
        ),
    };
  }

  int _estimateEventBytes(BoyaEvent event) {
    final base = event.id.length * 2;
    return base +
        switch (event) {
          HttpBoyaEvent() => event.method.length * 2 +
              event.url.toString().length * 2 +
              _stringBytes(event.errorMessage) +
              _estimateMapBytes(event.requestHeaders) +
              _estimateMapBytes(event.responseHeaders) +
              _estimatePayloadBytes(event.requestBody) +
              _estimatePayloadBytes(event.responseBody),
          ErrorBoyaEvent() =>
            event.error.length * 2 + _stringBytes(event.stackTrace),
          RouteBoyaEvent() => _stringBytes(event.navigatorScope) +
              _stringBytes(event.routeName) +
              _stringBytes(event.previousRouteName) +
              _stringBytes(event.arguments),
          StateBoyaEvent() => event.targetName.length * 2 +
              _stringBytes(event.eventName) +
              _stringBytes(event.previousState) +
              _stringBytes(event.nextState),
          LogBoyaEvent() => event.message.length * 2 +
              _stringBytes(event.tag) +
              _estimateMapBytes(event.metadata),
        };
  }

  int _stringBytes(String? value) => (value?.length ?? 0) * 2;

  int _estimatePayloadBytes(BoyaPayload? payload) {
    if (payload == null) return 0;
    return payload.capturedByteLength +
        _stringBytes(payload.contentType) +
        _stringBytes(payload.errorReason);
  }

  int _estimateMapBytes(Map<String, dynamic>? map) {
    if (map == null || map.isEmpty) return 0;
    final visited = Set<Object>.identity();
    return _estimateValueBytes(map, visited, 0);
  }

  int _estimateValueBytes(Object? value, Set<Object> visited, int depth) {
    if (value == null) return 0;
    if (value is String) return value.length * 2;
    if (value is num || value is bool) return 8;
    if (depth >= 8) return 0;
    if (value is Map) {
      if (!visited.add(value)) return 0;
      try {
        var total = 0;
        value.forEach((key, entryValue) {
          total += key.toString().length * 2 +
              _estimateValueBytes(entryValue, visited, depth + 1);
        });
        return total;
      } finally {
        visited.remove(value);
      }
    }
    if (value is List) {
      if (!visited.add(value)) return 0;
      try {
        var total = 0;
        for (final item in value) {
          total += _estimateValueBytes(item, visited, depth + 1);
        }
        return total;
      } finally {
        visited.remove(value);
      }
    }
    return value.toString().length * 2;
  }
}
