import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/core/database/cashier_repository.dart';
import 'package:devoz_pos/core/database/local_summary_repository.dart';

import '../support/fakes.dart';
import '../support/fixtures.dart';

Future<void> _insertOrder(
  AppDatabase db, {
  required String id,
  required String status,
  required DateTime createdAt,
  int total = 20000,
}) {
  return db.into(db.orders).insert(
        OrdersCompanion.insert(
          id: id,
          outletId: outletId,
          deviceId: deviceId,
          tableId: const Value(null),
          employeeId: kasirId,
          receiptNo: 'R-$id',
          orderType: 'dine_in',
          serviceBp: 0,
          taxBp: 0,
          taxInclusive: false,
          roundTo: 1,
          discount: const Value(0),
          discountApprovedBy: const Value(null),
          subtotal: Value(total),
          total: Value(total),
          status: Value(status),
          createdAt: createdAt,
          updatedAt: createdAt,
        ),
      );
}

Future<void> _insertPayment(
  AppDatabase db, {
  required String id,
  required String orderId,
  required int amount,
  required DateTime paidAt,
}) {
  return db.into(db.payments).insert(
        PaymentsCompanion.insert(
          id: id,
          orderId: orderId,
          shiftId: const Value(null),
          employeeId: kasirId,
          method: 'cash',
          amount: amount,
          paidAt: paidAt,
        ),
      );
}

void main() {
  late AppDatabase db;

  setUp(() {
    db = openMemoryDatabase();
  });

  tearDown(() async {
    await db.close();
  });

  group('CashierRepository', () {
    test('selects, watches and clears the current cashier without storing a PIN', () async {
      final repo = CashierRepository(db, clock: TestClock(fixedNow).call);

      expect(await repo.watchCurrent().first, isNull);

      await repo.select(employeeId: kasirId, name: 'Sari', role: 'kasir');

      final current = await repo.getCurrent();
      expect(current?.employeeId, kasirId);
      expect(current?.name, 'Sari');
      expect(current?.role, 'kasir');
      expect(current?.selectedAt, fixedNow);

      final rawRow = await db.select(db.kvRows).getSingle();
      expect(rawRow.key, CashierRepository.currentCashierKey);
      expect(rawRow.value, isNot(contains('1234')));
      expect(rawRow.value, isNot(contains('pin')));

      await repo.clear();
      expect(await repo.watchCurrent().first, isNull);
    });

    test('a corrupt stored value reads as no cashier instead of crashing', () async {
      await db.into(db.kvRows).insert(
            KvRowsCompanion.insert(
              key: CashierRepository.currentCashierKey,
              value: '{not json',
              updatedAt: fixedNow,
            ),
          );
      final repo = CashierRepository(db, clock: TestClock(fixedNow).call);
      expect(await repo.watchCurrent().first, isNull);
    });

    test('watchOpenShift only returns a shift that has not been closed', () async {
      final repo = CashierRepository(db, clock: TestClock(fixedNow).call);
      expect(await repo.watchOpenShift().first, isNull);

      await db.into(db.shifts).insert(
            ShiftsCompanion.insert(
              id: 'shift-closed',
              outletId: outletId,
              employeeId: kasirId,
              openingCash: 500000,
              openedAt: fixedNow.subtract(const Duration(hours: 8)),
              countedCash: const Value(480000),
              closedAt: Value(fixedNow.subtract(const Duration(hours: 1))),
              closedBy: Value(kasirId),
              updatedAt: fixedNow,
            ),
          );
      await db.into(db.shifts).insert(
            ShiftsCompanion.insert(
              id: 'shift-open',
              outletId: outletId,
              employeeId: kasirId,
              openingCash: 300000,
              openedAt: fixedNow.subtract(const Duration(minutes: 30)),
              countedCash: const Value(null),
              closedAt: const Value(null),
              closedBy: const Value(null),
              updatedAt: fixedNow,
            ),
          );

      final open = await repo.watchOpenShift().first;
      expect(open?.id, 'shift-open');
      expect(open?.openingCash, 300000);
    });
  });

  group('LocalSummaryRepository', () {
    test('sums only local-day paid orders and payments (no fabricated server data)', () async {
      final repo = LocalSummaryRepository(db);
      // fixedNow = 2026-12-30T08:15Z; the sandbox runs in UTC so the local day is 30 Dec UTC.
      final today = DateTime.utc(2026, 12, 30);
      final yesterday = DateTime.utc(2026, 12, 29);

      await _insertOrder(db, id: 'paid-1', status: 'paid', createdAt: today.add(const Duration(hours: 1)), total: 20000);
      await _insertOrder(db, id: 'paid-2', status: 'paid', createdAt: today.add(const Duration(hours: 3)), total: 15000);
      await _insertOrder(db, id: 'refunded-1', status: 'refunded', createdAt: today.add(const Duration(hours: 4)), total: 9000);
      await _insertOrder(db, id: 'open-1', status: 'open', createdAt: today.add(const Duration(hours: 5)), total: 50000);
      await _insertOrder(db, id: 'yesterday-1', status: 'paid', createdAt: yesterday.add(const Duration(hours: 23)), total: 7000);

      await _insertPayment(db, id: 'pay-1', orderId: 'paid-1', amount: 20000, paidAt: today.add(const Duration(hours: 1)));
      await _insertPayment(db, id: 'pay-2', orderId: 'paid-2', amount: 15000, paidAt: today.add(const Duration(hours: 3)));
      await _insertPayment(db, id: 'pay-3', orderId: 'yesterday-1', amount: 7000, paidAt: yesterday.add(const Duration(hours: 23)));
      await _insertPayment(db, id: 'pay-4', orderId: 'open-1', amount: 10000, paidAt: today.add(const Duration(hours: 23, minutes: 59)));

      final summary = await repo.watchTodaySummary(fixedNow).first;

      expect(summary.transactionCount, 3, reason: 'paid + refunded orders created today');
      expect(summary.salesTotal, 45000, reason: 'payments received today: 20k + 15k + 10k');
    });

    test('an empty database reports zero everywhere', () async {
      final repo = LocalSummaryRepository(db);
      final summary = await repo.watchTodaySummary(fixedNow).first;
      expect(summary.transactionCount, 0);
      expect(summary.salesTotal, 0);
    });
  });
}
