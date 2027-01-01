import 'package:flutter_test/flutter_test.dart';

import 'package:devoz_pos/core/errors/app_exception.dart';
import 'package:devoz_pos/features/cart/domain/cart.dart';
import 'package:devoz_pos/features/catalog/domain/modifier_config.dart';
import 'package:devoz_pos/features/catalog/domain/product_search.dart';

ModifierOption opt(String id, String group, int price) =>
    ModifierOption(id: id, groupId: group, name: 'Opsi $id', price: price);

ModifierGroupConfig grp(String id, int min, int max, List<ModifierOption> options) =>
    ModifierGroupConfig(id: id, name: 'Grup $id', minSelect: min, maxSelect: max, options: options);

ProductConfiguration product(List<ModifierGroupConfig> groups, {bool active = true}) => ProductConfiguration(
      productId: 'p1',
      name: 'Kopi',
      basePrice: 20000,
      active: active,
      groups: groups,
    );

void main() {
  toggleTests();
  final size = grp('size', 1, 1, [opt('s', 'size', 0), opt('l', 'size', 5000)]);
  final extra = grp('extra', 0, 2, [opt('shot', 'extra', 7000), opt('milk', 'extra', 3000), opt('syrup', 'extra', 2000)]);
  final range = grp('range', 2, 3, [opt('a', 'range', 100), opt('b', 'range', 200), opt('c', 'range', 300), opt('d', 'range', 400)]);

  group('group kinds (presentation hint only)', () {
    test('min_select >= 1 is a required choice, 0 is optional', () {
      expect(size.kind, ModifierGroupKind.requiredChoice);
      expect(size.isRequired, isTrue);
      expect(size.isSingleChoice, isTrue);
      expect(extra.kind, ModifierGroupKind.optional);
      expect(extra.isSingleChoice, isFalse);
    });

    test('rule labels describe min and max', () {
      expect(size.ruleLabel, 'Pilih 1 (wajib)');
      expect(extra.ruleLabel, 'Opsional · maksimal 2');
      expect(range.ruleLabel, 'Pilih 2 sampai 3 (wajib)');
      expect(grp('x', 0, 1, [opt('o', 'x', 0)]).ruleLabel, 'Opsional · maksimal 1');
      expect(grp('x', 3, 3, [opt('o', 'x', 0)]).ruleLabel, 'Pilih tepat 3 (wajib)');
    });
  });

  group('validateSelection follows backend min_select ... max_select', () {
    final config = product([size, extra, range]);

    test('valid selection has no issues', () {
      expect(config.validateSelection(['l', 'shot', 'a', 'b']), isEmpty);
      expect(config.validateSelection(['s', 'a', 'b', 'c']), isEmpty);
    });

    test('below minimum is rejected per group', () {
      final issues = config.validateSelection(['shot', 'a']);
      expect(issues.map((i) => i.groupId), unorderedEquals(['size', 'range']));
    });

    test('above maximum is rejected', () {
      final issues = config.validateSelection(['l', 'shot', 'milk', 'syrup', 'a', 'b']);
      expect(issues, hasLength(1));
      expect(issues.single.groupId, 'extra');
      expect(issues.single.message, contains('maksimal 2'));
    });

    test('two options of a single-choice group are rejected', () {
      final issues = config.validateSelection(['s', 'l', 'a', 'b']);
      expect(issues.single.groupId, 'size');
    });

    test('unknown, foreign or duplicated modifier ids are rejected', () {
      expect(config.validateSelection(['l', 'a', 'b', 'ghost']), isNotEmpty);
      expect(config.validateSelection(['l', 'l', 'a', 'b']), isNotEmpty);
    });

    test('a group with max_select 0 accepts nothing and is not selectable', () {
      final closed = grp('closed', 0, 0, [opt('z', 'closed', 100)]);
      final p = product([closed]);
      expect(closed.isSelectable, isFalse);
      expect(p.hasModifiers, isFalse);
      expect(p.validateSelection(['z']), isNotEmpty);
      expect(p.validateSelection(const []), isEmpty);
    });
  });

  group('orderability', () {
    test('a group that needs more options than exist makes the product unorderable', () {
      final impossible = grp('imp', 2, 2, [opt('only', 'imp', 0)]);
      final p = product([impossible]);
      expect(impossible.isSatisfiable, isFalse);
      expect(p.isOrderable, isFalse);
      expect(p.unavailableReason, contains('Grup imp'));
      expect(() => p.buildLine(selectedModifierIds: ['only']), throwsA(isA<ValidationException>()));
    });

    test('a required group without any active option is unsatisfiable', () {
      final empty = grp('empty', 1, 1, const []);
      expect(empty.isSatisfiable, isFalse);
      expect(product([empty]).isOrderable, isFalse);
    });

    test('an inactive product is not orderable', () {
      final p = product(const [], active: false);
      expect(p.isOrderable, isFalse);
      expect(p.unavailableReason, 'Produk tidak aktif.');
    });
  });

  group('buildLine', () {
    final config = product([size, extra]);

    test('creates a priced, sorted line from a valid selection', () {
      final line = config.buildLine(selectedModifierIds: ['shot', 'l'], qty: 2, note: ' tanpa gula ');
      expect(line.basePrice, 20000);
      expect(line.unitPrice, 32000);
      expect(line.lineTotal, 64000);
      expect(line.note, 'tanpa gula');
      expect(line.modifiers.map((m) => m.modifierId), ['l', 'shot']);
      expect(line.modifiers.first.groupId, 'size');
    });

    test('throws ModifierSelectionException with every violation', () {
      expect(
        () => config.buildLine(selectedModifierIds: const []),
        throwsA(isA<ModifierSelectionException>().having((e) => e.issues, 'issues', hasLength(1))),
      );
      expect(
        () => config.buildLine(selectedModifierIds: ['l', 'shot', 'milk', 'syrup']),
        throwsA(isA<ModifierSelectionException>()),
      );
    });

    test('lines for different selections of the same product get different keys', () {
      final a = config.buildLine(selectedModifierIds: ['l']);
      final b = config.buildLine(selectedModifierIds: ['s']);
      final c = config.buildLine(selectedModifierIds: ['l', 'shot']);
      expect({a.key, b.key, c.key}, hasLength(3));
      expect(Cart.empty.add(a).add(b).add(c).lines, hasLength(3));
    });
  });

  group('product search', () {
    test('matches name and SKU case-insensitively and requires every word', () {
      expect(matchesProductQuery(name: 'Kopi Susu', sku: 'KS-01', query: 'kopi'), isTrue);
      expect(matchesProductQuery(name: 'Kopi Susu', sku: 'KS-01', query: 'KS-0'), isTrue);
      expect(matchesProductQuery(name: 'Kopi Susu', sku: 'KS-01', query: 'susu kopi'), isTrue);
      expect(matchesProductQuery(name: 'Kopi Susu', sku: 'KS-01', query: 'kopi teh'), isFalse);
      expect(matchesProductQuery(name: 'Kopi Susu', sku: null, query: 'KS'), isFalse);
    });

    test('blank queries match everything and punctuation is literal', () {
      expect(matchesProductQuery(name: 'A', query: ''), isTrue);
      expect(matchesProductQuery(name: 'A', query: '   '), isTrue);
      expect(matchesProductQuery(name: 'Es (besar)', query: '(besar'), isTrue);
      expect(matchesProductQuery(name: 'Es', query: '.*'), isFalse);
    });
  });
}

