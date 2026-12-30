import 'package:drift/drift.dart';

import 'package:devoz_pos/core/database/tables.dart';

part 'app_database.g.dart';

/// Local SQLite database (Drift).
///
/// Schema v1 ships the full offline-first foundation: sync metadata, durable
/// outbox, catalog cache, and the local transaction tables (shifts, orders,
/// items, payments, cash movements) that Phase 2–4 build on.
///
/// Migrations: bump [schemaVersion] and add the step to [migration.onUpgrade].
/// Never edit released steps; add a new numbered migration instead.
@DriftDatabase(
  tables: [
    KvRows,
    OutboxRows,
    SyncRunRows,
    CachedOutlets,
    CachedCategories,
    CachedProducts,
    CachedTables,
    CachedEmployees,
    CachedModifierGroups,
    CachedModifiers,
    CachedProductGroups,
    CachedIngredients,
    CachedRecipes,
    CachedModifierRecipes,
    CachedSubscriptions,
    Shifts,
    Orders,
    OrderItems,
    Payments,
    CashMovements,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (migrator) => migrator.createAll(),
        onUpgrade: (migrator, from, to) async {
          // v1 is the first release; future migrations are added here as
          // `if (from < N) { ... }` steps.
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );
}
