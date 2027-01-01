import 'package:flutter_test/flutter_test.dart';

import 'package:devoz_pos/core/api/api_models.dart';
import 'package:devoz_pos/core/errors/app_exception.dart';

import '../support/fixtures.dart';

void main() {
  group('ProductDto', () {
    test('maps the API row (snake_case) to the model', () {
      final dto = ProductDto.fromJson({
        'id': 'p1',
        'category_id': 'c1',
        'name': 'Kopi Susu',
        'sku': 'KS-01',
        'price': 20000,
        'image_url': 'https://cdn.example/kopi.jpg',
        'active': true,
      });
      expect(dto.id, 'p1');
      expect(dto.categoryId, 'c1');
      expect(dto.name, 'Kopi Susu');
      expect(dto.sku, 'KS-01');
      expect(dto.price, 20000);
      expect(dto.imageUrl, 'https://cdn.example/kopi.jpg');
      expect(dto.active, isTrue);
    });

    test('tolerates missing category, SKU and image, and defaults active to true', () {
      final dto = ProductDto.fromJson({'id': 'p1', 'name': 'Air', 'price': 3000});
      expect(dto.categoryId, isNull);
      expect(dto.sku, isNull);
      expect(dto.imageUrl, isNull);
      expect(dto.active, isTrue);
    });

    test('keeps inactive products inactive', () {
      expect(ProductDto.fromJson({'id': 'p', 'name': 'x', 'price': 1, 'active': false}).active, isFalse);
    });

    test('rejects a row without id, name or a usable price', () {
      expect(() => ProductDto.fromJson({'name': 'x', 'price': 1}), throwsA(isA<ValidationException>()));
      expect(() => ProductDto.fromJson({'id': 'p', 'price': 1}), throwsA(isA<ValidationException>()));
      expect(() => ProductDto.fromJson({'id': 'p', 'name': 'x'}), throwsA(isA<ValidationException>()));
      expect(() => ProductDto.fromJson({'id': 'p', 'name': 'x', 'price': 'abc'}), throwsA(isA<ValidationException>()));
    });
  });

  group('modifier DTOs', () {
    test('ModifierGroupDto maps min/max and defaults to optional single choice', () {
      final dto = ModifierGroupDto.fromJson({'id': 'g', 'name': 'Ukuran', 'min_select': 1, 'max_select': 3});
      expect(dto.minSelect, 1);
      expect(dto.maxSelect, 3);
      final defaults = ModifierGroupDto.fromJson({'id': 'g', 'name': 'Tambahan'});
      expect(defaults.minSelect, 0);
      expect(defaults.maxSelect, 1);
      expect(defaults.active, isTrue);
    });

    test('ModifierDto maps group_id and defaults price to 0', () {
      final dto = ModifierDto.fromJson({'id': 'm', 'group_id': 'g', 'name': 'Large', 'price': 5000});
      expect(dto.groupId, 'g');
      expect(dto.price, 5000);
      expect(ModifierDto.fromJson({'id': 'm', 'group_id': 'g', 'name': 'Tanpa es'}).price, 0);
      expect(() => ModifierDto.fromJson({'id': 'm', 'name': 'x'}), throwsA(isA<ValidationException>()));
    });

    test('ProductGroupDto links product and group', () {
      final dto = ProductGroupDto.fromJson({'product_id': 'p', 'group_id': 'g'});
      expect(dto.productId, 'p');
      expect(dto.groupId, 'g');
    });
  });

  test('CatalogSnapshot maps the complete sample catalog', () {
    final snapshot = CatalogSnapshot.fromJson(sampleCatalogJson());
    expect(snapshot.products, hasLength(3));
    expect(snapshot.products.where((p) => p.active), hasLength(2));
    expect(snapshot.categories, hasLength(2));
    expect(snapshot.modifierGroups, hasLength(2));
    expect(snapshot.modifiers, hasLength(2));
    expect(snapshot.productGroups, hasLength(2));
    expect(snapshot.tables, hasLength(1));
  });
}
