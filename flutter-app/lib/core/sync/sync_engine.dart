import 'dart:convert';

import 'package:devoz_pos/core/api/api_models.dart';
import 'package:devoz_pos/core/auth/device_session.dart';
import 'package:devoz_pos/core/config/app_config.dart';
import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/core/database/catalog_repository.dart';
import 'package:devoz_pos/core/database/outbox_repository.dart';
import 'package:devoz_pos/core/database/sync_history_repository.dart';
import 'package:devoz_pos/core/errors/app_exception.dart';
import 'package:devoz_pos/core/sync/backoff.dart';
import 'package:devoz_pos/core/sync/sync_gateway.dart';
import 'package:devoz_pos/core/sync/sync_models.dart';
import 'package:devoz_pos/core/utils/clock.dart';

/// Runs one synchronisation pass: optional catalog pull, then outbox push in
/// server-ordered batches of at most 100 operations.
///
/// Accepts only what the backend acknowledges: an operation is marked `synced`
/// when its result is `ok: true` (`applied` or `duplicate`). Permanent failures
/// (`ok: false, retry: false`) become `requires_review` and are never retried
/// automatically; transient failures are re-queued with exponential backoff.
class SyncEngine {
  SyncEngine({
    required this.catalog,
    required this.outbox,
    required this.history,
    required this.gateway,
    required this.clock,
    this.backoff = const BackoffPolicy(),
    this.maxAttempts = AppConfig.maxSyncAttempts,
    this.batchSize = AppConfig.outboxBatchSize,
  });

  final CatalogRepository catalog;
  final OutboxRepository outbox;
  final SyncHistoryRepository history;
  final SyncGateway gateway;
  final Clock clock;
  final BackoffPolicy backoff;
  final int maxAttempts;
  final int batchSize;

  /// Trigger name used when a person presses "sync now". Only this trigger
  /// overrides retry delays; automatic triggers keep honouring the backoff.
  static const String manualTrigger = 'manual';

  Future<SyncRunSummary>? _inFlight;

  /// Concurrent callers share the run already in progress.
  Future<SyncRunSummary> synchronize({
    required DeviceSession session,
    required String trigger,
    bool pullCatalog = true,
  }) {
    final running = _inFlight;
    if (running != null) return running;
    final future = _run(session: session, trigger: trigger, pullCatalog: pullCatalog)
        .whenComplete(() => _inFlight = null);
    _inFlight = future;
    return future;
  }

