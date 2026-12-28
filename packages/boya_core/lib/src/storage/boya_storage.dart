import '../models/boya_event.dart';

/// Notification emitted whenever a [BoyaStorage] mutates its retained events.
sealed class BoyaStorageUpdate {
  /// Creates a storage mutation notification with optional eviction count.
  const BoyaStorageUpdate({this.evictedCount = 0});

  /// Number of older events evicted (or cleared) as part of this mutation.
  final int evictedCount;
}

/// Emitted when a new event is appended to storage.
final class BoyaStorageAdded extends BoyaStorageUpdate {
  /// Creates an event-added notification.
  const BoyaStorageAdded(this.event, {super.evictedCount});

  /// Newly stored event.
  final BoyaEvent event;
}

/// Emitted when an existing event is updated in place.
final class BoyaStorageUpdated extends BoyaStorageUpdate {
  /// Creates an event-updated notification.
  const BoyaStorageUpdated(this.event, {super.evictedCount});

  /// Updated event stored at the original position.
  final BoyaEvent event;
}

/// Emitted when storage is cleared of all retained events.
final class BoyaStorageCleared extends BoyaStorageUpdate {
  /// Creates a storage-cleared notification.
  const BoyaStorageCleared({super.evictedCount});
}

/// Synchronous, single-isolate event storage contract for Boya MVP `v0.1.0`.
abstract interface class BoyaStorage {
  /// Appends [event] to storage, evicting oldest entries if limits are hit.
  ///
  /// Becomes a no-op after [dispose] has been called.
  void add(BoyaEvent event);

  /// Replaces the retained event with [id] using [updatedEvent].
  ///
  /// Returns `false` if [id] is missing, already evicted, or storage has been
  /// disposed. Throws [ArgumentError] if `updatedEvent.id != id`. Preserves the
  /// original `sequenceNumber` and `timestampUtc`.
  bool update(String id, BoyaEvent updatedEvent);

  /// Atomically reads the current event for [id] and applies [updater].
  ///
  /// Returns `false` if [id] is missing, already evicted, or storage has been
  /// disposed. Throws [ArgumentError] if the returned event's `id != id`.
  /// Preserves the original `sequenceNumber` and `timestampUtc`.
  bool updateWith(String id, BoyaEvent Function(BoyaEvent current) updater);

  /// Returns an unmodifiable oldest-first snapshot of retained events.
  List<BoyaEvent> getAll();

  /// Returns the retained event matching [id], or `null` if absent.
  BoyaEvent? getById(String id);

  /// Removes all retained events. Becomes a no-op after [dispose].
  void clear();

  /// Closes [updates] and transitions the storage into a safe inert state.
  void dispose();

  /// Asynchronous broadcast stream of storage mutations.
  Stream<BoyaStorageUpdate> get updates;
}
