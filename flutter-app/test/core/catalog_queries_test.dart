import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:devoz_pos/core/database/app_database.dart';
import 'package:devoz_pos/core/database/catalog_repository.dart';
import 'package:devoz_pos/features/catalog/domain/modifier_config.dart';

import '../support/fixtures.dart';
import '../support/phase2_support.dart';

Map<String, dynamic> _product(String id, String name, {String? category, String? sku, int price = 1000, bool active = true}) => {
      'tenant_id': tenantId,
      'id': id,
      'category_id': category,
      'name': name,
      'sku': sku,
      'price': price,
      'image_url': null,
      'active': active,
    };

void main() {
  late Phase2Env env;

  setUp(() async {
    env = Phase2Env.create();
    await env.seed();
  });

  tearDown(() => env.close());

  group('categories', () {
    test('lists only active categories, sorted by name', () async {
      await env.seed(mutate: (json) {
        (json['categories'] as List).add({'tenant_id': tenantId, 'id': 'cat-z', 'name': 'aneka', 'active': true});
        (json['categories'] as List).add({'tenant_id': tenantId, 'id': 'cat-off', 'name': 'Lama', 'active': false});
        return json;
      });
      final categories = await env.catalog.watchActiveCategories().first;
      expect(categories.map((c) => c.name), ['aneka', 'Makanan', 'Minuman']);
    });
  });

  group('products', () {
    test('lists active products only, sorted case-insensitively, with real cached prices', () async {
      final products = await env.catalog.searchProducts();
      expect(products.map((p) => p.name), ['Kopi Susu', 'Teh Tarik']);
      expect(products.first.price, 20000);
      expect(products.any((p) => p.id == icedProductId), isFalse, reason: 'inactive product is hidden');
    });

    test('filters by category', () async {
      await env.seed(mutate: (json) {
        (json['products'] as List).add(_product('prod-nasi', 'Nasi Goreng', category: foodCategoryId, price: 25000));
        return json;
      });
      expect((await env.catalog.searchProducts(categoryId: foodCategoryId)).map((p) => p.name), ['Nasi Goreng']);
      expect((await env.catalog.searchProducts(categoryId: drinkCategoryId)).map((p) => p.name), ['Kopi Susu', 'Teh Tarik']);
      expect(await env.catalog.searchProducts(categoryId: 'unknown'), isEmpty);
    });

    test('products without a category appear under "all" only', () async {
      await env.seed(mutate: (json) {
        (json['products'] as List).add(_product('prod-air', 'Air Mineral', category: null));
        return json;
      });
      expect((await env.catalog.searchProducts()).map((p) => p.name), contains('Air Mineral'));
      expect((await env.catalog.searchProducts(categoryId: drinkCategoryId)).map((p) => p.name), isNot(contains('Air Mineral')));
    });

    test('searches by name, SKU and partial words, ignoring case', () async {
      expect((await env.catalog.searchProducts(query: 'kopi')).map((p) => p.name), ['Kopi Susu']);
      expect((await env.catalog.searchProducts(query: 'TEH')).map((p) => p.name), ['Teh Tarik']);
      expect((await env.catalog.searchProducts(query: 'tt-0')).map((p) => p.name), ['Teh Tarik']);
      expect((await env.catalog.searchProducts(query: 'tarik teh')).map((p) => p.name), ['Teh Tarik']);
      expect(await env.catalog.searchProducts(query: 'bakso'), isEmpty);
      expect((await env.catalog.searchProducts(query: '   ')), hasLength(2));
    });

    test('search never surfaces inactive products', () async {
      expect(await env.catalog.searchProducts(query: 'menu lama'), isEmpty);
      expect(await env.catalog.searchProducts(query: 'ML-01'), isEmpty);
    });

    test('combines category filter and search', () async {
      expect((await env.catalog.searchProducts(categoryId: drinkCategoryId, query: 'teh')).map((p) => p.name), ['Teh Tarik']);
      expect(await env.catalog.searchProducts(categoryId: foodCategoryId, query: 'teh'), isEmpty);
    });

    test('the watch stream re-emits when a newer catalog is pulled (price change)', () async {
      final emissions = <int>[];
      final sub = env.catalog.watchActiveProducts(query: 'kopi').listen((rows) => emissions.add(rows.single.price));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await env.seed(mutate: (json) {
        ((json['products'] as List).first as Map<String, dynamic>)['price'] = 22000;
        return json;
      });
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await sub.cancel();
      expect(emissions.first, 20000);
      expect(emissions.last, 22000);
    });
  });

  group('product configuration', () {
    test('coffee has a required "Ukuran" group and an optional "Tambahan" group', () async {
      final config = (await env.catalog.loadProductConfiguration(coffeeProductId))!;
      expect(config.name, 'Kopi Susu');
      expect(config.basePrice, 20000);
      expect(config.sku, 'KS-01');
      expect(config.isOrderable, isTrue);
      expect(config.groups.map((g) => g.name), ['Tambahan', 'Ukuran']);
      final size = config.groups.firstWhere((g) => g.name == 'Ukuran');
      expect(size.kind, ModifierGroupKind.requiredChoice);
      expect(size.minSelect, 1);
      expect(size.maxSelect, 1);
      expect(size.options.single.price, 5000);
      final extra = config.groups.firstWhere((g) => g.name == 'Tambahan');
      expect(extra.kind, ModifierGroupKind.optional);
      expect(extra.maxSelect, 2);
    });

    test('a product without linked groups has no modifiers', () async {
      final config = (await env.catalog.loadProductConfiguration(teaProductId))!;
      expect(config.groups, isEmpty);
      expect(config.hasModifiers, isFalse);
      expect(config.isOrderable, isTrue);
    });

    test('unknown product returns null; inactive product is reported as inactive', () async {
      expect(await env.catalog.loadProductConfiguration('nope'), isNull);
      final inactive = (await env.catalog.loadProductConfiguration(icedProductId))!;
      expect(inactive.active, isFalse);
      expect(inactive.isOrderable, isFalse);
    });

    test('inactive modifiers and groups are never offered', () async {
      await env.seed(mutate: (json) {
        (json['modifiers'] as List).add({'tenant_id': tenantId, 'id': 'mod-off', 'group_id': 'group-extra', 'name': 'Dihapus', 'price': 1, 'active': false});
        for (final g in json['modifierGroups'] as List) {
          if ((g as Map)['id'] == 'group-extra') g['active'] = false;
        }
        return json;
      });
      final config = (await env.catalog.loadProductConfiguration(coffeeProductId))!;
      expect(config.groups.map((g) => g.id), ['group-size']);
      expect(config.optionById('mod-off'), isNull);
    });

    test('options are ordered by price then name', () async {
      await env.seed(mutate: (json) {
        (json['modifiers'] as List)
          ..add({'tenant_id': tenantId, 'id': 'mod-reg', 'group_id': 'group-size', 'name': 'Regular', 'price': 0, 'active': true})
          ..add({'tenant_id': tenantId, 'id': 'mod-xl', 'group_id': 'group-size', 'name': 'Jumbo', 'price': 9000, 'active': true});
        return json;
      });
      final size = (await env.catalog.loadProductConfiguration(coffeeProductId))!.groups.firstWhere((g) => g.id == 'group-size');
      expect(size.options.map((o) => o.name), ['Regular', 'Large', 'Jumbo']);
    });

    test('a required group whose options were all deactivated makes the product unorderable', () async {
      await env.seed(mutate: (json) {
        for (final m in json['modifiers'] as List) {
          if ((m as Map)['id'] == 'mod-large') m['active'] = false;
        }
        return json;
      });
      final config = (await env.catalog.loadProductConfiguration(coffeeProductId))!;
      expect(config.isOrderable, isFalse);
      expect(config.unavailableReason, contains('Ukuran'));
    });
  });

  group('offline behaviour', () {
    test('the cached catalog stays fully readable after the database is closed and reopened (no network involved)', () async {
      final dir = Directory.systemTemp.createTempSync('devoz_catalog_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/pos.sqlite');

      final first = Phase2Env.create(database: AppDatabase(NativeDatabase(file)));
      await first.seed();
      await first.close();

      final second = Phase2Env.create(database: AppDatabase(NativeDatabase(file)));
      addTearDown(second.close);
      expect((await second.catalog.searchProducts()).map((p) => p.name), ['Kopi Susu', 'Teh Tarik']);
      expect((await second.catalog.watchActiveCategories().first), hasLength(2));
      final config = (await second.catalog.loadProductConfiguration(coffeeProductId))!;
      expect(config.groups, hasLength(2));
      expect((await second.catalog.watchActiveTables().first).single.name, 'Meja 1');
      expect((await second.catalog.getOutlet())!.name, 'Kopi Senja');
    });

    test('an empty cache yields empty lists rather than errors', () async {
      final empty = Phase2Env.create();
      addTearDown(empty.close);
      expect(await empty.catalog.searchProducts(), isEmpty);
      expect(await empty.catalog.watchActiveCategories().first, isEmpty);
      expect(await empty.catalog.loadProductConfiguration(coffeeProductId), isNull);
      expect(await empty.catalog.getOutlet(), isNull);
    });
  });
}