void toggleTests() {
  final size = grp('size', 1, 1, [opt('s', 'size', 0), opt('l', 'size', 5000)]);
  final pick = grp('pick', 0, 1, [opt('x', 'pick', 1), opt('y', 'pick', 2)]);
  final extra = grp('extra', 0, 2, [opt('a', 'extra', 1), opt('b', 'extra', 2), opt('c', 'extra', 3)]);

  group('toggleOption (what a tap does)', () {
    test('required single choice replaces the previous option and cannot be cleared', () {
      expect(toggleOption(size, {}, 's'), {'s'});
      expect(toggleOption(size, {'s'}, 'l'), {'l'});
      expect(toggleOption(size, {'l'}, 'l'), {'l'});
    });

    test('optional single choice can be cleared by tapping the selected option', () {
      expect(toggleOption(pick, {'x'}, 'x'), <String>{});
      expect(toggleOption(pick, {'x'}, 'y'), {'y'});
    });

    test('multiple choice toggles and stops at max_select', () {
      expect(toggleOption(extra, {}, 'a'), {'a'});
      expect(toggleOption(extra, {'a'}, 'b'), {'a', 'b'});
      expect(toggleOption(extra, {'a', 'b'}, 'c'), isNull);
      expect(toggleOption(extra, {'a', 'b'}, 'a'), {'b'});
    });

    test('only the tapped group changes', () {
      expect(toggleOption(size, {'a', 's'}, 'l'), {'a', 'l'});
      expect(toggleOption(extra, {'l'}, 'a'), {'l', 'a'});
    });

    test('an unknown option id is ignored', () {
      expect(toggleOption(size, {'s'}, 'zzz'), {'s'});
    });
  });
}
