import 'package:drift/drift.dart';

import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/shared/utilities/dates.dart';

/// Totals for the device's local calendar day, computed from local tables only.
/// These numbers are always labelled "lokal" in the UI — the app never shows
/// server statistics while it cannot reach the server.
class LocalDaySummary {
  const LocalDaySummary({this.transactionCount = 0, this.salesTotal = 0});

  final int transactionCount;
  final int salesTotal;

  static const LocalDaySummary empty = LocalDaySummary();
}

class LocalSummaryRepository {
  LocalSummaryRepository(this._db);

  static const String _todaySummarySql = '''
    SELECT
      (SELECT COUNT(*) FROM orders
        WHERE status IN ('paid', 'refunded') AND created_at >= ? AND created_at < ?) AS transaction_count,
      (SELECT COALESCE(SUM(amount), 0) FROM payments
        WHERE paid_at >= ? AND paid_at < ?) AS sales_total
  ''';

  final AppDatabase _db;

  Stream<LocalDaySummary> watchTodaySummary(DateTime now) {
    final start = startOfLocalDayUtc(now).toUtc().toIso8601String();
    final end = startOfNextLocalDayUtc(now).toUtc().toIso8601String();
    return _db
        .customSelect(
          _todaySummarySql,
          variables: [
            Variable<String>(start),
            Variable<String>(end),
            Variable<String>(start),
            Variable<String>(end),
          ],
          readsFrom: {_db.orders, _db.payments},
        )
        .watchSingle()
        .map(
          (row) => LocalDaySummary(
            transactionCount: row.read<int>('transaction_count'),
            salesTotal: row.read<int>('sales_total'),
          ),
        );
  }
}
