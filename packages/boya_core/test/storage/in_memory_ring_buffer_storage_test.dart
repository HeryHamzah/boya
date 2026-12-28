import 'dart:async';

import 'package:boya_core/boya_core.dart';
import 'package:test/test.dart';

HttpBoyaEvent _makeHttp({
  required String id,
  required int seq,
  int bodyBytes = 0,
  int? statusCode,
  bool isCompleted = false,
  DateTime? timestampUtc,
}) {
  return HttpBoyaEvent(
    id: id,
    sequenceNumber: seq,
    timestampUtc: timestampUtc ?? DateTime.utc(2026, 1, 1, 0, 0, seq),
    level: BoyaEventLevel.info,
    method: 'GET',
    url: Uri.parse('https://a.co/$id'),
    statusCode: statusCode,
    requestHeaders: const {},
    responseHeaders: const {},
    responseBody: bodyBytes > 0
        ? BoyaPayload.captured(
            data: 'x',
            capturedByteLength: bodyBytes,
            originalByteLength: bodyBytes,
          )
        : null,
    isCompleted: isCompleted,
  );
}

void main() {
  group('InMemoryRingBufferStorage capacity and bytes', () {
    test(
        'evicts oldest events FIFO on maxCapacity and returns unmodifiable list',
        () {
      final storage = InMemoryRingBufferStorage(maxCapacity: 3);
      addTearDown(storage.dispose);

      final updates = <BoyaStorageUpdate>[];
      final sub = storage.updates.listen(updates.add);
      addTearDown(sub.cancel);

      storage.add(_makeHttp(id: '1', seq: 1));
      storage.add(_makeHttp(id: '2', seq: 2));
      storage.add(_makeHttp(id: '3', seq: 3));
      storage.add(_makeHttp(id: '4', seq: 4));

      final snapshot = storage.getAll();
      expect(snapshot.map((e) => e.id).toList(), ['2', '3', '4']);
      expect(snapshot.map((e) => e.sequenceNumber).toList(), [2, 3, 4]);
      expect(storage.getById('1'), isNull);
      expect(storage.getById('4')?.id, '4');
      expect(() => snapshot.add(_makeHttp(id: '5', seq: 5)),
          throwsUnsupportedError);
    });

    test('evicts oldest events FIFO on maxTotalBytes overflow', () async {
      final storage = InMemoryRingBufferStorage(
        maxCapacity: 10,
        maxTotalBytes: 1000,
      );
      addTearDown(storage.dispose);

      final updates = <BoyaStorageUpdate>[];
      final sub = storage.updates.listen(updates.add);
      addTearDown(sub.cancel);

      storage.add(_makeHttp(id: 'a', seq: 1, bodyBytes: 350));
      storage.add(_makeHttp(id: 'b', seq: 2, bodyBytes: 350));
      storage.add(_makeHttp(id: 'c', seq: 3, bodyBytes: 350));
      await Future<void>.delayed(Duration.zero);

      expect(storage.getAll().map((e) => e.id).toList(), ['b', 'c']);
      final last = updates.last;
      expect(last, isA<BoyaStorageAdded>());
      expect(last.evictedCount, 1);
    });

    test('estimates bytes for all BoyaEvent subtypes', () async {
      final storage = InMemoryRingBufferStorage(
        maxCapacity: 10,
        maxTotalBytes: 1000,
      );
      addTearDown(storage.dispose);

      final ts = DateTime.utc(2026);
      storage.add(
        ErrorBoyaEvent(
          id: 'err',
          sequenceNumber: 1,
          timestampUtc: ts,
          level: BoyaEventLevel.error,
          error: 'e' * 200,
          stackTrace: 's' * 100,
          source: BoyaErrorSource.manual,
        ),
      );
      storage.add(
        RouteBoyaEvent(
          id: 'route',
          sequenceNumber: 2,
          timestampUtc: ts,
          level: BoyaEventLevel.debug,
          action: BoyaRouteAction.push,
          routeType: BoyaRouteType.page,
          navigatorScope: 'root',
          routeName: '/profile',
          previousRouteName: '/home',
          arguments: 'a' * 200,
        ),
      );
      storage.add(
        StateBoyaEvent(
          id: 'state',
          sequenceNumber: 3,
          timestampUtc: ts,
          level: BoyaEventLevel.debug,
          observerType: BoyaStateObserverType.bloc,
          targetName: 'AuthBloc',
          eventName: 'Login',
          previousState: 'p' * 100,
          nextState: 'n' * 100,
        ),
      );
      storage.add(
        LogBoyaEvent(
          id: 'log',
          sequenceNumber: 4,
          timestampUtc: ts,
          level: BoyaEventLevel.info,
          message: 'm' * 150,
          tag: 'app',
          metadata: {'k': 'v' * 50},
        ),
      );

      final ids = storage.getAll().map((e) => e.id).toList();
      expect(ids.contains('log'), isTrue);
      expect(ids.contains('err'), isFalse);
    });

    test('validates constructor limits', () {
      expect(
        () => InMemoryRingBufferStorage(maxCapacity: 0),
        throwsArgumentError,
      );
      expect(
        () => InMemoryRingBufferStorage(maxTotalBytes: -1),
        throwsArgumentError,
      );
    });
  });

  group('InMemoryRingBufferStorage update and Review Focus #5', () {
    test('updateWith protects target id from self-eviction', () async {
      final storage = InMemoryRingBufferStorage(
        maxCapacity: 10,
        maxTotalBytes: 1000,
      );
      addTearDown(storage.dispose);

      final updates = <BoyaStorageUpdate>[];
      final sub = storage.updates.listen(updates.add);
      addTearDown(sub.cancel);

      storage.add(_makeHttp(id: 'A', seq: 1, bodyBytes: 350));
      storage.add(_makeHttp(id: 'B', seq: 2, bodyBytes: 350));

      final updated = storage.updateWith('A', (current) {
        return (current as HttpBoyaEvent).copyWith(
          responseBody: const BoyaPayload.captured(
            data: 'big',
            capturedByteLength: 1500,
            originalByteLength: 1500,
          ),
        );
      });
      await Future<void>.delayed(Duration.zero);

      expect(updated, isTrue);
      expect(storage.getAll().map((e) => e.id).toList(), ['A']);
      expect(storage.getById('B'), isNull);
      expect(
        (storage.getById('A')! as HttpBoyaEvent)
            .responseBody
            ?.capturedByteLength,
        1500,
      );
      final lastUpdate = updates.last;
      expect(lastUpdate, isA<BoyaStorageUpdated>());
      expect(lastUpdate.evictedCount, 1);
    });

    test('async broadcast stream tolerates re-entrant add in listener',
        () async {
      final storage = InMemoryRingBufferStorage(maxCapacity: 10);
      addTearDown(storage.dispose);

      var reentered = false;
      final done = Completer<void>();
      final sub = storage.updates.listen((update) {
        if (update is BoyaStorageAdded && !reentered) {
          reentered = true;
          storage.add(_makeHttp(id: 'reentrant', seq: 2));
        } else if (update is BoyaStorageAdded &&
            update.event.id == 'reentrant') {
          done.complete();
        }
      });
      addTearDown(sub.cancel);

      storage.add(_makeHttp(id: 'initial', seq: 1));
      await done.future.timeout(const Duration(seconds: 2));

      expect(storage.getAll().map((e) => e.id).toList(), [
        'initial',
        'reentrant',
      ]);
    });

    test('update and updateWith return false for unknown or evicted ids', () {
      final storage = InMemoryRingBufferStorage(maxCapacity: 1);
      addTearDown(storage.dispose);

      storage.add(_makeHttp(id: '1', seq: 1));
      storage.add(_makeHttp(id: '2', seq: 2));

      expect(storage.update('1', _makeHttp(id: '1', seq: 1)), isFalse);
      expect(storage.updateWith('1', (current) => current), isFalse);
      expect(
          storage.update('missing', _makeHttp(id: 'missing', seq: 9)), isFalse);
      expect(storage.getAll().map((e) => e.id).toList(), ['2']);
    });

    test(
      'update and updateWith throw on id mismatch and preserve sequence and timestamp',
      () {
        final storage = InMemoryRingBufferStorage();
        addTearDown(storage.dispose);

        final originalTime = DateTime.utc(2026, 1, 1, 12);
        storage.add(
          _makeHttp(id: 'target', seq: 42, timestampUtc: originalTime),
        );

        expect(
          () => storage.update('target', _makeHttp(id: 'other', seq: 99)),
          throwsArgumentError,
        );
        expect(
          () => storage.updateWith(
              'target', (_) => _makeHttp(id: 'other', seq: 99)),
          throwsArgumentError,
        );

        final updated = storage.updateWith('target', (current) {
          return (current as HttpBoyaEvent).copyWith(
            sequenceNumber: 999,
            timestampUtc: DateTime.utc(2099),
            statusCode: 201,
            isCompleted: true,
          );
        });
        expect(updated, isTrue);

        final stored = storage.getById('target')! as HttpBoyaEvent;
        expect(stored.id, 'target');
        expect(stored.sequenceNumber, 42);
        expect(stored.timestampUtc, originalTime);
        expect(stored.statusCode, 201);
        expect(stored.isCompleted, isTrue);
      },
    );
  });

  group('InMemoryRingBufferStorage clear and dispose safety', () {
    test('clear empties storage and reports evictedCount', () async {
      final storage = InMemoryRingBufferStorage();
      addTearDown(storage.dispose);

      final updates = <BoyaStorageUpdate>[];
      final sub = storage.updates.listen(updates.add);
      addTearDown(sub.cancel);

      storage.add(_makeHttp(id: '1', seq: 1));
      storage.add(_makeHttp(id: '2', seq: 2));
      storage.clear();
      await Future<void>.delayed(Duration.zero);

      expect(storage.getAll(), isEmpty);
      expect(updates.last, isA<BoyaStorageCleared>());
      expect(updates.last.evictedCount, 2);
    });

    test('dispose closes stream and makes subsequent operations safe no-ops',
        () async {
      final storage = InMemoryRingBufferStorage();
      storage.add(_makeHttp(id: '1', seq: 1));

      final streamDone = Completer<void>();
      final sub = storage.updates.listen(
        (_) {},
        onDone: streamDone.complete,
      );
      addTearDown(sub.cancel);

      storage.dispose();
      storage.dispose(); // idempotent double dispose

      await streamDone.future.timeout(const Duration(seconds: 2));

      storage.add(_makeHttp(id: '2', seq: 2));
      storage.clear();
      expect(storage.update('1', _makeHttp(id: '1', seq: 1)), isFalse);
      expect(storage.updateWith('1', (current) => current), isFalse);
      expect(storage.getById('1'), isNull);
      final afterDispose = storage.getAll();
      expect(afterDispose, isEmpty);
      expect(
        () => afterDispose.add(_makeHttp(id: '3', seq: 3)),
        throwsUnsupportedError,
      );
    });
  });
}
