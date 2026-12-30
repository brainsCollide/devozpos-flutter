import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/core/database/outbox_repository.dart';
import 'package:devoz_pos/core/sync/outbox_state.dart';
import 'package:devoz_pos/core/utils/uuid_generator.dart';

import '../support/fakes.dart';
import '../support/fixtures.dart';

Future<AppDatabase> _open() async {
  final db = openMemoryDatabase();
  await db.customStatement('PRAGMA foreign_keys = ON');
  return db;
}

void main() {
  late AppDatabase db;
  late TestClock clock;
  late OutboxRepository outbox;

  setUp(() async {
    db = await _open();
    clock = TestClock(fixedNow);
    outbox = OutboxRepository(db, uuids: const UuidV4Generator(), clock: clock.call);
  });

  tearDown(() async {
    await db.close();
  });

  group('OutboxRepository', () {
    test('enqueue stores a device-generated uuid, pending state and verbatim payload', () async {
      final data = <String, dynamic>{
        'id': 'order-1',
        'employeeId': kasirId,
        'receiptNo': 'K1-0001',
        'items': [
          {'id': 'item-1', 'productId': coffeeProductId, 'name': 'Kopi Susu', 'price': 20000, 'qty': 2},
        ],
        'at': fixedNow.toIso8601String(),
      };

      final row = await outbox.enqueue(deviceId: deviceId, type: 'order.create', data: data);

      expect(row.opId, matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$')));
      expect(row.deviceId, deviceId);
      expect(row.type, 'order.create');
      expect(row.state, OutboxState.pending.dbValue);
      expect(row.attempts, 0);
      expect(row.createdAt, fixedNow);
      expect(row.payloadJson, jsonEncode(data));
      expect(jsonDecode(row.payloadJson), data);
    });

    test('sequence preserves enqueue order and payloads stay immutable through retries', () async {
      final first = await outbox.enqueue(deviceId: deviceId, type: 'shift.open', data: {'id': 'shift-1'});
      final second = await outbox.enqueue(deviceId: deviceId, type: 'order.create', data: {'id': 'order-1'});

      await outbox.markSyncing([first, second]);
      await outbox.markPendingRetry(
        sequence: first.sequence,
        error: 'Tidak dapat terhubung ke server.',
        nextAttemptAt: fixedNow.add(const Duration(seconds: 5)),
        now: fixedNow,
      );

      final rows = await db.select(db.outboxRows).get();
      final storedFirst = rows.firstWhere((row) => row.sequence == first.sequence);
      expect(storedFirst.payloadJson, first.payloadJson);
      expect(storedFirst.attempts, 1);
      expect(storedFirst.state, OutboxState.pending.dbValue);
      expect(storedFirst.lastError, 'Tidak dapat terhubung ke server.');
      expect(storedFirst.nextAttemptAt, fixedNow.add(const Duration(seconds: 5)));
      expect(rows.map((row) => row.sequence).toList(), [first.sequence, second.sequence]);
    });

    test('pendingDue skips rows whose backoff is in the future and orders by sequence', () async {
      final first = await outbox.enqueue(deviceId: deviceId, type: 'order.create', data: {'id': 'order-1'});
      final second = await outbox.enqueue(deviceId: deviceId, type: 'order.create', data: {'id': 'order-2'});
      await outbox.enqueue(deviceId: otherDeviceId, type: 'order.create', data: {'id': 'order-other'});

      await outbox.markPendingRetry(
        sequence: first.sequence,
        error: 'timeout',
        nextAttemptAt: fixedNow.add(const Duration(seconds: 10)),
        now: fixedNow,
      );

      final dueNow = await outbox.pendingDue(deviceId: deviceId, now: fixedNow, limit: 100);
      expect(dueNow.map((row) => row.opId).toList(), [second.opId]);

      final dueLater = await outbox.pendingDue(
        deviceId: deviceId,
        now: fixedNow.add(const Duration(seconds: 10)),
        limit: 100,
      );
      expect(dueLater.map((row) => row.opId).toList(), [first.opId, second.opId]);
    });

    test('pendingDue honours the batch limit', () async {
      for (var i = 0; i < 5; i++) {
        await outbox.enqueue(deviceId: deviceId, type: 'order.create', data: {'id': 'order-$i'});
      }
      final batch = await outbox.pendingDue(deviceId: deviceId, now: fixedNow, limit: 2);
      expect(batch, hasLength(2));
    });

    test('recoverInterrupted returns syncing rows to pending without losing attempts', () async {
      final row = await outbox.enqueue(deviceId: deviceId, type: 'payment.add', data: {'id': 'pay-1'});
      await outbox.markSyncing([row]);

      expect((await db.select(db.outboxRows).getSingle()).state, OutboxState.syncing.dbValue);

      await outbox.recoverInterrupted(deviceId: deviceId);

      final recovered = await db.select(db.outboxRows).getSingle();
      expect(recovered.state, OutboxState.pending.dbValue);
      expect(recovered.attempts, 1);
    });

    test('revertSyncing restores state and the pre-attempt counter', () async {
      final row = await outbox.enqueue(deviceId: deviceId, type: 'payment.add', data: {'id': 'pay-1'});
      await outbox.markSyncing([row]);
      await outbox.revertSyncing([row]);

      final restored = await db.select(db.outboxRows).getSingle();
      expect(restored.state, OutboxState.pending.dbValue);
      expect(restored.attempts, 0);
    });

    test('markSynced, markFailed and markRequiresReview set terminal states with no next retry', () async {
      final a = await outbox.enqueue(deviceId: deviceId, type: 'order.create', data: {'id': 'a'});
      final b = await outbox.enqueue(deviceId: deviceId, type: 'order.create', data: {'id': 'b'});
      final c = await outbox.enqueue(deviceId: deviceId, type: 'order.create', data: {'id': 'c'});

      await outbox.markSynced(a.sequence, fixedNow);
      await outbox.markFailed(sequence: b.sequence, error: 'masih gagal', now: fixedNow);
      await outbox.markRequiresReview(sequence: c.sequence, error: 'ditolak', now: fixedNow);

      final rows = await db.select(db.outboxRows).get();
      final synced = rows.firstWhere((row) => row.opId == a.opId);
      final failed = rows.firstWhere((row) => row.opId == b.opId);
      final review = rows.firstWhere((row) => row.opId == c.opId);

      expect(synced.state, OutboxState.synced.dbValue);
      expect(synced.syncedAt, fixedNow);
      expect(synced.lastError, isNull);
      expect(failed.state, OutboxState.failed.dbValue);
      expect(failed.lastError, 'masih gagal');
      expect(failed.nextAttemptAt, isNull);
      expect(review.state, OutboxState.requiresReview.dbValue);
      expect(review.lastError, 'ditolak');
      expect(review.nextAttemptAt, isNull);

      final counts = await outbox.counts(deviceId: deviceId);
      expect(counts.synced, 1);
      expect(counts.failed, 1);
      expect(counts.requiresReview, 1);
      expect(counts.unsynced, 2);
    });

    test('retryFailed only requeues failed rows and resets the attempt counter', () async {
      final failed = await outbox.enqueue(deviceId: deviceId, type: 'order.create', data: {'id': 'a'});
      final review = await outbox.enqueue(deviceId: deviceId, type: 'order.create', data: {'id': 'b'});
      await outbox.markSyncing([failed, review]);
      await outbox.markFailed(sequence: failed.sequence, error: 'server sibuk', now: fixedNow);
      await outbox.markRequiresReview(sequence: review.sequence, error: 'validasi', now: fixedNow);

      expect(await outbox.retryFailed(review.opId), isFalse, reason: 'permanent failures are not auto-retried');
      expect(await outbox.retryFailed(failed.opId), isTrue);

      final rows = await db.select(db.outboxRows).get();
      final retried = rows.firstWhere((row) => row.opId == failed.opId);
      expect(retried.state, OutboxState.pending.dbValue);
      expect(retried.attempts, 0);
      expect(retried.lastError, isNull);
      expect(retried.nextAttemptAt, isNull);
      expect(rows.firstWhere((row) => row.opId == review.opId).state, OutboxState.requiresReview.dbValue);
    });

    test('nextRetryAt returns the earliest scheduled retry for the device', () async {
      final a = await outbox.enqueue(deviceId: deviceId, type: 'order.create', data: {'id': 'a'});
      final b = await outbox.enqueue(deviceId: deviceId, type: 'order.create', data: {'id': 'b'});

      expect(await outbox.nextRetryAt(deviceId: deviceId), isNull);

      await outbox.markPendingRetry(
        sequence: a.sequence,
        error: 'x',
        nextAttemptAt: fixedNow.add(const Duration(seconds: 20)),
        now: fixedNow,
      );
      await outbox.markPendingRetry(
        sequence: b.sequence,
        error: 'x',
        nextAttemptAt: fixedNow.add(const Duration(seconds: 5)),
        now: fixedNow,
      );

      expect(await outbox.nextRetryAt(deviceId: deviceId), fixedNow.add(const Duration(seconds: 5)));
      expect(await outbox.nextRetryAt(deviceId: otherDeviceId), isNull);
    });

    test('watchUnsynced hides synced rows and watchCounts aggregates states', () async {
      final a = await outbox.enqueue(deviceId: deviceId, type: 'order.create', data: {'id': 'a'});
      final b = await outbox.enqueue(deviceId: deviceId, type: 'order.create', data: {'id': 'b'});
      await outbox.enqueue(deviceId: otherDeviceId, type: 'order.create', data: {'id': 'other'});
      await outbox.markSynced(a.sequence, fixedNow);

      final unsynced = await outbox.watchUnsynced(deviceId: deviceId).first;
      expect(unsynced.map((row) => row.opId).toList(), [b.opId]);

      final counts = await outbox.watchCounts(deviceId: deviceId).first;
      expect(counts.total, 2);
      expect(counts.pending, 1);
      expect(counts.synced, 1);
    });

    test('rejects payloads that are not JSON-encodable', () async {
      expect(
        () => outbox.enqueue(deviceId: deviceId, type: 'order.create', data: {'bad': Object()}),
        throwsA(isA<JsonUnsupportedObjectError>()),
      );
      expect(await db.select(db.outboxRows).get(), isEmpty);
    });
  });
}
