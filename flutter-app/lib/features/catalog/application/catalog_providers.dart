import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:devoz_pos/app/providers.dart';
import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/features/catalog/domain/modifier_config.dart';

/// Search text and selected category of the menu screen.
class CatalogFilter {
  const CatalogFilter({this.categoryId, this.query = ''});

  /// Null = all categories.
  final String? categoryId;
  final String query;
}

final catalogFilterProvider = NotifierProvider<CatalogFilterController, CatalogFilter>(CatalogFilterController.new);

class CatalogFilterController extends Notifier<CatalogFilter> {
  @override
  CatalogFilter build() => const CatalogFilter();

  void setCategory(String? categoryId) => state = CatalogFilter(categoryId: categoryId, query: state.query);

  void setQuery(String query) => state = CatalogFilter(categoryId: state.categoryId, query: query);

  void reset() => state = const CatalogFilter();
}

final catalogCategoriesProvider = StreamProvider<List<CachedCategory>>((ref) {
  return ref.watch(catalogRepositoryProvider).watchActiveCategories();
});

/// Active products for the current filter, read from the local cache only.
final catalogProductsProvider = StreamProvider<List<CachedProduct>>((ref) {
  final filter = ref.watch(catalogFilterProvider);
  return ref.watch(catalogRepositoryProvider).watchActiveProducts(
        categoryId: filter.categoryId,
        query: filter.query,
      );
});

final productConfigurationProvider =
    FutureProvider.autoDispose.family<ProductConfiguration?, String>((ref, productId) {
  return ref.watch(catalogRepositoryProvider).loadProductConfiguration(productId);
});

final activeTablesProvider = StreamProvider<List<CachedTable>>((ref) {
  return ref.watch(catalogRepositoryProvider).watchActiveTables();
});
