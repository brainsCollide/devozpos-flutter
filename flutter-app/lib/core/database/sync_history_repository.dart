import 'package:drift/drift.dart';

import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/core/sync/sync_models.dart';

/// Persistent history of sync runs, shown on the sync monitor screen.
class SyncHistoryRepository {
  SyncHistoryRepository(this._db);

  final AppDatabase _db;

  Future<int> startRun({required String triggerType, required DateTime startedAt}) {
    return _db.into(_db.syncRunRows).insert(
          SyncRunRowsCompanion.insert(
            triggerType: triggerType,
            outcome: 'running',
            startedAt: startedAt,
          ),
        );
  }

  Future<void> finishRun({required int runId, required SyncRunSummary summary}) {
    return (_db.update(_db.syncRunRows)..where((t) => t.id.equals(runId))).write(
      SyncRunRowsCompanion(
        outcome: Value(summary.outcome.name),
        pulledCatalog: Value(summary.pulledCatalog),
        catalogChanged: Value(summary.catalogChanged),
        pushedCount: Value(summary.pushed),
        appliedCount: Value(summary.applied),
        duplicateCount: Value(summary.duplicated),
        failedCount: Value(summary.failed + summary.requiresReview),
        message: Value(summary.message),
        finishedAt: Value(summary.finishedAt),
      ),
    );
  }

  Stream<SyncRunRow?> watchLatest() {
    return (_db.select(_db.syncRunRows)
          ..orderBy([(t) => OrderingTerm.desc(t.id)])
          ..limit(1))
        .watchSingleOrNull();
  }

  Stream<List<SyncRunRow>> watchRecent({int limit = 10}) {
    return (_db.select(_db.syncRunRows)
          ..orderBy([(t) => OrderingTerm.desc(t.id)])
          ..limit(limit))
        .watch();
  }
}
