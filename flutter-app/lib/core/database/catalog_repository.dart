import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';

import 'package:devoz_pos/core/api/api_models.dart';
import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/core/sync/canonical_json.dart';
import 'package:devoz_pos/features/catalog/domain/modifier_config.dart';
import 'package:devoz_pos/features/catalog/domain/product_search.dart';

class CatalogReplaceResult {
  const CatalogReplaceResult({
    required this.version,
    required this.changed,
    required this.activeProductCount,
    required this.categoryCount,
  });

  final String version;
  final bool changed;
  final int activeProductCount;
  final int categoryCount;
}

class CatalogOverview {
  const CatalogOverview({
    required this.activeProducts,
    required this.activeCategories,
    required this.activeEmployees,
    this.version,
    this.syncedAt,
    this.changedAt,
  });

  final int activeProducts;
  final int activeCategories;
  final int activeEmployees;
  final String? version;
  final DateTime? syncedAt;
  final DateTime? changedAt;

  bool get hasCatalog => version != null;

  String get shortVersion => version == null ? '—' : version!.substring(0, 8);
}

/// Owns the local catalog cache written by `GET sync/pull`.
///
/// The backend has no catalog version (API_INTEGRATION.md B-5), so the app
/// derives `catalog_version` as the SHA-256 of the canonical catalog payload
/// (everything except `subscription`). A version change marks `catalog_changed_at`.
class CatalogRepository {
  CatalogRepository(this._db, {required this.clock});

  static const String versionKey = 'catalog_version';
  static const String syncedAtKey = 'catalog_synced_at';
  static const String changedAtKey = 'catalog_changed_at';

  final AppDatabase _db;
  final DateTime Function() clock;

  static String computeVersion(CatalogSnapshot snapshot) {
    final catalog = Map<String, dynamic>.from(snapshot.raw)..remove('subscription');
    return sha256.convert(utf8.encode(canonicalJson(catalog))).toString();
  }

  Future<CatalogReplaceResult> replaceCatalog(CatalogSnapshot snapshot) async {
    final now = clock();
    final version = computeVersion(snapshot);
    final previous = await readMeta(versionKey);
    final changed = previous != version;

    await _db.transaction(() async {
      await _db.delete(_db.cachedOutlets).go();
      await _db.delete(_db.cachedCategories).go();
      await _db.delete(_db.cachedProducts).go();
      await _db.delete(_db.cachedTables).go();
      await _db.delete(_db.cachedEmployees).go();
      await _db.delete(_db.cachedModifierGroups).go();
      await _db.delete(_db.cachedModifiers).go();
      await _db.delete(_db.cachedProductGroups).go();
      await _db.delete(_db.cachedIngredients).go();
      await _db.delete(_db.cachedRecipes).go();
      await _db.delete(_db.cachedModifierRecipes).go();

      await _db.batch((batch) {
        final outlet = snapshot.outlet;
        batch.insert(
          _db.cachedOutlets,
          CachedOutletsCompanion.insert(
            id: outlet.id,
            name: outlet.name,
            serviceBp: outlet.serviceBp,
            taxBp: outlet.taxBp,
            taxInclusive: outlet.taxInclusive,
            roundTo: outlet.roundTo,
            receiptFooter: outlet.receiptFooter,
            syncedAt: now,
          ),
        );
        batch.insertAll(_db.cachedCategories, [
          for (final item in snapshot.categories)
            CachedCategoriesCompanion.insert(id: item.id, name: item.name, active: item.active),
        ]);
        batch.insertAll(_db.cachedProducts, [
          for (final item in snapshot.products)
            CachedProductsCompanion.insert(
              id: item.id,
              categoryId: Value(item.categoryId),
              name: item.name,
              sku: Value(item.sku),
              price: item.price,
              imageUrl: Value(item.imageUrl),
              active: item.active,
            ),
        ]);
        batch.insertAll(_db.cachedTables, [
          for (final item in snapshot.tables)
            CachedTablesCompanion.insert(
              id: item.id,
              outletId: item.outletId,
              area: item.area,
              name: item.name,
              active: item.active,
            ),
        ]);
        batch.insertAll(_db.cachedEmployees, [
          for (final item in snapshot.employees)
            CachedEmployeesCompanion.insert(
              id: item.id,
              name: item.name,
              role: item.role,
              active: item.active,
              pinHash: item.pinHash,
            ),
        ]);
        batch.insertAll(_db.cachedModifierGroups, [
          for (final item in snapshot.modifierGroups)
            CachedModifierGroupsCompanion.insert(
              id: item.id,
              name: item.name,
              minSelect: item.minSelect,
              maxSelect: item.maxSelect,
              active: item.active,
            ),
        ]);
        batch.insertAll(_db.cachedModifiers, [
          for (final item in snapshot.modifiers)
            CachedModifiersCompanion.insert(
              id: item.id,
              groupId: item.groupId,
              name: item.name,
              price: item.price,
              active: item.active,
            ),
        ]);
        batch.insertAll(_db.cachedProductGroups, [
          for (final item in snapshot.productGroups)
            CachedProductGroupsCompanion.insert(productId: item.productId, groupId: item.groupId),
        ]);
        batch.insertAll(_db.cachedIngredients, [
          for (final item in snapshot.ingredients)
            CachedIngredientsCompanion.insert(
              id: item.id,
              name: item.name,
              unit: item.unit,
              minQty: item.minQty,
              active: item.active,
              stock: item.stock,
            ),
        ]);
        batch.insertAll(_db.cachedRecipes, [
          for (final item in snapshot.recipes)
            CachedRecipesCompanion.insert(
              productId: item.productId,
              ingredientId: item.ingredientId,
              qty: item.qty,
            ),
        ]);
        batch.insertAll(_db.cachedModifierRecipes, [
          for (final item in snapshot.modifierRecipes)
            CachedModifierRecipesCompanion.insert(
              modifierId: item.modifierId,
              ingredientId: item.ingredientId,
              qty: item.qty,
            ),
        ]);
      });

      final subscription = snapshot.subscription;
      await _db.into(_db.cachedSubscriptions).insertOnConflictUpdate(
            CachedSubscriptionsCompanion.insert(
              id: const Value(1),
              plan: subscription.plan,
              until: subscription.until,
              graceUntil: subscription.graceUntil,
              graceDays: subscription.graceDays,
              state: subscription.state,
              daysLeft: subscription.daysLeft,
              syncedAt: now,
            ),
          );

      await _writeMeta(versionKey, version, now);
      await _writeMeta(syncedAtKey, now.toUtc().toIso8601String(), now);
      if (changed) {
        await _writeMeta(changedAtKey, now.toUtc().toIso8601String(), now);
      }
    });

    final activeProducts = snapshot.products.where((product) => product.active).length;
    return CatalogReplaceResult(
      version: version,
      changed: changed,
      activeProductCount: activeProducts,
      categoryCount: snapshot.categories.length,
    );
  }

