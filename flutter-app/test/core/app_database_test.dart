import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/core/database/outbox_repository.dart';
import 'package:devoz_pos/core/utils/uuid_generator.dart';

import '../support/fixtures.dart';

void main() {
  test('schema v1 creates every table, enables foreign keys and stores DateTime as ISO text', () async {
    final db = openMemoryDatabase();
    addTearDown(db.close);

    final userVersion = await db.customSelect('PRAGMA user_version').getSingle();
    expect(userVersion.data.values.first, 1);

    final foreignKeys = await db.customSelect('PRAGMA foreign_keys').getSingle();
    expect(foreignKeys.data.values.first, 1);

    final tables = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name")
        .map((row) => row.read<String>('name'))
        .get();
    expect(
      tables,
      containsAll([
        'kv_store',
        'outbox_operations',
        'sync_runs',
        'cached_outlets',
        'cached_categories',
        'cached_products',
        'cached_tables',
        'cached_employees',
        'cached_modifier_groups',
        'cached_modifiers',
        'cached_product_groups',
        'cached_ingredients',
        'cached_recipes',
        'cached_modifier_recipes',
        'cached_subscription',
        'shifts',
        'orders',
        'order_items',
        'payments',
        'cash_movements',
      ]),
    );

    await db.into(db.kvRows).insert(
          KvRowsCompanion.insert(
            key: 'probe',
            value: 'x',
            updatedAt: DateTime.utc(2026, 12, 30, 8, 15),
          ),
        );
    final raw = await db.customSelect('SELECT updated_at FROM kv_store').getSingle();
    expect(raw.read<String>('updated_at'), '2026-12-30T08:15:00.000Z');

    final row = await db.select(db.kvRows).getSingle();
    expect(row.updatedAt, DateTime.utc(2026, 12, 30, 8, 15));
    expect(row.updatedAt.isUtc, isTrue);
  });

  test('pending operations survive closing and reopening the database file', () async {
    final dir = Directory.systemTemp.createTempSync('devoz_pos_db_test');
    final file = File('${dir.path}/devoz_pos.sqlite');
    addTearDown(() => dir.deleteSync(recursive: true));

    final firstInstance = AppDatabase(NativeDatabase(file));
    final repo = OutboxRepository(firstInstance, uuids: const FixedUuidGenerator(), clock: () => fixedNow);
    final op = await repo.enqueue(
      deviceId: deviceId,
      type: 'payment.add',
      data: {'id': 'pay-1', 'orderId': 'order-1', 'amount': 20000},
    );
    await firstInstance.close();

    final secondInstance = AppDatabase(NativeDatabase(file));
    addTearDown(secondInstance.close);
    final reopened = await OutboxRepository(secondInstance, uuids: const FixedUuidGenerator(), clock: () => fixedNow)
        .pendingDue(deviceId: deviceId, now: fixedNow, limit: 100);

    expect(reopened, hasLength(1));
    expect(reopened.single.opId, op.opId);
    expect(reopened.single.payloadJson, op.payloadJson);
    expect(reopened.single.state, 'pending');
  });
}

class FixedUuidGenerator implements UuidGenerator {
  const FixedUuidGenerator();

  @override
  String v4() => 'aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee';
}
