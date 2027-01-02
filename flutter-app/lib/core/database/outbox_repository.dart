import 'dart:convert';

import 'package:drift/drift.dart';

import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/core/sync/outbox_state.dart';
import 'package:devoz_pos/core/utils/clock.dart';
import 'package:devoz_pos/core/utils/uuid_generator.dart';

/// Durable, ordered operation queue backed by SQLite.
///
/// Guarantees relied on by the sync engine and later phases:
/// - an operation's `payloadJson` is written once in [enqueue] and never edited;
/// - rows are only removed from `pending` after the server acknowledges them
///   (`applied` / `duplicate`) or a person resolves them;
/// - `sequence` preserves the order operations happened in.
class OutboxRepository {
  OutboxRepository(this._db, {required this.uuids, required this.clock});

  final AppDatabase _db;
  final UuidGenerator uuids;
  final Clock clock;

  /// Creates a new pending operation with a device-generated UUID.
  Future<OutboxOperationRow> enqueue({
    required String deviceId,
    required String type,
    required Map<String, dynamic> data,
  }) async {
    final now = clock();
    final opId = uuids.v4();
    final payloadJson = jsonEncode(data);
    final sequence = await _db.into(_db.outboxRows).insert(
          OutboxRowsCompanion.insert(
            opId: opId,
            deviceId: deviceId,
            type: type,
            payloadJson: payloadJson,
            state: OutboxState.pending.dbValue,
            createdAt: now,
            updatedAt: now,
          ),
        );
    return (_db.select(_db.outboxRows)..where((t) => t.sequence.equals(sequence))).getSingle();
  }

  /// A crash during a push leaves rows in `syncing`. Re-sending is safe because
  /// the server deduplicates by op id, so they return to `pending`.
  Future<void> recoverInterrupted({required String deviceId}) async {
    await (_db.update(_db.outboxRows)
          ..where((t) =>
              t.deviceId.equals(deviceId) & t.state.equals(OutboxState.syncing.dbValue)))
        .write(OutboxRowsCompanion(
      state: Value(OutboxState.pending.dbValue),
      updatedAt: Value(clock()),
    ));
  }

  /// Makes every `pending` operation due immediately by clearing its retry
  /// delay. Used when a person explicitly asks to sync now: waiting out an
  /// automatic backoff window would make the button look like it did nothing.
  /// `attempts` is left untouched, so the maximum-attempts cap still applies.
  Future<int> releaseBackoff({required String deviceId}) {
    return (_db.update(_db.outboxRows)
          ..where((t) =>
              t.deviceId.equals(deviceId) &
              t.state.equals(OutboxState.pending.dbValue) &
              t.nextAttemptAt.isNotNull()))
        .write(const OutboxRowsCompanion(nextAttemptAt: Value(null)));
  }

  Future<List<OutboxOperationRow>> pendingDue({
    required String deviceId,
    required DateTime now,
    required int limit,
  }) {
    return (_db.select(_db.outboxRows)
          ..where((t) =>
              t.deviceId.equals(deviceId) &
              t.state.equals(OutboxState.pending.dbValue) &
              (t.nextAttemptAt.isNull() | t.nextAttemptAt.isSmallerOrEqualValue(now)))
          ..orderBy([(t) => OrderingTerm.asc(t.sequence)])
          ..limit(limit))
        .get();
  }

  Future<void> markSyncing(List<OutboxOperationRow> rows) async {
    final now = clock();
    await _db.transaction(() async {
      for (final row in rows) {
        await (_db.update(_db.outboxRows)..where((t) => t.sequence.equals(row.sequence))).write(
          OutboxRowsCompanion(
            state: Value(OutboxState.syncing.dbValue),
            attempts: Value(row.attempts + 1),
            updatedAt: Value(now),
          ),
        );
      }
    });
  }

  Future<void> markSynced(int sequence, DateTime syncedAt) {
    return (_db.update(_db.outboxRows)..where((t) => t.sequence.equals(sequence))).write(
      OutboxRowsCompanion(
        state: Value(OutboxState.synced.dbValue),
        lastError: const Value(null),
        nextAttemptAt: const Value(null),
        updatedAt: Value(syncedAt),
        syncedAt: Value(syncedAt),
      ),
    );
  }