  Future<String?> readMeta(String key) async {
    final row = await (_db.select(_db.kvRows)..where((t) => t.key.equals(key))).getSingleOrNull();
    return row?.value;
  }

  Future<void> _writeMeta(String key, String value, DateTime now) {
    return _db.into(_db.kvRows).insertOnConflictUpdate(
          KvRowsCompanion.insert(key: key, value: value, updatedAt: now),
        );
  }

  Stream<CatalogOverview> watchOverview() {
    return _db
        .customSelect(
          '''
          SELECT
            (SELECT COUNT(*) FROM cached_products WHERE active = 1) AS products,
            (SELECT COUNT(*) FROM cached_categories WHERE active = 1) AS categories,
            (SELECT COUNT(*) FROM cached_employees WHERE active = 1) AS active_employees,
            (SELECT value FROM kv_store WHERE key = ?) AS version,
            (SELECT value FROM kv_store WHERE key = ?) AS synced_at,
            (SELECT value FROM kv_store WHERE key = ?) AS changed_at
          ''',
          variables: [
            Variable<String>(versionKey),
            Variable<String>(syncedAtKey),
            Variable<String>(changedAtKey),
          ],
          readsFrom: {_db.cachedProducts, _db.cachedCategories, _db.cachedEmployees, _db.kvRows},
        )
        .watchSingle()
        .map((row) {
      return CatalogOverview(
        activeProducts: row.read<int>('products'),
        activeCategories: row.read<int>('categories'),
        activeEmployees: row.read<int>('active_employees'),
        version: row.readNullable<String>('version'),
        syncedAt: _parseDate(row.readNullable<String>('synced_at')),
        changedAt: _parseDate(row.readNullable<String>('changed_at')),
      );
    });
  }

  Stream<CachedOutlet?> watchOutlet() {
    return _db.select(_db.cachedOutlets).watchSingleOrNull();
  }

  Stream<CachedSubscription?> watchSubscription() {
    return _db.select(_db.cachedSubscriptions).watchSingleOrNull();
  }