  Future<SyncRunSummary> _run({
    required DeviceSession session,
    required String trigger,
    required bool pullCatalog,
  }) async {
    final startedAt = clock();
    final runId = await history.startRun(triggerType: trigger, startedAt: startedAt);
    final origin = Uri.parse(session.baseUrl);

    var pulledCatalog = false;
    var catalogChanged = false;
    var pushed = 0;
    var applied = 0;
    var duplicated = 0;
    var requeued = 0;
    var failed = 0;
    var requiresReview = 0;
    var outcome = SyncRunOutcome.success;
    String? message;

    Future<void> scheduleRowRetry(OutboxOperationRow row, String error, DateTime now) async {
      final attemptsAfterThisFailure = row.attempts + 1;
      if (attemptsAfterThisFailure >= maxAttempts) {
        await outbox.markFailed(sequence: row.sequence, error: error, now: now);
        failed++;
        return;
      }
      final next = now.add(backoff.delayForAttempt(attemptsAfterThisFailure));
      await outbox.markPendingRetry(
        sequence: row.sequence,
        error: error,
        nextAttemptAt: next,
        now: now,
      );
      requeued++;
    }

    try {
      await outbox.recoverInterrupted(deviceId: session.deviceId);
      if (trigger == manualTrigger) {
        await outbox.releaseBackoff(deviceId: session.deviceId);
      }

      var blocked = false;

      if (pullCatalog) {
        try {
          final snapshot = await gateway.pull(origin: origin, deviceToken: session.token);
          final result = await catalog.replaceCatalog(snapshot);
          pulledCatalog = true;
          catalogChanged = result.changed;
        } on ApiException catch (error) {
          blocked = true;
          message = error.message;
          if (error.isUnauthorized) {
            outcome = SyncRunOutcome.sessionExpired;
          } else if (error.isSubscriptionBlocked) {
            outcome = SyncRunOutcome.subscriptionExpired;
          } else if (error.isRetryableStatus) {
            outcome = SyncRunOutcome.networkError;
          } else {
            outcome = SyncRunOutcome.failed;
          }
        } on NetworkException catch (error) {
          blocked = true;
          outcome = SyncRunOutcome.networkError;
          message = error.message;
        }
      }

      // Push in sequence order. A failure in one batch stops the loop so the
      // next batch is never sent ahead of an unacknowledged operation.
      while (!blocked) {
        final batch = await outbox.pendingDue(
          deviceId: session.deviceId,
          now: clock(),
          limit: batchSize,
        );
        if (batch.isEmpty) break;

        await outbox.markSyncing(batch);
        pushed += batch.length;

        final ops = <PushOperation>[];
        for (final row in batch) {
          // Re-read the stored payload verbatim: the server hashes it, so it
          // must never be rebuilt or normalised differently between retries.
          final decoded = jsonDecode(row.payloadJson);
          ops.add(PushOperation(id: row.opId, type: row.type, data: Map<String, dynamic>.from(decoded as Map)));
        }

        PushResponse response;
        try {
          response = await gateway.push(
            origin: origin,
            deviceToken: session.token,
            ops: ops,
          );
        } on ApiException catch (error) {
          final now = clock();
          if (error.isUnauthorized) {
            await outbox.revertSyncing(batch);
            outcome = SyncRunOutcome.sessionExpired;
            message = error.message;
          } else if (error.isSubscriptionBlocked) {
            await outbox.revertSyncing(batch);
            outcome = SyncRunOutcome.subscriptionExpired;
            message = error.message;
          } else if (error.isRetryableStatus) {
            for (final row in batch) {
              await scheduleRowRetry(row, error.message, now);
            }
            outcome = SyncRunOutcome.networkError;
            message = error.message;
          } else {
            // Whole request rejected (e.g. 400). Nothing was applied; stop
            // automatic retries and surface the server's message.
            for (final row in batch) {
              await outbox.markRequiresReview(
                sequence: row.sequence,
                error: 'Ditolak server: ${error.message}',
                now: now,
              );
              requiresReview++;
            }
            outcome = SyncRunOutcome.partial;
            message = error.message;
          }
          break;
        } on NetworkException catch (error) {
          final now = clock();
          for (final row in batch) {
            await scheduleRowRetry(row, error.message, now);
          }
          outcome = SyncRunOutcome.networkError;
          message = error.message;
          break;
        }

        final resultsById = <String, PushResult>{for (final result in response.results) result.id: result};
        final now = clock();

        for (final row in batch) {
          final result = resultsById[row.opId];
          if (result == null) {
            await scheduleRowRetry(row, 'Server tidak mengembalikan hasil untuk operasi ini.', now);
            continue;
          }
          if (result.ok) {
            await outbox.markSynced(row.sequence, now);
            if (result.isDuplicate) {
              duplicated++;
            } else {
              applied++;
            }
            continue;
          }
          final errorText = result.error ?? 'Operasi ditolak server.';
          if (result.retry) {
            await scheduleRowRetry(row, errorText, now);
          } else {
            await outbox.markRequiresReview(sequence: row.sequence, error: errorText, now: now);
            requiresReview++;
          }
        }

        if (batch.length < batchSize) break;
      }
    } catch (error) {
      // Unexpected local failure (e.g. database). Rows left in `syncing` are
      // recovered on the next run; nothing was lost.
      outcome = SyncRunOutcome.failed;
      message = 'Sinkronisasi gagal di perangkat (${error.runtimeType}).';
    }

    if (outcome == SyncRunOutcome.success && (requeued > 0 || failed > 0 || requiresReview > 0)) {
      outcome = SyncRunOutcome.partial;
    }

    final summary = SyncRunSummary(
      runId: runId,
      outcome: outcome,
      startedAt: startedAt,
      finishedAt: clock(),
      pulledCatalog: pulledCatalog,
      catalogChanged: catalogChanged,
      pushed: pushed,
      applied: applied,
      duplicated: duplicated,
      requeued: requeued,
      failed: failed,
      requiresReview: requiresReview,
      message: message,
    );

    try {
      await history.finishRun(runId: runId, summary: summary);
    } on Object {
      // History is diagnostics only; a failure here must not hide the result.
    }
    return summary;
  }
}
