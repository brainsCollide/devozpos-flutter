import 'package:drift/drift.dart';

/// Small key/value store for device-local settings and sync metadata
/// (`current_cashier`, `catalog_version`, `catalog_synced_at`, …).
@DataClassName('KvRow')
class KvRows extends Table {
  @override
  String get tableName => 'kv_store';

  TextColumn get key => text()();
  TextColumn get value => text()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

/// Durable operation queue. Every unsynced change to server state is one row.
///
/// `payloadJson` is written once at enqueue time and never edited: the server
/// stores a hash of `(id, type, data)` and rejects a reused id with a different
/// payload (API_INTEGRATION.md §5).
@DataClassName('OutboxOperationRow')
class OutboxRows extends Table {
  @override
  String get tableName => 'outbox_operations';

  IntColumn get sequence => integer().autoIncrement()();
  TextColumn get opId => text().unique()();
  TextColumn get deviceId => text()();
  TextColumn get type => text()();
  TextColumn get payloadJson => text()();
  TextColumn get state => text()();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get nextAttemptAt => dateTime().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();
  DateTimeColumn get syncedAt => dateTime().nullable()();
}

/// History of sync runs, newest last.
@DataClassName('SyncRunRow')
class SyncRunRows extends Table {
  @override
  String get tableName => 'sync_runs';

  IntColumn get id => integer().autoIncrement()();
  TextColumn get triggerType => text()();
  TextColumn get outcome => text()();
  BoolColumn get pulledCatalog => boolean().withDefault(const Constant(false))();
  BoolColumn get catalogChanged => boolean().withDefault(const Constant(false))();
  IntColumn get pushedCount => integer().withDefault(const Constant(0))();
  IntColumn get appliedCount => integer().withDefault(const Constant(0))();
  IntColumn get duplicateCount => integer().withDefault(const Constant(0))();
  IntColumn get failedCount => integer().withDefault(const Constant(0))();
  TextColumn get message => text().nullable()();
  DateTimeColumn get startedAt => dateTime()();
  DateTimeColumn get finishedAt => dateTime().nullable()();
}

@DataClassName('CachedOutlet')
class CachedOutlets extends Table {
  @override
  String get tableName => 'cached_outlets';

  TextColumn get id => text()();
  TextColumn get name => text()();
  IntColumn get serviceBp => integer()();
  IntColumn get taxBp => integer()();
  BoolColumn get taxInclusive => boolean()();
  IntColumn get roundTo => integer()();
  TextColumn get receiptFooter => text()();
  DateTimeColumn get syncedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('CachedCategory')
class CachedCategories extends Table {
  @override
  String get tableName => 'cached_categories';

  TextColumn get id => text()();
  TextColumn get name => text()();
  BoolColumn get active => boolean()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('CachedProduct')
class CachedProducts extends Table {
  @override
  String get tableName => 'cached_products';

  TextColumn get id => text()();
  TextColumn get categoryId => text().nullable()();
  TextColumn get name => text()();
  TextColumn get sku => text().nullable()();
  IntColumn get price => integer()();
  TextColumn get imageUrl => text().nullable()();
  BoolColumn get active => boolean()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('CachedTable')
class CachedTables extends Table {
  @override
  String get tableName => 'cached_tables';

  TextColumn get id => text()();
  TextColumn get outletId => text()();
  TextColumn get area => text()();
  TextColumn get name => text()();
  BoolColumn get active => boolean()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// `pinHash` is the backend's scrypt hash used to verify cashier PINs offline.
@DataClassName('CachedEmployee')
class CachedEmployees extends Table {
  @override
  String get tableName => 'cached_employees';

  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get role => text()();
  BoolColumn get active => boolean()();
  TextColumn get pinHash => text()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('CachedModifierGroup')
class CachedModifierGroups extends Table {
  @override
  String get tableName => 'cached_modifier_groups';

  TextColumn get id => text()();
  TextColumn get name => text()();
  IntColumn get minSelect => integer()();
  IntColumn get maxSelect => integer()();
  BoolColumn get active => boolean()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('CachedModifier')
class CachedModifiers extends Table {
  @override
  String get tableName => 'cached_modifiers';

  TextColumn get id => text()();
  TextColumn get groupId => text()();
  TextColumn get name => text()();
  IntColumn get price => integer()();
  BoolColumn get active => boolean()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('CachedProductGroup')
class CachedProductGroups extends Table {
  @override
  String get tableName => 'cached_product_groups';