  /// Active employees of every role (`owner`, `kasir`, `pelayan`) who can sign
  /// in on the device. Register-only limits are role capabilities, not a
  /// visibility filter.
  Stream<List<CachedEmployee>> watchActiveEmployees() {
    return (_db.select(_db.cachedEmployees)
          ..where((t) => t.active.equals(true))
          ..orderBy([(t) => OrderingTerm.asc(t.name)]))
        .watch();
  }

  Future<CachedEmployee?> findEmployee(String id) {
    return (_db.select(_db.cachedEmployees)..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  // ---------------------------------------------------------------------------
  // Phase 2: catalog reads for the register (all from the local cache, so they
  // work offline). Inactive rows are stored by the pull but never offered.
  // ---------------------------------------------------------------------------

  Stream<List<CachedCategory>> watchActiveCategories() {
    return (_db.select(_db.cachedCategories)..where((t) => t.active.equals(true))).watch().map((rows) {
      final sorted = [...rows]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return sorted;
    });
  }

  /// Active products, optionally limited to one category and/or a search
  /// [query] (name or SKU, case-insensitive, all words must match).
  Stream<List<CachedProduct>> watchActiveProducts({String? categoryId, String query = ''}) {
    final select = _db.select(_db.cachedProducts)
      ..where((t) {
        final active = t.active.equals(true);
        return categoryId == null ? active : active & t.categoryId.equals(categoryId);
      });
    return select.watch().map((rows) {
      final matches = rows
          .where((product) => matchesProductQuery(name: product.name, sku: product.sku, query: query))
          .toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return matches;
    });
  }

  Future<List<CachedProduct>> searchProducts({String? categoryId, String query = ''}) {
    return watchActiveProducts(categoryId: categoryId, query: query).first;
  }

  Future<CachedProduct?> findProduct(String id) {
    return (_db.select(_db.cachedProducts)..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  Future<CachedCategory?> findCategory(String id) {
    return (_db.select(_db.cachedCategories)..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  Stream<List<CachedTable>> watchActiveTables() {
    return (_db.select(_db.cachedTables)
          ..where((t) => t.active.equals(true))
          ..orderBy([(t) => OrderingTerm.asc(t.area), (t) => OrderingTerm.asc(t.name)]))
        .watch();
  }

  Future<CachedTable?> findTable(String id) {
    return (_db.select(_db.cachedTables)..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  Future<CachedOutlet?> getOutlet() => _db.select(_db.cachedOutlets).getSingleOrNull();

  /// Product plus its **active** modifier groups and **active** modifiers.
  /// Returns null when the product is not in the cache. An inactive product is
  /// returned with `active == false` so callers can explain why it is blocked.
  Future<ProductConfiguration?> loadProductConfiguration(String productId) async {
    final product = await findProduct(productId);
    if (product == null) return null;

    final links = await (_db.select(_db.cachedProductGroups)..where((t) => t.productId.equals(productId))).get();
    final groupIds = links.map((link) => link.groupId).toSet().toList();

    final groupRows = groupIds.isEmpty
        ? <CachedModifierGroup>[]
        : await (_db.select(_db.cachedModifierGroups)
              ..where((t) => t.id.isIn(groupIds) & t.active.equals(true)))
            .get();
    final modifierRows = groupRows.isEmpty
        ? <CachedModifier>[]
        : await (_db.select(_db.cachedModifiers)
              ..where((t) => t.groupId.isIn(groupRows.map((g) => g.id).toList()) & t.active.equals(true)))
            .get();

    final groups = [
      for (final group in groupRows)
        ModifierGroupConfig(
          id: group.id,
          name: group.name,
          minSelect: group.minSelect,
          maxSelect: group.maxSelect,
          options: ([
            for (final modifier in modifierRows.where((m) => m.groupId == group.id))
              ModifierOption(id: modifier.id, groupId: modifier.groupId, name: modifier.name, price: modifier.price),
          ]..sort((a, b) {
              final byPrice = a.price.compareTo(b.price);
              return byPrice != 0 ? byPrice : a.name.toLowerCase().compareTo(b.name.toLowerCase());
            })),
        ),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    return ProductConfiguration(
      productId: product.id,
      name: product.name,
      basePrice: product.price,
      active: product.active,
      sku: product.sku,
      imageUrl: product.imageUrl,
      categoryId: product.categoryId,
      groups: groups,
    );
  }

  DateTime? _parseDate(String? value) => value == null ? null : DateTime.tryParse(value)?.toUtc();
}