  Future<void> markPendingRetry({
    required int sequence,
    required String error,
    required DateTime nextAttemptAt,
    required DateTime now,
  }) {
    return (_db.update(_db.outboxRows)..where((t) => t.sequence.equals(sequence))).write(
      OutboxRowsCompanion(
        state: Value(OutboxState.pending.dbValue),
        lastError: Value(error),
        nextAttemptAt: Value(nextAttemptAt),
        updatedAt: Value(now),
      ),
    );
  }

  Future<void> markFailed({required int sequence, required String error, required DateTime now}) {
    return (_db.update(_db.outboxRows)..where((t) => t.sequence.equals(sequence))).write(
      OutboxRowsCompanion(
        state: Value(OutboxState.failed.dbValue),
        lastError: Value(error),
        nextAttemptAt: const Value(null),
        updatedAt: Value(now),
      ),
    );
  }

  Future<void> markRequiresReview({required int sequence, required String error, required DateTime now}) {
    return (_db.update(_db.outboxRows)..where((t) => t.sequence.equals(sequence))).write(
      OutboxRowsCompanion(
        state: Value(OutboxState.requiresReview.dbValue),
        lastError: Value(error),
        nextAttemptAt: const Value(null),
        updatedAt: Value(now),
      ),
    );
  }

  /// Returns rows marked `syncing` to `pending` without scheduling a retry
  /// (used when the whole request was blocked: 401/402).
  Future<void> revertSyncing(List<OutboxOperationRow> rows) async {
    final now = clock();
    await _db.transaction(() async {
      for (final row in rows) {
        await (_db.update(_db.outboxRows)..where((t) => t.sequence.equals(row.sequence))).write(
          OutboxRowsCompanion(
            state: Value(OutboxState.pending.dbValue),
            attempts: Value(row.attempts),
            updatedAt: Value(now),
          ),
        );
      }
    });
  }

  /// Manual retry: a `failed` operation goes back to `pending` with a clean slate.
  Future<bool> retryFailed(String opId) async {
    final changed = await (_db.update(_db.outboxRows)
          ..where((t) => t.opId.equals(opId) & t.state.equals(OutboxState.failed.dbValue)))
        .write(OutboxRowsCompanion(
      state: Value(OutboxState.pending.dbValue),
      attempts: const Value(0),
      lastError: const Value(null),
      nextAttemptAt: const Value(null),
      updatedAt: Value(clock()),
    ));
    return changed > 0;
  }

  /// Earliest time a pending operation wants to be retried, or null.
  Future<DateTime?> nextRetryAt({required String deviceId}) async {
    final row = await (_db.select(_db.outboxRows)
          ..where((t) =>
              t.deviceId.equals(deviceId) &
              t.state.equals(OutboxState.pending.dbValue) &
              t.nextAttemptAt.isNotNull())
          ..orderBy([(t) => OrderingTerm.asc(t.nextAttemptAt)])
          ..limit(1))
        .getSingleOrNull();
    return row?.nextAttemptAt;
  }

  Future<OutboxCounts> counts({required String deviceId}) async {
    final rows = await (_db.select(_db.outboxRows)..where((t) => t.deviceId.equals(deviceId))).get();
    return OutboxCounts.fromStates(rows.map((row) => OutboxState.parse(row.state)));
  }

  Stream<OutboxCounts> watchCounts({required String deviceId}) {
    return (_db.select(_db.outboxRows)..where((t) => t.deviceId.equals(deviceId)))
        .watch()
        .map((rows) => OutboxCounts.fromStates(rows.map((row) => OutboxState.parse(row.state))));
  }

  /// Everything not yet acknowledged by the server, oldest last for display.
  Stream<List<OutboxOperationRow>> watchUnsynced({required String deviceId}) {
    return (_db.select(_db.outboxRows)
          ..where((t) =>
              t.deviceId.equals(deviceId) & t.state.equals(OutboxState.synced.dbValue).not())
          ..orderBy([(t) => OrderingTerm.desc(t.sequence)]))
        .watch();
  }
}
