import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import 'package:devoz_pos/core/api/api_models.dart';
import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/core/database/catalog_repository.dart';

import '../support/fakes.dart' show TestClock;
import '../support/fixtures.dart';

void main() {
  late AppDatabase db;
  late TestClock clock;
  late CatalogRepository catalog;

  setUp(() async {
    db = openMemoryDatabase();
    clock = TestClock(fixedNow);
    catalog = CatalogRepository(db, clock: clock.call);
    await db.customStatement('PRAGMA foreign_keys = ON');
  });

  tearDown(() async {
    await db.close();
  });

  test('replaceCatalog stores the whole snapshot and derives a catalog version', () async {
    final result = await catalog.replaceCatalog(sampleCatalogSnapshot());

    expect(result.changed, isTrue);
    expect(result.version, hasLength(64));
    expect(result.activeProductCount, 2);
    expect(result.categoryCount, 2);

    final overview = await catalog.watchOverview().first;
    expect(overview.hasCatalog, isTrue);
    expect(overview.activeProducts, 2, reason: 'inactive products are stored but not counted');
    expect(overview.activeCategories, 2);
    expect(overview.activeEmployees, 3, reason: 'all active roles can sign in; inactive employees are excluded');
    expect(overview.version, result.version);
    expect(overview.syncedAt, fixedNow);
    expect(overview.changedAt, fixedNow);

    final outlet = await catalog.watchOutlet().first;
    expect(outlet?.name, 'Kopi Senja');
    expect(outlet?.taxBp, 1000);
    expect(outlet?.roundTo, 100);

    final subscription = await catalog.watchSubscription().first;
    expect(subscription?.state, 'active');
    expect(subscription?.daysLeft, 21);

    final employees = await db.select(db.cachedEmployees).get();
    expect(employees, hasLength(4));
    expect(await db.select(db.cachedModifiers).get(), hasLength(2));
    expect(await db.select(db.cachedProductGroups).get(), hasLength(2));
    expect(await db.select(db.cachedRecipes).get(), hasLength(1));
    expect(await db.select(db.cachedTables).get(), hasLength(1));
    expect(await db.select(db.cachedIngredients).get(), hasLength(1));
  });

  test('identical payload keeps the version and changed_at; a price change updates both', () async {
    final first = await catalog.replaceCatalog(sampleCatalogSnapshot());
    clock.advance(const Duration(minutes: 5));

    final second = await catalog.replaceCatalog(sampleCatalogSnapshot());
    expect(second.changed, isFalse);
    expect(second.version, first.version);

    final overviewAfterSecond = await catalog.watchOverview().first;
    expect(overviewAfterSecond.syncedAt, clock());
    expect(overviewAfterSecond.changedAt, fixedNow);

    clock.advance(const Duration(minutes: 5));
    final third = await catalog.replaceCatalog(sampleCatalogSnapshot(coffeePrice: 22000));
    expect(third.changed, isTrue);
    expect(third.version, isNot(first.version));

    final overviewAfterThird = await catalog.watchOverview().first;
    expect(overviewAfterThird.changedAt, clock());

    final product = await (db.select(db.cachedProducts)..where((t) => t.id.equals(coffeeProductId))).getSingle();
    expect(product.price, 22000);
  });

  test('subscription changes do not alter the catalog version', () async {
    final first = await catalog.replaceCatalog(sampleCatalogSnapshot());

    final payload = sampleCatalogJson();
    (payload['subscription'] as Map<String, dynamic>)['state'] = 'grace';
    final second = await catalog.replaceCatalog(CatalogSnapshot.fromJson(payload));

    expect(second.version, first.version);
    expect(second.changed, isFalse);
    expect((await catalog.watchSubscription().first)?.state, 'grace');
  });

  test('replaceCatalog replaces rows instead of duplicating them', () async {
    await catalog.replaceCatalog(sampleCatalogSnapshot());
    final payload = sampleCatalogJson();
    (payload['products'] as List).removeWhere((item) => (item as Map)['id'] == teaProductId);
    await catalog.replaceCatalog(CatalogSnapshot.fromJson(payload));

    final products = await db.select(db.cachedProducts).get();
    expect(products.map((p) => p.id), isNot(contains(teaProductId)));
    expect(products, hasLength(2));
  });

  test('watchActiveEmployees includes owner, kasir and pelayan but excludes inactive employees', () async {
    await catalog.replaceCatalog(sampleCatalogSnapshot());
    final employees = await catalog.watchActiveEmployees().first;
    expect(employees.map((e) => e.name).toList(), ['Andi Pelayan', 'Budi Owner', 'Sari']);
    expect(employees.map((e) => e.role).toList(), ['pelayan', 'owner', 'kasir']);
  });

  test('watchOverview starts empty before any pull', () async {
    final overview = await catalog.watchOverview().first;
    expect(overview.hasCatalog, isFalse);
    expect(overview.activeProducts, 0);
    expect(overview.syncedAt, isNull);
    expect(overview.shortVersion, '—');
  });

  test('outdated subscription state is readable from the singleton row', () async {
    await db.into(db.cachedSubscriptions).insertOnConflictUpdate(
          CachedSubscriptionsCompanion.insert(
            id: const Value(1),
            plan: 'kasir',
            until: DateTime.utc(2026, 12, 1),
            graceUntil: DateTime.utc(2026, 12, 8),
            graceDays: 7,
            state: 'expired',
            daysLeft: 0,
            syncedAt: fixedNow,
          ),
        );
    final subscription = await catalog.watchSubscription().first;
    expect(subscription?.state, 'expired');
  });
}