  TextColumn get productId => text()();
  TextColumn get groupId => text()();

  @override
  Set<Column<Object>> get primaryKey => {productId, groupId};
}

@DataClassName('CachedIngredient')
class CachedIngredients extends Table {
  @override
  String get tableName => 'cached_ingredients';

  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get unit => text()();
  IntColumn get minQty => integer()();
  BoolColumn get active => boolean()();
  RealColumn get stock => real()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('CachedRecipe')
class CachedRecipes extends Table {
  @override
  String get tableName => 'cached_recipes';

  TextColumn get productId => text()();
  TextColumn get ingredientId => text()();
  IntColumn get qty => integer()();

  @override
  Set<Column<Object>> get primaryKey => {productId, ingredientId};
}

@DataClassName('CachedModifierRecipe')
class CachedModifierRecipes extends Table {
  @override
  String get tableName => 'cached_modifier_recipes';

  TextColumn get modifierId => text()();
  TextColumn get ingredientId => text()();
  IntColumn get qty => integer()();

  @override
  Set<Column<Object>> get primaryKey => {modifierId, ingredientId};
}

/// Singleton row (`id = 1`) with the last pulled subscription state.
@DataClassName('CachedSubscription')
class CachedSubscriptions extends Table {
  @override
  String get tableName => 'cached_subscription';

  IntColumn get id => integer()();
  TextColumn get plan => text()();
  DateTimeColumn get until => dateTime()();
  DateTimeColumn get graceUntil => dateTime()();
  IntColumn get graceDays => integer()();
  TextColumn get state => text()();
  IntColumn get daysLeft => integer()();
  DateTimeColumn get syncedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Local mirror of shifts created by this device (open shift = `closedAt` null).
@DataClassName('LocalShift')
class Shifts extends Table {
  @override
  String get tableName => 'shifts';

  TextColumn get id => text()();
  TextColumn get outletId => text()();
  TextColumn get employeeId => text()();
  IntColumn get openingCash => integer()();
  DateTimeColumn get openedAt => dateTime()();
  IntColumn get countedCash => integer().nullable()();
  DateTimeColumn get closedAt => dateTime().nullable()();
  TextColumn get closedBy => text().nullable()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Local orders. `total` uses the same formula as the backend (`lib/totals.ts`).
@DataClassName('LocalOrder')
class Orders extends Table {
  @override
  String get tableName => 'orders';

  TextColumn get id => text()();
  TextColumn get outletId => text()();
  TextColumn get deviceId => text()();
  TextColumn get tableId => text().nullable()();
  TextColumn get employeeId => text()();
  TextColumn get receiptNo => text()();
  TextColumn get orderType => text()();
  IntColumn get serviceBp => integer()();
  IntColumn get taxBp => integer()();
  BoolColumn get taxInclusive => boolean()();
  IntColumn get roundTo => integer()();
  IntColumn get discount => integer().withDefault(const Constant(0))();
  TextColumn get discountApprovedBy => text().nullable()();
  IntColumn get subtotal => integer().withDefault(const Constant(0))();
  IntColumn get total => integer().withDefault(const Constant(0))();
  TextColumn get status => text().withDefault(const Constant('open'))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('LocalOrderItem')
class OrderItems extends Table {
  @override
  String get tableName => 'order_items';

  TextColumn get id => text()();
  TextColumn get orderId => text()();
  TextColumn get productId => text()();
  TextColumn get name => text()();
  IntColumn get basePrice => integer()();
  IntColumn get unitPrice => integer()();
  IntColumn get qty => integer()();
  TextColumn get note => text().withDefault(const Constant(''))();
  TextColumn get modifiersJson => text().withDefault(const Constant('[]'))();
  TextColumn get addedBy => text()();
  DateTimeColumn get voidedAt => dateTime().nullable()();
  TextColumn get voidReason => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('LocalPayment')
class Payments extends Table {
  @override
  String get tableName => 'payments';

  TextColumn get id => text()();
  TextColumn get orderId => text()();
  TextColumn get shiftId => text().nullable()();
  TextColumn get employeeId => text()();
  TextColumn get method => text()();
  IntColumn get amount => integer()();
  DateTimeColumn get paidAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('LocalCashMovement')
class CashMovements extends Table {
  @override
  String get tableName => 'cash_movements';

  TextColumn get id => text()();
  TextColumn get shiftId => text()();
  TextColumn get employeeId => text()();
  TextColumn get type => text()();
  IntColumn get amount => integer()();
  TextColumn get reason => text()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}
